---
paths:
  - "lib/redis_queued_locks/client.rb"
  - "lib/redis_queued_locks/acquirer/**/*.rb"
  - "lib/redis_queued_locks/swarm.rb"
  - "lib/redis_queued_locks/config.rb"
  - "sig/redis_queued_locks/client.rbs"
  - "sig/redis_queued_locks/acquirer/**/*.rbs"
---

# Long explicit keyword lists (core API design principle)

## The pattern
The public API and the lock pipeline use **long, flat, explicit argument lists**: every tunable is a named keyword with its default declared directly in the signature (usually `config['...']`), and every value is forwarded explicitly, name by name, through each layer:

```ruby
# Client (public DSL surface)
def lock(lock_name, ttl: config['default_lock_ttl'], queue_ttl: config['default_queue_ttl'],
         ..., instr_sample_this: false, &block)
  RedisQueuedLocks::Acquirer::AcquireLock.acquire_lock(
    redis_client, lock_name,
    process_id: RedisQueuedLocks::Resource.get_process_id, ...,
    ttl:, queue_ttl:, ..., instr_sample_this:, &block
  )
end
```

This is a deliberate framework-level decision, **not** something to refactor into parameter objects, option hashes, context structs or builders.

## Why (framework-engineering rationale)
- **Minimal object allocation on the hot path.** Lock acquisition runs in tight retry loops under contention. Keywords forwarded as `key:` shorthand and positional args into stateless `class << self` functions cost no extra objects; a parameter/context object, `**opts` hash, `Data`/`Struct` or builder allocates on every call (and per retry, per event). Fewer allocations = less GC pressure and more predictable latency in a concurrency primitive.
- **The signature is the DSL.** `client.lock('name', ttl: 1_000, fail_fast: true, conflict_strategy: :work_through) { ... }` reads as a declarative per-call configuration. Users override exactly what they need; everything else falls back to `config[...]`. There is one place to look for what a call accepts.
- **Layered defaults without merging.** Global config (`Config` DSL) → per-call keyword override → explicit forwarding. No hash merging, no hidden `opts.fetch`, no precedence rules to learn.
- **Fail-fast on typos.** Ruby rejects unknown keywords (`ArgumentError: unknown keyword`) at the call boundary; an options hash would silently accept `tll:`.
- **Typed and documented contract.** Every option has its own YARD `@option` line and RBS signature entry, so Steep and RBS runtime checks validate each value individually; opaque bags of options can't be typed this precisely.
- **Stateless, thread/Ractor-friendly internals.** No intermediate object carries mutable state between layers; each function receives everything it needs as plain values, which keeps `Acquirer::*` modules pure and shareable.
- **Grep-ability and traceability.** Searching for `log_sample_this:` shows every hop of a value from the public API down to the visitor that uses it.

## How it is applied (layer by layer)
| Layer | Style |
|---|---|
| `Client` public methods | Positional subject (`lock_name`) + long keyword list with defaults from `config['...']` or literals; trailing `&block`. Paired `x` / `x!` methods duplicate the full keyword list (no `**kwargs` delegation). |
| `Client` → `Acquirer` | Explicit forwarding with Ruby 3.1 shorthand (`ttl:`, `queue_ttl:`); runtime identity values injected here (`process_id:`, `thread_id:`, `fiber_id:`, `ractor_id:`). |
| `AcquireLock.acquire_lock` | Required keywords without defaults (`ttl:`, `timeout:`, ...): defaults live only in `Client`. |
| Other `Acquirer::*`, mixins, visitors | Positional parameters in a fixed, documented order (subject, data, observability tail) for the cheapest possible internal calls. |
| Results | Public API (`Client`, `Acquirer::*`, `Swarm` facade actions): small literal Hashes (`{ ok:, result: }`), not result classes. Internal swarm element APIs: bare scalars/primitives (see `swarm.md`). |

## Claude rules
1. **Do not introduce** parameter objects, context/options structs (`Data.define`, `Struct`, `OpenStruct`), builders, or `**opts` / `options = {}` hashes in `Client`, `Acquirer::*`, mixins or visitors. Long explicit lists are the intended design.
2. New public option: add it as an explicit keyword to **every** affected `Client` method (`x` and `x!`, e.g. `lock` and `lock!`), with the default taken from `config['...']` (add the `setting` + `validate` first) or a literal for per-call-only flags (`raise_errors: false`, `meta: nil`).
3. Forward it explicitly by name through every layer using shorthand (`new_option:`); never forward via `**kwargs`, `...`, or `method(__method__).parameters` tricks.
4. Keep defaults only at the public boundary (`Client`); internal functions take required keywords/positionals with no defaults so a missed forward fails loudly.
5. Internal positional lists: append new params in the established order (subject → domain data → observability tail `logger, instrumenter, instrument, log_sampling_*, log_sample_this, instr_sampling_*, instr_sample_this, tracer, trace_sampling_enabled, trace_sampling_percent, trace_sampler, trace_sample_this`; `Client` keywords: the same order with `trace_lock_try:` after `tracer:` in the lock methods, then `trace_lock_names:` (the methods whose spans carry lock keys: the four lock methods, `unlock`, `unlock_read`, `extend_lock_ttl`, `locked?`, `queued?`, `lock_info`, `queue_info`) and `trace_attributes:` last, before `&block`; the info queries take only the tracing part with `trace_info_queries` right after `tracer`; the mutation modules end with `..., trace_sample_this, [trace_lock_names, trace_lock_key_digest_length,] trace_attributes`; `trace_lock_key_digest_length` is client-wide (`config['trace_lock_key_digest_length']` read inside the `Client` methods like `lock_index_enabled`, rule 9: one key gives one digest in all operations of a client), forwarded right after `trace_lock_names` (`AcquireLock`/`LockSeries` keyword, the mutation modules positional, `LockSeries::TraceVisitor` methods of `failed_lock_key`), never a public keyword) and update every call site and the RBS signature in the same change. The tracing parameters of the lock path after the sampling: `TryToLock#try_to_lock`/`precheck_lock` end with `tracer, trace_span, trace_lock_try, trace_lock_key`, the series attempt with `tracer, trace_span, trace_lock_try, trace_lock_keys` (`trace_span`: the attempt span or the acquirement span; `trace_lock_key(s)`: the lock keys of the attributes, `trace_lock_names`), `yield_expire` with `tracer, lock_span, trace_lock_key` (before the block), `LockKeeper#keep` and `Lease.new` with `tracer, trace_span, trace_lock_keys` (the hold span) after `instrument`; `AcquireLock::TraceVisitor.start_lock`/`LockSeries::TraceVisitor.start_lock_series` take `trace_attributes` last. Lock key params keep this order: `lock_key, rw_mode, lock_key_queue, read_lock_key_queue, lock_readers_key, read_lock_key, lock_name, acquirer_id, host_id, acquirer_position, priority, ...` (`lock_name` is the lock index member; `acquirer_position` is the priority-shifted queue score, `priority` its band; queueing helpers take `acquirer_position, priority` right after the queue keys; `yield_expire`: `lock_key, lock_readers_key, read_lock_key, rw_mode, lock_name, acquirer_id, ...`, its auto extension tail after `should_decrease`: `lock_keeper, auto_extend, auto_extend_ttl, max_hold_time_during_auto_extend, try_start_time, instrumenter, instrument`); TTL params: `ttl, queue_ttl, lock_index_enabled, lock_index_grace_period`; compute keys once in `acquire_lock` and pass them down (`read_lock_key` is `nil` for write lock requests). Queueing helpers (`queue_lock_request`, `pipeline_lock_state`) take the lock index params last: `lock_name, queue_ttl, lock_index_enabled, lock_index_grace_period`. Lock-iterating modules take `lock_index_enabled` after their domain data (`scan_size:`/`with_info:` keywords + `lock_index_enabled:`; positional lists: right after the domain data (batch sizes, `dead_ttl`, `by_priority`), before the observability tail; swarm functions: last).
6. Document each new option with its own `@option`/`@param` YARD line (type, meaning, default source) and add it to the RBS method signature as a named param/keyword.
7. Keep hot-path code allocation-light: no per-call wrapper objects, no hash merging, no splats to build args, no `tap`/closures purely for argument plumbing; prefer passing existing locals.
8. Silence length cops locally (`# rubocop:disable Metrics/MethodLength`) rather than shortening signatures; `Metrics/ParameterLists` is disabled project-wide on purpose.
9. Client-wide modes are not per-call options: `config['lock_index_enabled']` is read inside the `Client` (and `Swarm`) method bodies and forwarded by name to the acquirers (`lock_index_enabled: config['lock_index_enabled']` / positional `config['lock_index_enabled']`), never added as a keyword of `lock`/`locks`/`clear_locks`/...: one call in another mode would break the lock index invariant (all lock acquirements of a client must maintain the index when its operations read it).
10. `lock`-family options exist in four `Client` methods: `lock`, `lock!`, `lock_series`, `lock_series!` (`AcquireLock.acquire_lock` and `LockSeries.lock_series` have their own keyword lists, with the same validations: duplicated on purpose). A new lock option is added to all of them; `lock_series` keeps one value for the whole series (e.g. `rw_mode`, `priority`); a tracing option common to all traced methods is added to all 14 of them and to the 9 info queries (overview "Tracing in the architecture"). Client-wide registries are read from `config` inside these methods and forwarded as internal keywords, never public keywords (`lock_priorities: config['lock_priorities']`, the priority names: `lock` and `lock_series` pass it, `lock!`/`lock_series!` delegate to them); the same for the client-wide lock keeper (`lock_keeper:`, the `Client#lock_keeper` object).

## Recommendations (proposed, not yet project policy)
1. For new internal functions with many same-typed params (e.g. several Integers/Booleans in a row), consider required keywords instead of positionals to prevent misordering; keep the list flat and explicit.
