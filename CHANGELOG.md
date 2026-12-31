## [Unreleased]
### Added
- *Brand New Feature*: **Tracing**: spans of the lock acquirement, hold and release, of the lock auto extension outcomes and of the lock
  mutation operations, sampled like logs and instrumentation (see README "Tracing"):
  - `RedisQueuedLocks::Tracing::OpenTelemetry` tracer (the `opentelemetry-api` gem of your application) or your own tracer (`start_span`, `start_root_span`, `add_event`, `finish_span`);
  - `RedisQueuedLocks::Tracing::OpenTelemetry::ParentBasedSampler`: follows the sampling decision of the current OpenTelemetry trace;
  - OpenTelemetry SDK instrumentation (opt-in `require 'redis_queued_locks/tracing/open_telemetry/instrumentation'`):
    `c.use 'RedisQueuedLocks::Tracing::OpenTelemetry'` makes the OpenTelemetry tracer the default of your clients;
  - `config['tracer']`, `config['trace_lock_try']`, `config['trace_sampling_enabled']`, `config['trace_sampling_percent']`, `config['trace_sampler']`;
  - `tracer:`, `trace_lock_try:`, `trace_sampling_enabled:`, `trace_sampling_percent:`, `trace_sampler:`, `trace_sample_this:` options of the traced methods;
  - `trace_attributes:` option of the traced methods: your custom attributes of the root span of the operation;
  - `config['trace_lock_names']` / `trace_lock_names:`: lock keys in the span attributes as is (`:plain`), as digests (`:digest`) or none (`:hidden`);
  - `config['trace_lock_key_digest_length']`: the length of the lock key digests (client-wide, 16 by default);
  - `config['trace_info_queries']` / `trace_info_queries:`: optional spans of the info queries (`#lock_info`, `#locks`, `#keys`, etc; disabled by default);
  - `config['lock_keeper.trace_ticks']`: the lock keeper ticks as root spans linked to the hold spans of the extended locks (opt-in);
- **[Claude instructions]** the observability rules cover tracing (trace visitors, one span per mutation operation, the sampling decision once per operation);
  the rules of the tracer port, the span attributes and the OpenTelemetry adapter; a version bump rebuilds the lockfile of the minimal
  OpenTelemetry bundle; the Steep pitfall of type annotations inside the line range of an `ensure`;
- **[Dev dependencies]** `opentelemetry-sdk`: the specs of the OpenTelemetry tracer (in-memory span exporter);
- **[CI]** the OpenTelemetry tracer specs also run with the minimal supported `opentelemetry-api` (`1.0.0`) and SDK (`1.0.3`), the RBS stub of the API is checked against the gem;
### Changed
- less load on the Redis server: `#lock` and `#lock_series` (`fail_fast: true` too), the read lock extensions of `#extend_lock_ttl` and the swarm host
  probes take fewer requests to Redis;
### Fixed
- `#lock_series`: the release repeated after an interruption could shorten the extended reentrant lock of the outer logic twice (this lock expired
  too early);

## [2.1.0] - 2026-12-15
### Added
- `#clear_locks_of_acquirer` (aka `#release_locks_of_acquirer`): release all locks and lock requests of the concrete acquirer id only
  (`"redis_queued_locks.release_locks_of_acquirer"` log and instrumentation event);
- `#clear_locks_of_host` (aka `#release_locks_of_host`): release all locks and lock requests of all acquirers of the concrete host id
  (`"redis_queued_locks.release_locks_of_host"` log and instrumentation event);
- **[Claude instructions]** code navigation rule: definitions and usages via the `LSP` tool (the ruby-lsp plugin enabled in `.claude/settings.json`), grep for text;
- **[Claude instructions]** explicit `nil` results rule: `return nil if ...`/`next nil if ...` where `nil` is the result, a bare `return`/`next`
  only in void methods and blocks whose value is not used;
- **[Dev dependencies]** `ruby-lsp`: the language server of the `LSP` tool (code navigation of Claude Code);
### Changed
- `#queue_info`/`#queues_info`: each lock request has the `"hst_id"` field (the host identifier of the acquirer);
- **[Claude instructions]** `@since`/`@version` of new code after the formal `2.0.0` release: the next minor version (`2.1.0`), never `2.0.0`;
- **[Claude instructions]** CHANGELOG also lists the changes of `.claude` instructions, CI, specs only and dev dependencies, marked by their area;
### Fixed
- the zombie flushing (`#flush_zombies` and the swarm), `#zombie_locks`/`#zombie_acquirers`/`#zombies_info` and `#lock_info`/`#locks_info`
  could fail on lock queue and readers registry members that are not RQL acquirer ids (manual writes);
- read lock operations (obtaining, info, `#keys`, release, extension) could fail with `Encoding::CompatibilityError` on a lock name and an acquirer id
  with non-ASCII bytes in different encodings (a binary lock name with a non-ASCII `uniq_identifier`, a non-ASCII lock name with a binary readers registry member);
- the lock acquirement errors (`#lock!`, `#lock_series!`, `timed` blocks) became `Encoding::CompatibilityError` on such strings and on lock
  series names in different encodings (a `timed` series failed before the block); error messages show lock keys and ids with `inspect`;

## [2.0.0] - 2026-11-09
### Changed
- A release with no changes, formalizing the next major version of the library. The last 7 releases have introduced a large number of significant major changes, which is why a new major version became necessary.

## [1.24.0] - 2026-11-09
### Added
- *Brand New Feature*: **Lock Auto Extending**: a block of code keeps its lock alive while it is running, and the crash of the process releases the lock by the TTL (see README "Lock Auto Extending"):
  - `auto_extend:`, `auto_extend_ttl:` and `max_hold_time_during_auto_extend:` options of `#lock`/`#lock!`/`#lock_series`/`#lock_series!`;
  - `config['is_auto_extended_by_default']`, `config['default_auto_extend_ttl']` and `config['default_max_hold_time_during_auto_extend']` (**!IMPORTANT**: set `max_hold_time_during_auto_extend` deliberately for your logic: `nil` or a period longer than your longest block of code; the default 1 hour is only a fallback);
  - `RedisQueuedLocks::LockKeeper::LockLease`: a block of code with a parameter gets its lease: `#hold_for` moves the hold limit while the block makes progress, `#lost?`, `#hold_time_left`;
  - `timed: true` with `auto_extend: true`: the block of code is limited by `max_hold_time_during_auto_extend` (or the moved limit) and is interrupted when the lock is lost: `TimedBlockExceedsMaxHoldTimeError`, `TimedBlockLostLockError` (fiber scheduler tasks too: through `Fiber::Scheduler#fiber_interrupt`, e.g. `async` >= 2.25);
  - `config['lock_keeper.*']`: the tuning of the lock keeper thread (idle timeout, wake-ups, retries, batching, schedule slots, fiber interruption wait);
  - instrumentation events and logs: `lock_auto_extended`, `lock_auto_extension_failed`, `auto_extended_lock_lost`, `lock_hold_limit_reached`, `lock_hold_limit_extended`; `try_lock.exit__reentrant_lock_is_changed` log;
### Removed
- `RedisQueuedLocks::Utilities::RUBY_OVER_4` and `RedisQueuedLocks::Utilities.ruby_over_4?`: always `true` (Ruby >= 4.0 is required);
### Fixed
- `#lock`/`#lock!`: a lock obtained right at the acquirement `timeout` was kept till its ttl while the acquirement failed
  with `:timeout_reached` (`LockAcquirementTimeoutError`);

## [1.23.1] - 2026-11-01
### Added
- `timed: true` of `#lock`/`#lock_series`: separate errors of the failures, both are `TimedLockTimeoutError` subclasses: `LockTtlTimeBudgetIsSpentError` (the block was not invoked: no time left) and `TimedBlockExceedsLockTtlError` (the block exceeded the lock TTL);
### Fixed
- `timed: true` of `#lock`/`#lock_series`: in some cases the time budget of the block could have been a little bit longer than the lock lifetime (2ms);

## [1.23.0] - 2026-11-01
### Added
- `#lock_series` instrumentation events and logs: `lock_series_obtaining_failed` of the series and the events of each lock of the series:
  `lock_series_intermediate_lock_obtained`, `lock_series_lock_obtained`, `lock_series_lock_obtaining_failed`;
- `reentrant_lock_keys` key of the `lock_series_obtained` and `lock_series_hold_and_release` events and logs;
- the logs of the series acquirement: `start_try_to_lock_series_cycle`, `dead_score_reached__reset_series_position`,
  `dequeue_from_lock_series_queues`, `decrease_lock_series`;
- RBS signatures of `#lock_series`/`#lock_series!`;
### Changed
- [**Breaking**] `#lock_series`/`#lock_series!` are no longer a proof of concept. The final feature design:
  - all locks are obtained atomically with the same TTL, nothing is held while the series waits, any order of the lock
    names is deadlock-free (see README "lock_series");
  - each lock gets exactly `ttl:` (it was `position * (ttl + retry_delay + retry_jitter)`);
  - `timeout:`, `retry_count:` and `queue_ttl:` limit the whole series (they limited each lock of the series);
  - a series without a block returns `{ ok: true, result: { lock_series:, rql_lock_series:, acq_id:, hst_id:, ts:, ttl: } }` (it returned `nil`);
  - a failed series has empty `acquired_locks:` and all locks in `missing_locks:`, `failed_on_lock:` can be `nil`;
  - the events and logs of `#lock` are not raised for the locks of the series: they are replaced by the `lock_series_*` events of each lock
    (`log_lock_try` logs stay per lock);
  - the messages of the retry limit and timeout errors name the series and the lock that blocks it;
  - an empty series raises `RedisQueuedLocks::ArgumentError`, duplicated lock names are one lock;
  - upgrade all processes that share these locks: older versions obtain a series lock by lock;
- [**Breaking**] `read_write_mode:` option of `#lock`/`#lock!`/`#lock_series`/`#lock_series!`/`#extend_lock_ttl` is renamed to `rw_mode:`;

## [1.22.0] - 2026-10-27
### Added
- *Brand New Feature*: **Lock Request Prioritization**: the `priority:` option of `#lock`/`#lock!`/`#lock_series`/`#lock_series!`
  (`-100..100`, `0` by default) orders the waiting `:queued` lock requests of both modes: strict priority, FIFO inside
  a priority; the obtained lock is never taken away (see README "Lock Request Prioritization"):
  - `config['default_lock_priority']`: the default priority of the client;
  - priority names: `config['lock_priorities']` (`:lowest`, `:low`, `:normal`, `:high`, `:highest` by default, custom names
    allowed), accepted by `priority:` and `config['default_lock_priority']`;
  - `#clear_dead_requests`: drops the dead lock requests of all priorities; the new `by_priority:` option reads only the first
    lock request of each priority (long lock queues with few priorities);
  - the new `log_lock_try` log `[redis_queued_locks.try_lock.dead_request_removed]`;
  - upgrade all processes that share locks before using positive priorities: older versions drop such lock requests as dead
    ones (the order breaks, the mutual exclusion is not affected);
### Changed
- `#queue_info`/`#queues_info`: each lock request has the `"priority"` field;
- the lock acquirement logs and instrumentation events carry the Integer `priority`, the try-lock logs that name another lock
  request carry its priority (see README `## Logging` / `### Instrumentation Events`);
- RBS: `RedisQueuedLocks::Config#[]` is typed per config key (unknown keys are type errors, dynamic `String` keys no longer
  type-check);
- RBS: `read_write_mode`, `access_strategy` and `conflict_strategy` of `Client` are typed as literal unions;
### Fixed
- a lock request requeued after waiting longer than its `queue_ttl` could lose its next attempt (a spent retry);
- the enabled lock index: locks without TTL adopted by `#reindex_locks` were skipped by all lock-iterating operations;

## [1.21.0] - 2026-10-13
### Added
- Logging and instrumentation of all operations that change Redis keys (the swarm is not covered yet; see README `## Logging` /
  `### Instrumentation Events`):
  - the `redis_queued_locks.lock_obtaining_failed` event and log (with the failure `result`);
  - the `redis_queued_locks.extend_lock_ttl`, `redis_queued_locks.clear_dead_requests` and `redis_queued_locks.reindex_locks`
    events and logs;
  - logs of the existing `explicit_lock_release`, `explicit_read_lock_release`, `explicit_all_locks_release` and
    `release_locks_of` events;
  - `#reindex_locks`: `logger:`, `instrumenter:`, `instrument:` and the log/instrumentation sampling options;
### Changed
- stricter validation: invalid values raise `RedisQueuedLocks::ArgumentError` (`RedisQueuedLocks::SwarmArgumentError` for
  the swarm methods, `RedisQueuedLocks::ConfigValidationError` for the config) instead of a silent misbehavior:
  - `ttl` of the lock methods and `milliseconds` of `#extend_lock_ttl`: positive `Integer`s;
  - the per-call numeric options: `Integer`s in the ranges of their config keys (`Float`s like `timeout: 0.5` are rejected);
  - the config: positive `Integer` TTLs, periods and batch/scan sizes;
  - `:meta`: reserved lock data keys are rejected as Symbol keys too;
- the internal timeout errors of `timed: true` and `timeout` are not `StandardError`s anymore: `rescue => e` /
  `rescue Timeout::Error` inside the block does not catch them (the public errors and results are the same);
### Fixed
- write locks with a non-positive `ttl` were reported as obtained without the mutual exclusion;
- non-positive config and per-call values broke the operations (endless `:dead_score_reached`, failing scans, stopped swarm
  loops, all hosts as zombies, `#extend_lock_ttl` shortening the lock, `#lock_series` locks with a near-zero ttl);
- Symbol keys of `:meta` overwrote the reserved lock data (broken reentrant locks, owner checks and lock info);
- a `rescue` inside a `timed` block or in a logger/instrumenter swallowed the lock timeouts: the block could run past
  the lock TTL, the acquirement timeout could be lost;
- a connection interrupted inside `WATCH` (lock timeouts, `Timeout.timeout` of your code) could abort the next transaction
  on it (e.g. a lock release); it is closed now;
- the `instrument:` option of `#unlock`, `#clear_locks`, `#clear_locks_of`/`#clear_current_locks` was not passed to the payload;
- `#lock_series` (PoC): logger/instrumenter errors broke the series call (the locks were kept till their ttl);
- `#locks_info`: the write lock info had no `"lock_key"` field (unlike `#lock_info`);
- the default log/instrumentation samplers were off by one percent (`0%` sampled ~1% of the cases);
- swarm: frozen `swarm.*.redis_config` hashes failed the swarm main loops with `FrozenError`;
- RBS: the missing `Client#current_acq_id` alias and the wrong `Client#queues_info` return type;
- README/YARD descriptions that did not match the code (config key names, `#lock` statuses, `#lock_info` fields, results of
  `#unlock`, `#clear_dead_requests` and `#extend_lock_ttl`);

## [1.20.0] - 2026-10-12
### Added
- *Brand New Feature*: **Lock Index** (opt-in: `config['lock_index_enabled']`, `false` by default): lock-iterating operations
  (`#locks`, `#queues`, `#keys`, `#clear_*`, the swarm) find locks through the `rql:index:locks` index instead of the keyspace
  `SCAN` (see README "Lock Index"):
  - a client-wide mode: use the same mode on all processes that share the Redis database;
  - `config['lock_index_grace_period']` and the `lock_index_grace_period:` lock option (`60_000` ms by default): the clock
    skew tolerance of the index;
  - lock request queues have TTL in the enabled mode (queues of dead acquirers expire by themselves);
  - `#reindex_locks`: adds the existing lock keys to the lock index (keys of older versions and of the disabled lock index
    are not found until then); **invoke it once after the lock index is enabled on all your processes**;
### Changed
- fewer Redis round trips of the lock acquirement: `#lock` with a block takes 4 instead of 7, a failed attempt - 3 instead
  of 6, a failed retry or a `fail_fast` attempt on an obtained lock - 1 instead of 3;
- `#unlock` (without read locks) and the `#lock_series` release take fewer round trips;
- SCAN-based operations make one keyspace pass with pipelined batches instead of a pass per key family and a round trip per key;
- `clear_locks_of__queue_scan_size` and `zombie_queue_scan_size` are the number of lock queues processed in one round trip;
- read lock data takes ~40% less memory (read locks of older versions are still supported);
- `#flush_zombies` (and the zombie flusher): lock requests of zombie hosts without locks are dropped too and reported in
  `deleted_zombie_acquirers`;

## [1.19.0] - 2026-10-11
### Added
- `#unlock_read` (aka `#release_read_lock`): the `acquirer_id:` option releases the read lock of another acquirer
  (`nil` by default: the current acquirer);

## [1.18.0] - 2026-10-11
### Added
- *Brand New Feature*: **Read/Write locks**: `read_write_mode:` of `#lock`/`#lock!`/`#lock_series`/`#lock_series!`
  (`:write` by default; `:read` is a shared lock that waits for the write lock only; see README "Read/Write Locks"):
  - `:queued` orders read and write lock requests in FIFO between modes (`:random` can starve writers);
  - reentrant read locks; a read-to-write upgrade fails with `:conflict_lock_upgrade` for `:work_through` /
    `:extendable_work_through`;
  - all lock operations (releases, cleanups, zombies, lock info, `#lock_series`) and `:meta` support read locks;
  - `#unlock_read` (aka `#release_read_lock`) with the `redis_queued_locks.explicit_read_lock_release` event;
  - `#extend_lock_ttl`: `read_write_mode:`, `identity:` and `all_read_locks:` options;
  - `rw_mode` in the lock logs and instrumentation payloads, `#lock_info`/`#locks_info` and `#queue_info`/`#queues_info`;
    new try-lock logs (see README `## Logging`);
  - `:meta`: `"rw_mode"` is a reserved lock data key;
  - RBS: `read_write_mode` is typed as `:read | :write`;
  - **all processes should use the RQL version with read/write locks** before read locks are used (write locks of older
    versions do not check read locks);
### Changed
- [**Breaking**] `#extend_lock_ttl` success result is `{ ok: true, result: { extended_locks_count: Integer } }` instead of
  `{ ok: true, result: :ttl_extended }`;
- `lock_series_obtained` instrumentation event (`#lock_series`, PoC): `:ts` is an epoch `Float` (was a `Time#to_s` string);
- a lock acquirement attempt makes fewer Redis calls;
### Fixed
- logs: an unclosed quote in `dequeue_from_lock_queue`, a missing space in `start_lock_series_obtaining`, `host_id` instead of
  `hst_id` in `extendable_reentrant_lock_obtained`;
- `#lock_series` (PoC):
  - a series failed without an exception (`raise_errors: false`) kept its obtained locks till their TTL;
  - the series released the reentrant locks of the outer logic of the same acquirer;
  - the series could delete a lock that expired during the block and was obtained by another acquirer;

## [1.17.0] - 2026-10-04
### Changed
- [**Breaking**] Minimal Ruby Version - **4.0** (previously - **3.3**):
  - removed `3.3` and `3.4` from `CI`;
- Swarm: isolated swarm elements (`RedisQueuedLocks::Swarm::SwarmElement::Isolated`, `FlushZombies`) are reworked
  to the Ruby 4 Ractor API: `Ractor.yield`/`Ractor#take` are replaced with `Ractor::Port`s (each element owns
  its own pair of ports: the results port is created in the main ractor where the swarm supervisor lives and the
  command port is created inside the element ractor), element ractor termination is tracked via `Ractor#monitor`;
- Swarm: isolated element ractor is terminated deterministically on `#try_kill!` / `#deswarm!`
  (all ractor threads are killed and joined);
- Swarm: `RedisQueuedLocks::Swarm::SwarmElement::Isolated` subclasses implement `#spawn_swarm_element!(results_port)`
  instead of `#swarm!`;
- Swarm: internal swarm element protocol (`Threaded` and `Isolated` command replies, isolated element handshake)
  uses bare scalars/primitives instead of `{ ok:, result: }` wrappers (the wrapper is kept for the public API only);
### Fixed
- `RedisQueuedLocks::Client#zombies_info`: default `lock_scan_size` was taken from the
  `swarm.flush_zombies.zombie_ttl` config instead of `swarm.flush_zombies.zombie_lock_scan_size`;

## [1.16.2] - 2026-02-06
### Fixed
- `lock_series` PoC:
  - acquired locks are not released when the block of code invoked under the lock series fails with
    an exception
  - `raise_errors: true` option incorrectly suppresses the lock releasing when the lock series
    reaches their obtaning limits

## [1.16.1] - 2026-01-28
### Changed
- `lock_series` PoC:
  - added own instrumentation visitor and log ivsitor (`RedisQueuedLocks::Acquirer::LockSeriesPoC::LogVisitor` and
   `RedisQueuedLocks::Acquirer::LockSeriesPoC::InstrVisitor` respectively) and all `lock_series`-related
   instrumentation/log methods were moved to these modules;
  - documentaiton updates;
- YARDOC documentaiton updates;
### Added
- `lock_series` PoC updates:
  - added missing instrumentation event `lock_series_obtained`;
  - added more data to the `detailed_event: true` lock invocation result:
    - `locks_release_strategy` - `:immediate_release_after_yield` or `:redis_key_ttl`
### Fixed
- `lock_series` PoC:
  - incorrect instrumentation/logs data:
    - `expire_lock_series` log and instrumentation event should not be produced
      when locks were obtained without a block of code (for this case obtained locks
      lives in redis with their TTL);
    - `locks_released_at` and `locks_hold_time` of the detailed invocation result (`detailed: true`)
      has nil values in case when locks are obtained without a block of code
      (lokcs are not released at this moment and lives in redis with their TTL);

## [1.16.0] - 2026-01-27
### Added
- Brand new Feature **"Lock series of locks"**
  - (*Proof of Concpet*-based implementation at the moment)
  - lock series of lock simultainously (and release them all at the finish of your the invocation of block of code under the obtained locks);
  - exmaple: `client.lock_series("a", "b", "c")` (or in exceptional-based way `client.lock_series!("a", "b", "c")`;
### Changed
- YARDOC documentation updates in order to prepare to the 100% yardoc-coverage;
- updated dev deps;
### Fixed
- fixed some yardoc documentation typos;

## [1.15.1] - 2025-10-22
### Fixed
- **Config Layer**:
  - some config keys has no correspondig validator so during config instantation
    custom configuraiton of these keys leads to **NoMethodError**. Missing validators were added and
    a correspondig test added too.

## [1.15.0] - 2025-10-17
### Changed
- `"redis_queud_locks.release_locks_of"` instrumentation event payload now includes `hst_id` and `acq_id`;

## [1.14.0] - 2025-10-17
### Added
- `#clear_locks_of`/`#release_locks_of`
- `#clear_current_locks`/`#release_current_locks`
- aliases for `RedisQueuedLocks::Client#current_acquirer_id`: `current_acq_id`, `acq_id`;
- aliases for `RedisQueuedLocks::Client#current_host_id`: `current_hst_id`, `hst_id`;
### Changed
- bumped ruby development version to 3.4.5;
- bumped development dependencies;
- (**internal**): `Process.clock_gettime` explicit invocations is moved to the `RedisQueuedLocks::Utils`;

## [1.13.0] - 2025-06-07
### Changed
- Updated development dependencies (`armitage-rubocop`, `rbs`, `steep`);
- Bumped development Ruby version (from `3.3.6` to `3.4.3`);
- CI is splitted to "mainstream ruby version" and "previous actually maintaned ruby versions";
- `Acquier` -> `Acquirer`, `Acquierment` -> `Acquirement` (typos):
  - [**Breaking**] Constant renaming: all constants and constant parts were renamed from `Acquier` to `Acquirer`;
  - [**Breaking**] Method and variable names renaming: all `acquier` text parts of method/variable names were renamed to `acquirer`;
  - [**Breaking**] Logs: all `acquier` text parts of each log message type were renamed to `acquirer`;
  - [**Breaking**] Instrumentation:  all `acquier` text parts of each event name were renamed to `acquirer`;
  - [**Breaking**] Exceptions: all `Acquierment` exception constant name parts were renamed to `Acquirement`;
- [**Breaking**] `RedisQueuedLocks::Data` is not used (**temporary**) as result type of some APIs.
  The reason is that this type can not be used as a record type in `steep`/`rbs` (working on it);
- [**Breaking**] Minimal Ruby Version - **3.3** (previously - **3.1**):
  - removed `3.1` and `3.2` from `CI`;
- [**Breaking**] Config layer was fully reworked in order to improve performance:
  - Config API has changed from "method invocation" to "hash key/value access/assignment" with a validation layer and config-data-access wrapping;
### Added
- **Type Checking**:
  - library codebase is fully typed;
  - integrated `RBS` with `Steep` that is configured on **strict mode** (see `sig` directory, `Steepfile` config, `sig/manifest.yml` and `rbs_collection.yml` for dependencies);
  - CI integration;
  - Integrated RBS linting to `Rubocop`;
- Test coverage (via `simplecov` with `html` and `lcov` formats). `minimum_coverage` config is temporary disabled (and the CI step is not configured yet) cuz we need to refactor tests in first;
- CI:
  - `rspec-retry` is temporary added until the tests are fully refactored;
  - typecheck steps: `TypeCheck (Static)` (based on `steep` checks) and `TypeCheck (Runtime)` (based on `RBS` runtime type checking/testing);
- Support for `ActiveSupport::BroadcastLogger` logger instances;

## [1.12.1]
### Changed
- Internal Private API: an internal Reentrant's Lock utility (`RedisQueuedLocks::Utilities::Lock`) basis
  is changed from `::Mutex` to `::Monitor` in order to use Ruby's Core C-based
  implementation (prevent some Ruby-runtime based GVL-oriented locking) of re-entrant locks
  instead of the custom Ruby-based implementation;
### Fixed
- `redis_queued_locks.lock_hold_and_release` instrumentation event has incorrect `acq_time` payload value
  (it incorrectly stores `lock_key` payload value);

## [1.12.0] - 2024-08-11
### Changed
- Timed blocks of code and their timeout errors: reduced error message object allocations;

## [1.11.0] - 2024-08-11
### Changed
- Lock Acquirement Timeout (`acq_timeout`/`queue_ttl`): more correct timeout error interception
  inside the `RedisQueuedLocks::Acquier::AcquireLock::WithAcqTimeout` logic that now raises and
  intercepts an internal timeout error class in order to prevent interceptions of
  other timeouts that can be raised from the wrapped block of code;

## [1.10.0] - 2024-08-11
### Changed
- Timed invocations (`"timeed blocks of code"` / `timed: true`):
  - the way of timeout error interception has been changed:
    - instead of the `rescue Timeout::Error` around the block of code the timeout interception
      now uses `Timeout#timeout`'s custom exception class/message replacement API;
    - `rescue Timeout::Error` can lead to incorrect exception interception: intercept block's-related
      Timeout::Error that is not RQL-related error;
- Updated development dependencies;
- Some minor readme updates;
### Added
- `RedisQueuedLocks::Swarm`: missing YARDocs;
- Separated `Logging Configuration` readme section (that is placed inside the main configuration section already);
- Separated `Instrumentation Configuration` readme section (that is placed inside the main configuration section already);
### Removed
- `RedisQueudLocks::Swarm`: some useless YARDocs;

## [1.9.0] - 2024-07-15
### Added
- Brand New Extremely Major Feature: **Swarm Mode** - eliminate zombie locks with a swarm:
  - works by `supervisor` + `actor model` abstractions;
  - all your ruby workers can become an element of the processs swarm;
  - each ruby worker of the swarm probes himself that he is alive;
  - worker that does not probes himselfs treats as a zombie;
  - worekr becomes dead when your ruby process is dead, or thread is dead or your ractor is dead;
  - each zombie's lock, acquirer and position in queue are flushed in background via `flush_zombies` swarm element;
  - the supervisor module keeps up and running each swarm melement (`probe_hosts` and `flush_zombies`):
    - cuz each element works in background and can fail by any unexpected exception the supervisor guarantees that your elements will ressurect after that;
  - each element can be deeply configured (and enabled/disabled);
  - abilities:
    - configurable swarming and deswarming (`#swarmize!`, `#deswarmize!`);
    - encapsulated swarm interface;
    - two fully isolated swarm elements: `probe_hosts` and `flush_zombies`;
    - supervisor that keeps all elements running and wokring;
    - an ability to check the swarm status (`#swarm_status`): who is working, who is dead, running status, internal main loop states, etc;
    - an abiltiy to check the swarm information (`#swarm_info`): showing the current swarm hosts and their last probes and current zombie status;
    - an ability to find zombie locks, zombie acquirers and zombie hosts (`#zombie_locks`, `#zombie_acquiers`, `#zombie_hosts`);
    - an ability to extract the full zombie information (`#zombies_info`/`#zombies`);
    - each zombie lock will be flushed in background by appropriated swarm element (`flush_zombies`);
    - deeply configurable zombie factors: zombie ttl, host probing period, supervisor check period;
    - an ability to manually probe hosts;
    - an ability to flush zombies manually;
    - you can made `swarm`-based logic by yourself (by manually runnable `#flush_zombies` and `#probe_hosts`);
  - summarized interface:
    - `#swarmize!`, `#deswarmize!`;
    - `#swarm_status`/`#swarm_state`, `#swarm_info`
    - `#zombie_locks`, `#zmobie_acquiers`, `#zombie_hosts`, `#zombies_info`/`#zombies`;
    - manual abilities: `#probe_hosts`, `#flush_zombies`;
  - **general note**: each swarm element should have their own `RedisClient` instance so each have their own redis-client configuration
    and each of the can be configured separately (**RedisClient** multithreading limitation and **Ractor** limitations);
- Added the `lock host` abstraction (`hst_id`):
  - each lock is hosted by some ruby workers so this fact is abstracted into the host identifier represended as a combination of `process_id`/`thread_id`/`ractor_id`/`uniq_identity`;
  - the ruby worker is a combination of `process_id`/`thread_id`/`ractor_id`/`uniq_identity`);
  - each lock stores the host id (`hst_id` field) indisde their data (for debugging purposes and zombie identification purposes);
  - every lock information method now includes `hst_id` field: `#lock_info`, `#lock_data`, `#locks_info`;
  - an ability to fetch the current host id (your ruby worker host id): `#current_host_id`;
  - an ability to fetch all possible host ids in the current Ractor (all possible and reachable ruby workers from the current ractor): `#possible_host_ids`;
  - extended `RedisQueuedLocks::TimedLocktimeoutError` message: added `hst_id` field data from the lock data;
- **Instrumentation** updates:
  - added the `hst_id` field to each locking-process-related instrumentation event;
- **Logging** updates:
  - added `hst_id` field to each locking-process-related log;
- **Logging/Instrumentation Sampling** updates:
  - an ability to mark any loggable/instrumentable method as sampled for instrumentation/logging despite of the enabled instrumentation/log sampling
    by providing the `log_sample_this: true` attribute and `instr_sample_this: true` attribute respectively;
- an alias for `#clear_locks`: `#release_locks`;
- an alias for `#unlock`: `#release_lock`;

## [1.8.0] - 2024-06-13
### Added
- A configurable option that enables the adding additional lock/queue data to "Acquirement Timeout"-related error messages for better debugging;
  - Configurable option is used beacuse of the extra error data requires some additional Redis requests that can be costly for memory/cpu/etc resources;
- An ability to get the current acquirer id (`RedisQueuedLocks::Client#current_acquirer_id`);
### Changed
- Added additional lock information to some exceptions that does not require extra Redis requests;

## [1.7.0] - 2024-06-12
### Added
- New feature: **Lock Access Strategy**: you can obtain a lock in different ways: `queued` (classic queued FIFO), `random` (get the lock immideatly if lock is free):
  - `:queued` is used by default (classic `redis_queued_locks` behavior);
  - `:random`: obtain a lock without checking the positions in the queue => if lock is free to obtain - it will be obtained;
### Changed
- Some logging refactorings, some instrumentation refactorings: the code that uses them is more readable and supportable;

## [1.6.0] - 2024-05-25
### Added
- New Feature: **Instrumentation Sampling**: configurable instrumentation sampling based on `weight` algorithm (where the weight is a percentage of RQL cases that should be logged);
- Missing instrumenter customization in public `RedisQueuedLocks::Client` methods;
- Documentation updates;

## [1.5.0] - 2024-05-23
### Added
- New Feature: **Log sampling** - configurable log sampling based on `weight` algorithm (where the weight is a percentage of RQL cases that should be logged);

## [1.4.0] - 2024-05-13
### Added
- `#lock`/`#lock!`: reduced memory allocaiton during `:meta` attribute type checking;
### Changed
- More accurate time analyzis operations;

## [1.3.1] - 2024-05-10
### Fixed
- `:meta` attribute type validation of `#lock`/`#lock!` was incorrect;
### Added
- documentation updates and clarifications;

## [1.3.0] - 2024-05-08
### Added
- **Major Feature**: support for **Reentrant Locks**;
- The result of lock obtaining now includes `:process` key that shows the type of logical process that obtains the lock
  (`:lock_obtaining`, `:extendable_conflict_work_through`, `:conflict_work_through`, `:dead_locking`);
- Added reentrant lock details to `RedisQueuedLocks::Client#lock_info` and `RedisQueuedLocks::Client#locks` method results;
- Documentation updates;
### Changed
- Logging: `redis_queued_locks.fail_fast_or_limits_reached__dequeue` log is renamed to `redis_queued_locks.fail_fast_or_limits_reached_or_deadlock__dequeue`
  in order to reflect the lock conflict failures too;

## [1.2.0] - 2024-04-27
### Added
- Documentation updates;
- Logging: support for `semantic_logger` loggers (see: https://logger.rocketjob.io/) (https://github.com/reidmorrison/semantic_logger)

## [1.1.0] - 2024-04-01
### Added
- Documentation updates:
  - more `#lock` examples;
  - added missing docs for `config.dead_request_ttl`;
  - some minor updates;
### Changed
- `#clear_dead_requests`: `:scan_size` is equal to `config[:lock_release_batch_size]` now (instead of to `config[:key_extraction_batch_size]`), cuz `#clear_dead_requests` works with lock releasing;

## [1.0.0] - 2024-04-01
- First Major Release;

## [0.0.40] - 2024-04-01
### Added
- `RedisQueuedLocks::Client#clear_dead_requests` implementation;
- Logger and instrumentation are passed everywhere where any changes in Redis (with locks and queus)
  are expected;
- New config `is_timed_by_default` (boolean, `false` by default) that reflects the `timed` option of `#lock` and `#lock!` methods;
- Ther result of `#unlock` is changed: added `:lock_res` and `:queue_res` result data in order to reflect
  what happened inside (`:released` or `:nothing_to_release`) and to adopt to the case when you trying
  to unlock the non-existent lock;
- A lot of documentation updates;
- Github CI Workflow;
### Changed
- `:rel_key_cnt` result of `#clear_locks` is more accurate now;

## [0.0.39] - 2024-03-31
### Added
- Logging:
  - added new log `[redis_queued_locks.fail_fast_or_limits_reached__dequeue]`;
- Client:
  - `#extend_lock_ttl` implementation;
### Changed
- Removed `RadisQueuedLocks::Debugger.debug(...)` injections;
- Instrumentation:
  - the `:at` payload field of `"redis_queued_locks.explicit_lock_release"` event and
  `"redis_queued_locks.explicit_all_locks_release"` event is changed from `Integer` to `Float`
  in order to reflect micro/nano seconds too for more accurate time value;
- Lock information:
  - the lock infrmation extracting now uses `RedisClient#pipelined` instead of `RedisClient#mutli` cuz
    it is more reasonable for information-oriented logic (the queue information extraction works via `pipelined` invocations for example);
- Logging:
  - log message is used as a `message` (not `pragma`) according to `Logger#debug` signature;

## [0.0.38] - 2024-03-28
### Changed
- Minor update (dropped useless constant);

## [0.0.37] - 2024-03-28
### Changed
- `#queues_info`: `:contains` is renamed to `:reqeusts` in order to reflect it's domain area;

## [0.0.36] - 2024-03-28
### Added
- Requirements:
  - redis version: `>= 7.x`;
  - redis protocol: `RESP3`;
- Additional debugging methods:
  - `#locks_info` (or `#locks(with_info: true)`) - get obtained locks with their info;
  - `#queus_info` (or `#queues(with_info: true`) - get active lock queues with their info;

## [0.0.35] - 2024-03-26
### Changed
- The random unique client instance identifier now uses 16-byte strings instead of 10-bytes in order to prevent potential collisions;

## [0.0.34] - 2024-03-26
### Changed
- Removing the acquirer from the request queue during the lock obtaining logic is using more proper and accurate `ZREM` now instead of `ZPOPMIN`;

## [0.0.33] - 2024-03-26
### Added
- Logging: added current lock data info to the detailed `#try_to_lock` log to the cases when lock is still obtained. It is suitable
  when you pass a custom metadata with lock obtainer (for example: the current string of code) and want to see this information
  in logs when you can not acquire the concrete lock long time;

## [0.0.32] - 2024-03-26
### Added
- Support for custom metadata that merged to the lock data. This data also returned from `RedisQueudLocks::Client#lock_info` method;
  - Custom metadata should be represented as a `key => value` `Hash` (`nil` by default);
  - Custom metadata values is returned as raw data from Redis (commonly as strings);
  - Custom metadata can not contain reserved lock data keys;
- Reduced some memory consuption;
### Changed
- `RedisQueuedLocks::Client#lock_info`: hash key types of method result is changed from `Symbol` type to `String` type;
- `RedisQueuedLocks::Client#queue_info`: hash key types of method result is changed from `Symbol` type to `String` type;

## [0.0.31] - 2024-03-25
### Changed
- `:metadata` renamed to `:instrument` in order to reflect its domain area;
- `:metadata` is renamed to `:meta` and reserved for future updates;

## [0.0.30] - 2024-03-23
### Fixed
- Re-enqueue problem: fixed a problem when the expired lock requests were infinitly re-added to the lock queue
  and immediately removed from the lock queue rather than being re-positioned. It happens when the lock request
  ttl reached the queue ttl, and the new request now had the dead score forever (fix: its score now will be correctly
  recalculated from the current time at the dead score time moment);
### Added
- Logging: more detailed logs to the `RedisQueuedLocks::Acquier::AcquierLock` logic and its sub-modules:
  - added new logs;
  - added `queue_ttl` to each log;

## [0.0.29] - 2024-03-23
### Added
- Logging: added more detailed logs to `RedisQueuedLocks::Acquier::AcquireLock::TryToLock`;

## [0.0.28] - 2024-03-21
### Added
- Logging: added `acq_id` to every log message;
- Logging: updated documentation;

## [0.0.27] - 2024-03-21
### Changed
- Better acquirer position accuracy: acquirer position in lock queue
  should be represented as EPOCH in seconds+microseconds (previously: simply in seconds);

## [0.0.26] - 2024-03-21
### Added
- Logging: add `acquier_id`;

## [0.0.25] - 2024-03-21
### Changed
- Minor logs stylization;

## [0.0.24] - 2024-03-21
### Added
- An optional ability to log each try of lock obtaining (see `RedisQueuedLocks::Acquier::AcquireLock::TryToLock.try_to_lock`);

## [0.0.23] - 2024-03-21
### Changed
- Composed redis commands are invoked from the same *one* conenction
  (instead of mutiple connection fetching from redis connection pool on each redis command);

## [0.0.22] - 2024-03-21
### Added
- Logging infrastructure. Initial implementation includes the only debugging features.

## [0.0.21] - 2024-03-19
### Changed
- Refactored `RedisQueuedLocks::Acquier`;

## [0.0.20] - 2024-03-14
### Added
- An ability to provide custom metadata to `lock` and `lock!` methods that will be passed
  to the instrumentation level inside the `payload` parameter with `:meta` key;

## [0.0.19] - 2024-03-12
### Added
- An ability to set the invocation time period to the block of code invoked under
  the obtained lock;

## [0.0.18] - 2024-03-04
### Changed
- Semantic results for methods returning `{ ok: true/false, result: Any }` hash objects.
  Now these objects are represented as `RedisQueuedLocks::Data` objects inherited from `Hash`;

## [0.0.17] - 2024-02-29
### Added
- `RedisQueuedLocks::Client#locks` - list of obtained locks;
- `RedisQueuedLocks::Client#queues` - list of existing lock request queus;
- `RedisQueuedLocks::Client#keys` - get list of taken locks and queues;

## [0.0.16] - 2024-02-29
### Fixed
- Execution delay formula returns the value "in seconds" (should be "in milliseconds");

## [0.0.15] - 2024-02-28
### Added
- An ability to fail fast if the required lock is already obtained;

## [0.0.14] - 2024-02-28
### Changed
- Minor documentation updates;

## [0.0.13] - 2024-02-27
### Changed
- Minor development updates;

## [0.0.12] - 2024-02-27
### Changed
- Deleted `redis expiration error` (1 millisecond time drift) from lock ttl calculation;

## [0.0.11] - 2024-02-27
### Changed
- Minor documentation updates;

## [0.0.10] - 2024-02-27
### Changed
- Minor documentation updates;

## [0.0.9] - 2024-02-27
### Changed
- The lock acquirer identifier (`acq_id`) now includes the fiber id, the ractor id and an unique per-process
  10 byte string. It is added in order to prevent collisions between different processes/pods
  that will have the same process id / thread id identifiers (cuz it is an object_id integers) that can lead
  to the same position with the same `acq_id` for different processes/pods in the lock request queue.

## [0.0.8] - 2024-02-27
### Added
- `RedisQueuedLock::Client#locked?`
- `RedisQueuedLock::Client#queued?`
- `RedisQueuedLock::Client#lock_info`
- `RedisQueuedLock::Client#queue_info`

## [0.0.7] - 2024-02-27
### Changed
- Minor documentation updates;

## [0.0.6] - 2024-02-27
### Changed
- Major documentation updates;
- `RedisQueuedLock#release_lock!` now returns detaield semantic result;
- `RediSQueuedLock#release_all_locks!` now returns detailed semantic result;

## [0.0.5] - 2024-02-26
### Changed
- Minor gem update with documentation and configuration updates inside.

## [0.0.4] - 2024-02-26
### Changed
- changed default configuration values of `RedisQueuedLocks::Client` config;

## [0.0.3] - 2024-02-26
### Changed
- Instrumentation events:
  - `"redis_queued_locks.explicit_all_locks_release"`
    - re-factored with fully pipelined invocation;
    - removed `rel_queue_cnt` and `rel_lock_cnt` because of the pipelined invocation
      misses the concrete results and now we can receive only "released redis keys count";
    - adde `rel_keys` payload data (released redis keys);

## [0.0.2] - 2024-02-26
### Added
- Instrumentation events:
  - `"redis_queued_locks.lock_obtained"`;
  - `"redis_queued_locks.lock_hold_and_release"`;
  - `"redis_queued_locks.explicit_lock_release"`;
  - `"redis_queued_locks.explicit_all_locks_release"`;

## [0.0.1] - 2024-02-26

- Still the initial release version;
- Downgrade the minimal Ruby version requirement from 3.2 to 3.1;

## [0.0.0] - 2024-02-25

- Initial release
