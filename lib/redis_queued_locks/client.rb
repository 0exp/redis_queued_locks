# frozen_string_literal: true

# @api public
# @since 1.0.0
# @version 2.2.0
# rubocop:disable Metrics/ClassLength
class RedisQueuedLocks::Client
  # @return [RedisClient]
  #
  # @api private
  # @since 1.0.0
  attr_reader :redis_client

  # NOTE: attr_access here is chosen intentionally in order to have an ability to change
  #  uniq_identity value for debug purposes in runtime;
  # @return [String]
  #
  # @api private
  # @since 1.0.0
  attr_accessor :uniq_identity

  # @return [RedisQueuedLocks::Swarm]
  #
  # @api private
  # @since 1.9.0
  attr_reader :swarm

  # @return [RedisQueuedLocks::Config]
  #
  # @api public
  # @since 1.13.0
  attr_reader :config

  # @return [RedisQueuedLocks::LockKeeper]
  #
  # @api private
  # @since 1.24.0
  attr_reader :lock_keeper

  # @param redis_client [RedisClient]
  #   Redis connection manager, which will be used for the lock acquirerment and distribution.
  #   It should be an instance of RedisClient.
  # @param configuration [Block]
  #   Custom configs for in-runtime configuration.
  # @return [void]
  #
  # @api public
  # @since 1.0.0
  # @version 1.24.0
  def initialize(redis_client, &configuration)
    @config = RedisQueuedLocks::Config.new(&configuration)
    @uniq_identity = config['uniq_identifier'].call
    @redis_client = redis_client
    @lock_keeper = RedisQueuedLocks::LockKeeper.new(self)
    @swarm = RedisQueuedLocks::Swarm.new(self)
    @swarm.swarm! if config['swarm.auto_swarm']
  end

  # @param configuration [Block]
  # @return [void]
  #
  # @api public
  # @since 1.13.0
  def configure(&configuration)
    config.configure(&configuration)
  end

  # @return [Hash<Symbol,Boolean|Symbol>]
  #
  # @api public
  # @since 1.9.0
  def swarmize!
    swarm.swarm!
  end

  # @return [Hash<Symbol,Boolean|Symbol>]
  #
  # @api public
  # @since 1.9.0
  def deswarmize!
    swarm.deswarm!
  end

  # @option zombie_ttl [Integer]
  # @return [Hash<String,Hash<Symbol,Float|Time>>]
  #
  # @api public
  # @since 1.9.0
  # @version 1.21.0
  def swarm_info(zombie_ttl: config['swarm.flush_zombies.zombie_ttl'])
    swarm.swarm_info(zombie_ttl:)
  end

  # @return [Hash<Symbol,Boolean|<Hash<Symbol,Boolean>>]
  #
  # @api public
  # @since 1.9.0
  def swarm_status
    swarm.swarm_status
  end
  alias_method :swarm_state, :swarm_status

  # @return [Hash<Symbol,Boolean|String|Float>]
  #
  # @api public
  # @since 1.9.0
  def probe_hosts
    swarm.probe_hosts
  end

  # @option zombie_ttl [Integer]
  # @option lock_scan_size [Integer]
  # @option queue_scan_size [Integer]
  # @return [Hash<Symbol,Boolean|Set<String>>]
  #
  # @api public
  # @since 1.9.0
  # @version 1.21.0
  def flush_zombies(
    zombie_ttl: config['swarm.flush_zombies.zombie_ttl'],
    lock_scan_size: config['swarm.flush_zombies.zombie_lock_scan_size'],
    queue_scan_size: config['swarm.flush_zombies.zombie_queue_scan_size']
  )
    swarm.flush_zombies(zombie_ttl:, lock_scan_size:, queue_scan_size:)
  end

  # @option zombie_ttl [Integer]
  # @option lock_scan_size [Integer]
  # @return [Set<String>]
  #
  # @api public
  # @since 1.9.0
  # @version 1.21.0
  def zombie_locks(
    zombie_ttl: config['swarm.flush_zombies.zombie_ttl'],
    lock_scan_size: config['swarm.flush_zombies.zombie_lock_scan_size']
  )
    swarm.zombie_locks(zombie_ttl:, lock_scan_size:)
  end

  # @option zombie_ttl [Integer]
  # @option lock_scan_size [Integer]
  # @return [Set<String>]
  #
  # @api public
  # @since 1.9.0
  # @version 1.21.0
  def zombie_acquirers(
    zombie_ttl: config['swarm.flush_zombies.zombie_ttl'],
    lock_scan_size: config['swarm.flush_zombies.zombie_lock_scan_size']
  )
    swarm.zombie_acquirers(zombie_ttl:, lock_scan_size:)
  end

  # @option zombie_ttl [Integer]
  # @return [Set<String>]
  #
  # @api public
  # @since 1.9.0
  # @version 1.21.0
  def zombie_hosts(zombie_ttl: config['swarm.flush_zombies.zombie_ttl'])
    swarm.zombie_hosts(zombie_ttl:)
  end

  # @return [Hash<Symbol,Set<String>>]
  #   Format: {
  #     zombie_hosts: <Set<String>>,
  #     zombie_acquirers: <Set<String>>,
  #     zombie_locks: <Set<String>>
  #   }
  #
  # @api public
  # @since 1.9.0
  # @version 1.21.0
  def zombies_info(
    zombie_ttl: config['swarm.flush_zombies.zombie_ttl'],
    lock_scan_size: config['swarm.flush_zombies.zombie_lock_scan_size']
  )
    swarm.zombies_info(zombie_ttl:, lock_scan_size:)
  end
  alias_method :zombies, :zombies_info

  # @param lock_name [String]
  #   Lock name to be obtained.
  # @option ttl [Integer]
  #   - Lock's time to live (in milliseconds);
  #   - a positive Integer;
  #   - pre-configured in `config['default_lock_ttl']`;
  # @option queue_ttl [Integer]
  #   Lifetime of the acuier's lock request. In seconds.
  # @option lock_index_grace_period [Integer]
  #   - The lock index score margin over the lock key lifetime (in milliseconds): the lock name
  #     stays in the lock index (`rql:index:locks`) for this period after the expiration of
  #     the lock keys;
  #   - should be greater than the client clock skew between your hosts plus the network latency;
  #   - used only with the enabled lock index (`config['lock_index_enabled']`, the client-wide
  #     mode: the lock index is maintained by all lock acquirements of the client);
  #   - pre-configured in `config['lock_index_grace_period']`;
  # @option timeout [Integer,NilClass]
  #   Time period whe should try to acquire the lock (in seconds). Nil means "without timeout"
  #   (`0` is the same as `nil`).
  # @option timed [Boolean]
  #   - Limit the invocation time period of the passed block of code by the lock's TTL;
  #   - with `auto_extend: true`: by `max_hold_time_during_auto_extend`, and the block of code is
  #     interrupted when the lock is lost;
  # @option auto_extend [Boolean]
  #   - Keep the lock alive while the passed block of code is running: the block of code can run
  #     longer than the lock's TTL, the crash of the process releases the lock by the TTL (the TTL
  #     becomes a lease): one background thread per client extends the locks of all such blocks;
  #   - a lock that is lost during the block of code (the expired lease, `#unlock`) is reported by
  #     logs and instrumentation and the block of code continues to work (use `timed: true` to
  #     interrupt it); it is never revived, and the next owner of the lock does not lose it after
  #     the block of code;
  #   - has no effect without a block of code;
  #   - the block of code gets its lease (`RedisQueuedLocks::LockKeeper::LockLease`) when it takes
  #     an argument:
  #     `#hold_for` moves the hold limit while the block makes progress, `#lost?`,
  #     `#hold_time_left`;
  #   - see README "Lock auto extension" for the limits of a background thread;
  #   - pre-configured in `config['is_auto_extended_by_default']`;
  # @option auto_extend_ttl [Integer,NilClass]
  #   - How long the lock lives after each auto extension (in milliseconds; it is not a sum: the
  #     lock lives this time from the moment of the extension): the lifetime of the lock after a
  #     crash and the tolerance of the extension to stalls of the process (2/3 of this value);
  #     extensions are made each `auto_extend_ttl / 3`;
  #   - `nil` means the lock's TTL (`ttl`);
  #   - pre-configured in `config['default_auto_extend_ttl']`;
  # @option max_hold_time_during_auto_extend [Integer,NilClass]
  #   - The protection of an auto extended lock against blocks of code that never finish: a block
  #     that hangs forever (an endless loop, a call without a timeout) or a block abandoned midway
  #     (a fiber that is never resumed: its `ensure` never runs and the lock is not released); such
  #     a block looks like a running one, and without a limit its lock is extended till the end of
  #     the process;
  #   - the limit of the auto extension (in milliseconds, from the start of the successful lock
  #     acquirement attempt): the lock expires by this time and the block of code continues to
  #     work (use `timed: true` to interrupt it);
  #   - !IMPORTANT: configure it yourself, deliberately, for your logic: `nil` or a period that is
  #     longer than your longest block of code (a longer block of code loses its lock at the
  #     limit); the default of `config['default_max_hold_time_during_auto_extend']` (1 hour) is
  #     only a fallback;
  #   - a block of code that makes progress can move it
  #     (`RedisQueuedLocks::LockKeeper::LockLease#hold_for`);
  #   - it should not be less than `ttl` for an auto extended lock;
  #   - `nil` means no limit (a stuck block of code holds the lock till the end of the process);
  #   - pre-configured in `config['default_max_hold_time_during_auto_extend']`;
  # @option retry_count [Integer,NilClass]
  #   How many times we should try to acquire a lock. Nil means "infinite retries".
  # @option retry_delay [Integer]
  #   A time-interval between the each retry (in milliseconds).
  # @option retry_jitter [Integer]
  #   Time-shift range for retry-delay (in milliseconds).
  # @option raise_errors [Boolean]
  #   Raise errors on library-related limits such as timeout or failed lock obtain.
  # @option identity [String]
  #   Unique acquire identifier that is also should be unique between processes and pods
  #   on different machines. By default the uniq identity string is
  #   a 16-character hex string (`SecureRandom.hex(8)`).
  # @option fail_fast [Boolean]
  #   - Should the required lock to be checked before the try and exit immidietly if lock is
  #   already obtained;
  #   - Should the logic exit immidietly after the first try if the lock was obtained
  #   by another process while the lock request queue was initially empty;
  # @option conflict_strategy [Symbol]
  #   - The conflict strategy mode for cases when the process that obtained the lock
  #     want to acquire this lock again;
  #   - By default uses `:wait_for_lock` strategy;
  #   - pre-confured in `config['default_conflict_strategy']`;
  #   - Supports:
  #     - `:work_through` - continue working under the lock without lock's TTL extension;
  #     - `:extendable_work_through` - continue working under the lock with lock's TTL extension;
  #     - `:wait_for_lock` - (default) - work in classic way
  #       (with timeouts, retry delays, retry limits, etc - in classic way :));
  #     - `:dead_locking` - fail with deadlock exception;
  # @option rw_mode [Symbol]
  #   - The lock mode (read/write lock semantics);
  #   - `:write` mode is used by default;
  #   - Supports:
  #     - `:write` - exclusive lock: waits for the write lock and for all read locks;
  #     - `:read` - shared lock: waits for the write lock only (read locks of different
  #       acquirers do not block each other);
  #   - `:queued` access strategy orders read and write lock requests in FIFO between modes
  #     (read lock request waits for earlier write lock requests, write lock request waits for
  #     earlier read and write lock requests) so writers are not starved by readers;
  #   - `:random` access strategy: the lock request does not wait for earlier requests (no order
  #     between modes: a continuous flow of readers can starve writers), but it is queued like any
  #     lock request (`:queued` lock requests wait for it);
  #   - read lock specifics:
  #     - read lock is released (with a block of code) or expired (by `ttl`) independently
  #       of other read locks; `#unlock` releases all read locks and the write lock;
  #     - each read lock has its own data (acquirer, host, timestamp, ttl, `:meta`, reentrant
  #       lock data) that is returned by `#lock_info` for each reader;
  #   - same-process conflicts (`conflict_strategy`) work for both modes:
  #     - read lock request under the obtained write lock (or read lock) works as a reentrant
  #       lock of the obtained lock;
  #     - write lock request under the obtained read lock (read-to-write lock upgrade) fails with
  #       `RedisQueuedLocks::ConflictLockObtainError` for any conflict strategy except
  #       `:wait_for_lock` (it waits for the read lock expiration);
  # @option access_strategy [Symbol]
  #   - The way in which the lock will be obtained;
  #   - By default it uses `:queued` strategy;
  #   - Supports following strategies:
  #     - `:queued` (FIFO): the classic queued behavior (default), your lock will be
  #       obitaned if you are first in queue and the required lock is free;
  #     - `:random` (RANDOM): obtain a lock without checking the positions in the queue
  #       (but with checking the limist, retries, timeouts and so on). if lock is
  #       free to obtain - it will be obtained;
  #   - pre-configured in `config['default_access_strategy']`;
  # @option priority [Integer,Symbol]
  #   - The lock request priority: an Integer from `-100` (the lowest) to `100` (the highest),
  #     `0` by default (`RedisQueuedLocks::Resource::MIN_LOCK_PRIORITY`..`MAX_LOCK_PRIORITY`),
  #     or a priority name of `config['lock_priorities']` (`:lowest` (-100), `:low` (-50),
  #     `:normal` (0), `:high` (50), `:highest` (100) by default; the application can define its
  #     own names, `merge` keeps the default ones:
  #     `config['lock_priorities'] = config['lock_priorities'].merge(payment: 90, email: -10)`);
  #   - `:queued` access strategy: the lock request is placed in the lock request queue after all
  #     requests of the same or higher priority and before all requests of the lower priority
  #     (strict priority, FIFO inside the same priority; read and write lock requests too);
  #   - `:random` access strategy: the lock request does not wait for its turn (it ignores the order
  #     of the lock request queues and the priorities of other requests), but it is queued at the
  #     position of its priority like a `:queued` one: `:queued` lock requests wait for it;
  #   - the obtained lock is never taken away: the priority orders the waiting lock requests;
  #   - positive priorities need all processes that share the lock on RQL versions with priorities
  #     (older versions drop such lock requests as dead ones: the order is broken, the mutual
  #     exclusion is not affected); `0` and negative priorities work with older versions too;
  #   - pre-configured in `config['default_lock_priority']`;
  # @option meta [NilClass,Hash<String|Symbol,Any>]
  #   - A custom metadata wich will be passed to the lock data in addition to the existing data;
  #   - Metadata can not contain reserved lock data keys;
  # @option detailed_acq_timeout_error [Boolean]
  #  - When the lock acquirement try reached the acquirement time limit (:timeout option) the
  #    `RedisQueuedLocks::LockAcquirementTimeoutError` is raised (when `raise_errors` option
  #    set to `true`). The error message contains the lock key name and the timeout value).
  #  - <true> option adds the additional details to the error message:
  #    - current lock queue state (you can see which acquirer blocks your request and
  #      how much acquirers are in queue);
  #    - current lock data stored inside (for example: you can check the current acquirer and
  #      the lock meta state if you store some additional data there);
  #  - Realized as an option because of the additional lock data requires two additional Redis
  #    queries: (1) get the current lock from redis and (2) fetch the lock queue state;
  #  - These two additional Redis queries has async nature so you can receive
  #    inconsistent data of the lock and of the lock queue in your error emssage because:
  #    - required lock can be released after the error moment and before the error message build;
  #    - required lock can be obtained by other process after the error moment and
  #      before the error message build;
  #    - required lock queue can reach a state when the blocking acquirer start to obtain the lock
  #      and moved from the lock queue after the error moment and before the error message build;
  #  - You should consider the async nature of this error message and should use received data
  #    from error message correspondingly;
  #  - pre-configred in `config['detailed_acq_timeout_error']`;
  # @option logger [::Logger,#debug]
  #   - Logger object used from the configuration layer (see config['logger']);
  #   - See `RedisQueuedLocks::Logging::VoidLogger` for example;
  #   - Supports `SemanticLogger::Logger` (see "semantic_logger" gem)
  # @option log_lock_try [Boolean]
  #   - should be logged the each try of lock acquiring (a lot of logs can
  #     be generated depending on your retry configurations);
  #   - see `config['log_lock_try']`;
  # @option instrumenter [#notify]
  #   - Custom instrumenter that will be invoked via #notify method with `event` and `payload` data;
  #   - See RedisQueuedLocks::Instrument::ActiveSupport for examples and implementation details;
  #   - See [Instrumentation](#instrumentation) section of docs;
  #   - pre-configured in `config['instrumenter']` with void notifier
  #     (`RedisQueuedLocks::Instrument::VoidNotifier`);
  # @option instrument [NilClass,Any]
  #   - Custom instrumentation data wich will be passed to the instrumenter's payload
  #     with :instrument key;
  # @option log_sampling_enabled [Boolean]
  #   - enables <log sampling>: only the configured percent of RQL cases will be logged;
  #   - disabled by default;
  #   - works in tandem with <config['log_sampling_percent'] and <config['log_sampler']>;
  # @option log_sampling_percent [Integer]
  #   - the percent of cases that should be logged;
  #   - take an effect when <config['log_sampling_enabled']> is true;
  #   - works in tandem with <config['log_sampling_enabled']> and <config['log_sampler']> configs;
  # @option log_sampler [#sampling_happened?,Module<RedisQueuedLocks::Logging::Sampler>]
  #   - percent-based log sampler that decides should be RQL case logged or not;
  #   - works in tandem with <config['log_sampling_enabled']> and
  #     <config['log_sampling_percent']> configs;
  #   - based on the ultra simple percent-based (weight-based) algorithm that uses SecureRandom.rand
  #     method so the algorithm error is ~(0%..13%);
  #   - you can provide your own log sampler with bettter algorithm that should realize
  #     `sampling_happened?(percent) => boolean` interface
  #     (see `RedisQueuedLocks::Logging::Sampler` for example);
  # @option log_sample_this [Boolean]
  #   - marks the method that everything should be logged despite the enabled log sampling;
  #   - makes sense when log sampling is enabled;
  # @option instr_sampling_enabled [Boolean]
  #   - enables <instrumentaion sampling>: only the configured percent
  #     of RQL cases will be instrumented;
  #   - disabled by default;
  #   - works in tandem with <config['instr_sampling_percent']> and <config['instr_sampler']>;
  # @option instr_sampling_percent [Integer]
  #   - the percent of cases that should be instrumented;
  #   - take an effect when <config['instr_sampling_enabled']> is true;
  #   - works in tandem with <config['instr_sampling_enabled']>
  #     and <config['instr_sampler']> configs;
  # @option instr_sampler [#sampling_happened?,Module<RedisQueuedLocks::Instrument::Sampler>]
  #   - percent-based log sampler that decides should be RQL case instrumented or not;
  #   - works in tandem with <config['instr_sampling_enabled']> and
  #     <config['instr_sampling_percent']> configs;
  #   - based on the ultra simple percent-based (weight-based) algorithm that uses SecureRandom.rand
  #     method so the algorithm error is ~(0%..13%);
  #   - you can provide your own log sampler with bettter algorithm that should realize
  #     `sampling_happened?(percent) => boolean` interface
  #     (see `RedisQueuedLocks::Instrument::Sampler` for example);
  # @option instr_sample_this [Boolean]
  #   - marks the method that everything should be instrumneted
  #     despite the enabled instrumentation sampling;
  #   - makes sense when instrumentation sampling is enabled;
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  #   - Custom tracer that will receive the spans of RQL logic (see the "Tracing" section of docs);
  #   - See `RedisQueuedLocks::Tracing::OpenTelemetry` (OpenTelemetry) for example;
  #   - pre-configured in `config['tracer']` with void tracer (`RedisQueuedLocks::Tracing::VoidTracer`);
  # @option trace_lock_try [Boolean]
  #   - should be traced each try of lock acquiring with its own span (a lot of spans can be
  #     generated depending on your retry configurations);
  #   - see `config['trace_lock_try']`;
  # @option trace_sampling_enabled [Boolean]
  #   - enables <trace sampling>: only the configured percent of RQL cases will be traced;
  #   - disabled by default;
  #   - works in tandem with <config['trace_sampling_percent']> and <config['trace_sampler']>;
  # @option trace_sampling_percent [Integer]
  #   - the percent of cases that should be traced;
  #   - take an effect when <config['trace_sampling_enabled']> is true;
  #   - works in tandem with <config['trace_sampling_enabled']> and <config['trace_sampler']>
  #     configs;
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  #   - percent-based trace sampler that decides should be RQL case traced or not;
  #   - works in tandem with <config['trace_sampling_enabled']> and
  #     <config['trace_sampling_percent']> configs;
  #   - `RedisQueuedLocks::Tracing::OpenTelemetry::ParentBasedSampler` follows the sampling
  #     decision of the current OpenTelemetry trace (the percent is used for root operations only);
  #   - you can provide your own trace sampler that should realize
  #     `sampling_happened?(percent) => boolean` interface
  #     (see `RedisQueuedLocks::Tracing::Sampler` for example);
  # @option trace_sample_this [Boolean]
  #   - marks the method that everything should be traced despite the enabled trace sampling;
  #   - makes sense when trace sampling is enabled;
  # @option trace_lock_names [Symbol]
  #   - the lock names in the span attributes: `:plain` (the lock keys), `:digest` (the first 16
  #     hex characters of the SHA-256 digest of the lock key), `:hidden` (no lock keys);
  #   - pre-configured in `config['trace_lock_names']`;
  # @option trace_attributes [Hash<String,Any>,NilClass]
  #   - custom attributes of the root span of the operation (your attribute names, recorded
  #     as is; String, Symbol, Integer, Float, Boolean values or Arrays of them);
  #   - `nil` by default;
  # @yield A block of code that should be executed after the successfully acquired lock.
  # @yieldparam lease [RedisQueuedLocks::LockKeeper::LockLease]
  #   The lease of an auto extended block of code (`auto_extend: true`, a block with arguments).
  # @yieldreturn [Any]
  # @return [Hash<Symbol,Any>,yield]
  #   - Format: { ok: true/false, result: Symbol/Hash }.
  #   - If block is given the result of block's yield will be returned.
  #
  # @api public
  # @since 1.0.0
  # @version 2.2.0
  # rubocop:disable Metrics/MethodLength
  def lock(
    lock_name,
    ttl: config['default_lock_ttl'],
    queue_ttl: config['default_queue_ttl'],
    lock_index_grace_period: config['lock_index_grace_period'],
    timeout: config['try_to_lock_timeout'],
    timed: config['is_timed_by_default'],
    auto_extend: config['is_auto_extended_by_default'],
    auto_extend_ttl: config['default_auto_extend_ttl'],
    max_hold_time_during_auto_extend: config['default_max_hold_time_during_auto_extend'],
    retry_count: config['retry_count'],
    retry_delay: config['retry_delay'],
    retry_jitter: config['retry_jitter'],
    raise_errors: false,
    fail_fast: false,
    conflict_strategy: config['default_conflict_strategy'],
    rw_mode: :write,
    access_strategy: config['default_access_strategy'],
    priority: config['default_lock_priority'],
    identity: uniq_identity,
    meta: nil,
    detailed_acq_timeout_error: config['detailed_acq_timeout_error'],
    logger: config['logger'],
    log_lock_try: config['log_lock_try'],
    instrumenter: config['instrumenter'],
    instrument: nil,
    log_sampling_enabled: config['log_sampling_enabled'],
    log_sampling_percent: config['log_sampling_percent'],
    log_sampler: config['log_sampler'],
    log_sample_this: false,
    instr_sampling_enabled: config['instr_sampling_enabled'],
    instr_sampling_percent: config['instr_sampling_percent'],
    instr_sampler: config['instr_sampler'],
    instr_sample_this: false,
    tracer: config['tracer'],
    trace_lock_try: config['trace_lock_try'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_lock_names: config['trace_lock_names'],
    trace_attributes: nil,
    &block
  )
    RedisQueuedLocks::Acquirer::AcquireLock.acquire_lock(
      redis_client,
      lock_name,
      process_id: RedisQueuedLocks::Resource.get_process_id,
      thread_id: RedisQueuedLocks::Resource.get_thread_id,
      fiber_id: RedisQueuedLocks::Resource.get_fiber_id,
      ractor_id: RedisQueuedLocks::Resource.get_ractor_id,
      ttl:,
      queue_ttl:,
      lock_index_enabled: config['lock_index_enabled'],
      lock_index_grace_period:,
      timeout:,
      timed:,
      auto_extend:,
      auto_extend_ttl:,
      max_hold_time_during_auto_extend:,
      lock_keeper:,
      retry_count:,
      retry_delay:,
      retry_jitter:,
      raise_errors:,
      instrumenter:,
      identity:,
      fail_fast:,
      conflict_strategy:,
      rw_mode:,
      access_strategy:,
      priority:,
      lock_priorities: config['lock_priorities'],
      meta:,
      detailed_acq_timeout_error:,
      logger:,
      log_lock_try:,
      instrument:,
      log_sampling_enabled:,
      log_sampling_percent:,
      log_sampler:,
      log_sample_this:,
      instr_sampling_enabled:,
      instr_sampling_percent:,
      instr_sampler:,
      instr_sample_this:,
      tracer:,
      trace_lock_try:,
      trace_sampling_enabled:,
      trace_sampling_percent:,
      trace_sampler:,
      trace_sample_this:,
      trace_lock_names:,
      trace_lock_key_digest_length: config['trace_lock_key_digest_length'],
      trace_attributes:,
      &block
    )
  end
  # rubocop:enable Metrics/MethodLength

  # Obtains a series of locks atomically: all locks of the series are obtained at the same moment
  # with the same ttl or none of them (nothing is held while the series waits for its locks).
  # Lock series are deadlock-free for any order of the lock names.
  #
  # @param lock_names [Array<String>]
  #   Lock names to be obtained (at least one; a duplicated name is the same lock).
  # @option detailed_result [Boolean]
  #   Return the detailed result of the series (the block result, times, lock keys).
  # @option ttl [Integer]
  #   The time to live of each lock of the series (in milliseconds). See `#lock`.
  # @option timeout [Integer,NilClass]
  #   Time period whe should try to acquire the whole series (in seconds). See `#lock`.
  # @option retry_count [Integer,NilClass]
  #   How many times we should try to acquire the whole series. See `#lock`.
  # @option rw_mode [Symbol]
  #   The mode of all locks of the series. See `#lock`.
  # @option priority [Integer,Symbol]
  #   The lock request priority of the series. See `#lock`.
  # @yield A block of code that should be executed under all obtained locks.
  # @yieldparam lease [RedisQueuedLocks::LockKeeper::LockLease]
  #   The lease of an auto extended series (`auto_extend: true`, a block with arguments): one
  #   lease for all locks of the series.
  # @yieldreturn [Any]
  # @return [Hash<Symbol,Any>,yield]
  #   - the result of the block when the series is obtained with a block;
  #   - `{ ok: true, result: { lock_series:, rql_lock_series:, acq_id:, hst_id:, ts:, ttl: } }`
  #     when the series is obtained without a block (the locks live till their ttl);
  #   - the detailed result of the series with `detailed_result: true`;
  #   - `{ ok: false, result: { error:, detailed_errors:, lock_series:, acquired_locks:,
  #     missing_locks:, failed_on_lock: } }` when the series is not obtained;
  #
  # @note See #lock method signature for all other options.
  #
  # @api public
  # @since 1.16.0
  # @version 2.2.0
  # rubocop:disable Metrics/MethodLength
  def lock_series(
    *lock_names,
    detailed_result: false,
    ttl: config['default_lock_ttl'],
    queue_ttl: config['default_queue_ttl'],
    lock_index_grace_period: config['lock_index_grace_period'],
    timeout: config['try_to_lock_timeout'],
    timed: config['is_timed_by_default'],
    auto_extend: config['is_auto_extended_by_default'],
    auto_extend_ttl: config['default_auto_extend_ttl'],
    max_hold_time_during_auto_extend: config['default_max_hold_time_during_auto_extend'],
    retry_count: config['retry_count'],
    retry_delay: config['retry_delay'],
    retry_jitter: config['retry_jitter'],
    raise_errors: false,
    fail_fast: false,
    conflict_strategy: config['default_conflict_strategy'],
    rw_mode: :write,
    access_strategy: config['default_access_strategy'],
    priority: config['default_lock_priority'],
    identity: uniq_identity,
    meta: nil,
    detailed_acq_timeout_error: config['detailed_acq_timeout_error'],
    logger: config['logger'],
    log_lock_try: config['log_lock_try'],
    instrumenter: config['instrumenter'],
    instrument: nil,
    log_sampling_enabled: config['log_sampling_enabled'],
    log_sampling_percent: config['log_sampling_percent'],
    log_sampler: config['log_sampler'],
    log_sample_this: false,
    instr_sampling_enabled: config['instr_sampling_enabled'],
    instr_sampling_percent: config['instr_sampling_percent'],
    instr_sampler: config['instr_sampler'],
    instr_sample_this: false,
    tracer: config['tracer'],
    trace_lock_try: config['trace_lock_try'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_lock_names: config['trace_lock_names'],
    trace_attributes: nil,
    &block
  )
    RedisQueuedLocks::Acquirer::LockSeries.lock_series(
      redis_client,
      lock_names,
      detailed_result:,
      process_id: RedisQueuedLocks::Resource.get_process_id,
      thread_id: RedisQueuedLocks::Resource.get_thread_id,
      fiber_id: RedisQueuedLocks::Resource.get_fiber_id,
      ractor_id: RedisQueuedLocks::Resource.get_ractor_id,
      ttl:,
      queue_ttl:,
      lock_index_enabled: config['lock_index_enabled'],
      lock_index_grace_period:,
      timeout:,
      timed:,
      auto_extend:,
      auto_extend_ttl:,
      max_hold_time_during_auto_extend:,
      lock_keeper:,
      retry_count:,
      retry_delay:,
      retry_jitter:,
      raise_errors:,
      instrumenter:,
      identity:,
      fail_fast:,
      conflict_strategy:,
      rw_mode:,
      access_strategy:,
      priority:,
      lock_priorities: config['lock_priorities'],
      meta:,
      detailed_acq_timeout_error:,
      logger:,
      log_lock_try:,
      instrument:,
      log_sampling_enabled:,
      log_sampling_percent:,
      log_sampler:,
      log_sample_this:,
      instr_sampling_enabled:,
      instr_sampling_percent:,
      instr_sampler:,
      instr_sample_this:,
      tracer:,
      trace_lock_try:,
      trace_sampling_enabled:,
      trace_sampling_percent:,
      trace_sampler:,
      trace_sample_this:,
      trace_lock_names:,
      trace_lock_key_digest_length: config['trace_lock_key_digest_length'],
      trace_attributes:,
      &block
    )
  end
  # rubocop:enable Metrics/MethodLength

  # @note See #lock_series method signature.
  #
  # @api public
  # @since 1.16.0
  # @version 2.2.0
  # rubocop:disable Metrics/MethodLength
  def lock_series!(
    *lock_names,
    detailed_result: false,
    ttl: config['default_lock_ttl'],
    queue_ttl: config['default_queue_ttl'],
    lock_index_grace_period: config['lock_index_grace_period'],
    timeout: config['try_to_lock_timeout'],
    timed: config['is_timed_by_default'],
    auto_extend: config['is_auto_extended_by_default'],
    auto_extend_ttl: config['default_auto_extend_ttl'],
    max_hold_time_during_auto_extend: config['default_max_hold_time_during_auto_extend'],
    retry_count: config['retry_count'],
    retry_delay: config['retry_delay'],
    retry_jitter: config['retry_jitter'],
    fail_fast: false,
    conflict_strategy: config['default_conflict_strategy'],
    rw_mode: :write,
    access_strategy: config['default_access_strategy'],
    priority: config['default_lock_priority'],
    identity: uniq_identity,
    meta: nil,
    detailed_acq_timeout_error: config['detailed_acq_timeout_error'],
    logger: config['logger'],
    log_lock_try: config['log_lock_try'],
    instrumenter: config['instrumenter'],
    instrument: nil,
    log_sampling_enabled: config['log_sampling_enabled'],
    log_sampling_percent: config['log_sampling_percent'],
    log_sampler: config['log_sampler'],
    log_sample_this: false,
    instr_sampling_enabled: config['instr_sampling_enabled'],
    instr_sampling_percent: config['instr_sampling_percent'],
    instr_sampler: config['instr_sampler'],
    instr_sample_this: false,
    tracer: config['tracer'],
    trace_lock_try: config['trace_lock_try'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_lock_names: config['trace_lock_names'],
    trace_attributes: nil,
    &block
  )
    lock_series(
      *lock_names,
      detailed_result:,
      ttl:,
      queue_ttl:,
      lock_index_grace_period:,
      timeout:,
      timed:,
      auto_extend:,
      auto_extend_ttl:,
      max_hold_time_during_auto_extend:,
      retry_count:,
      retry_delay:,
      retry_jitter:,
      raise_errors: true,
      fail_fast:,
      conflict_strategy:,
      rw_mode:,
      access_strategy:,
      priority:,
      identity:,
      meta:,
      detailed_acq_timeout_error:,
      logger:,
      log_lock_try:,
      instrumenter:,
      instrument:,
      log_sampling_enabled:,
      log_sampling_percent:,
      log_sampler:,
      log_sample_this:,
      instr_sampling_enabled:,
      instr_sampling_percent:,
      instr_sampler:,
      instr_sample_this:,
      tracer:,
      trace_lock_try:,
      trace_sampling_enabled:,
      trace_sampling_percent:,
      trace_sampler:,
      trace_sample_this:,
      trace_lock_names:,
      trace_attributes:,
      &block
    )
  end
  # rubocop:enable Metrics/MethodLength

  # @note See #lock method signature.
  #
  # @api public
  # @since 1.0.0
  # @version 2.2.0
  # rubocop:disable Metrics/MethodLength
  def lock!(
    lock_name,
    ttl: config['default_lock_ttl'],
    queue_ttl: config['default_queue_ttl'],
    lock_index_grace_period: config['lock_index_grace_period'],
    timeout: config['try_to_lock_timeout'],
    timed: config['is_timed_by_default'],
    auto_extend: config['is_auto_extended_by_default'],
    auto_extend_ttl: config['default_auto_extend_ttl'],
    max_hold_time_during_auto_extend: config['default_max_hold_time_during_auto_extend'],
    retry_count: config['retry_count'],
    retry_delay: config['retry_delay'],
    retry_jitter: config['retry_jitter'],
    fail_fast: false,
    conflict_strategy: config['default_conflict_strategy'],
    rw_mode: :write,
    access_strategy: config['default_access_strategy'],
    priority: config['default_lock_priority'],
    identity: uniq_identity,
    instrumenter: config['instrumenter'],
    meta: nil,
    detailed_acq_timeout_error: config['detailed_acq_timeout_error'],
    logger: config['logger'],
    log_lock_try: config['log_lock_try'],
    instrument: nil,
    log_sampling_enabled: config['log_sampling_enabled'],
    log_sampling_percent: config['log_sampling_percent'],
    log_sampler: config['log_sampler'],
    log_sample_this: false,
    instr_sampling_enabled: config['instr_sampling_enabled'],
    instr_sampling_percent: config['instr_sampling_percent'],
    instr_sampler: config['instr_sampler'],
    instr_sample_this: false,
    tracer: config['tracer'],
    trace_lock_try: config['trace_lock_try'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_lock_names: config['trace_lock_names'],
    trace_attributes: nil,
    &block
  )
    lock(
      lock_name,
      ttl:,
      queue_ttl:,
      lock_index_grace_period:,
      timeout:,
      timed:,
      auto_extend:,
      auto_extend_ttl:,
      max_hold_time_during_auto_extend:,
      retry_count:,
      retry_delay:,
      retry_jitter:,
      raise_errors: true,
      identity:,
      fail_fast:,
      logger:,
      log_lock_try:,
      meta:,
      detailed_acq_timeout_error:,
      instrument:,
      instrumenter:,
      conflict_strategy:,
      rw_mode:,
      access_strategy:,
      priority:,
      log_sampling_enabled:,
      log_sampling_percent:,
      log_sampler:,
      log_sample_this:,
      instr_sampling_enabled:,
      instr_sampling_percent:,
      instr_sampler:,
      instr_sample_this:,
      tracer:,
      trace_lock_try:,
      trace_sampling_enabled:,
      trace_sampling_percent:,
      trace_sampler:,
      trace_sample_this:,
      trace_lock_names:,
      trace_attributes:,
      &block
    )
  end
  # rubocop:enable Metrics/MethodLength

  # Releases the lock: the write lock, all read locks and all lock requests (write and read).
  #
  # @param lock_name [String] The lock name that should be released.
  # @option logger [::Logger,#debug]
  # @option instrumenter [#notify]
  # @option instrument [NilClass,Any]
  # @option log_sampling_enabled [Boolean]
  # @option log_sampling_percent [Integer]
  # @option log_sampler [#sampling_happened?,Module<RedisQueuedLocks::Logging::Sampler>]
  # @option log_sample_this [Boolean]
  # @option instr_sampling_enabled [Boolean]
  # @option instr_sampling_percent [Integer]
  # @option instr_sampler [#sampling_happened?,Module<RedisQueuedLocks::Instrument::Sampler>]
  # @option instr_sample_this [Boolean]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  # @option trace_lock_names [Symbol]
  # @option trace_attributes [Hash<String,Any>,NilClass]
  # @return [Hash<Symbol,Any>]
  #   Format: {
  #     ok: true/false,
  #     result: {
  #       rel_time: Integer, # <millisecnds>
  #       rel_key: String, # lock key
  #       rel_queue: String, # lock queue
  #       queue_res: Symbol, # :released or :nothing_to_release (write or read lock requests)
  #       lock_res: Symbol # :released or :nothing_to_release (write lock or read locks)
  #     }
  #   }
  #
  # @api public
  # @since 1.0.0
  # @version 2.2.0
  def unlock(
    lock_name,
    logger: config['logger'],
    instrumenter: config['instrumenter'],
    instrument: nil,
    log_sampling_enabled: config['log_sampling_enabled'],
    log_sampling_percent: config['log_sampling_percent'],
    log_sampler: config['log_sampler'],
    log_sample_this: false,
    instr_sampling_enabled: config['instr_sampling_enabled'],
    instr_sampling_percent: config['instr_sampling_percent'],
    instr_sampler: config['instr_sampler'],
    instr_sample_this: false,
    tracer: config['tracer'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_lock_names: config['trace_lock_names'],
    trace_attributes: nil
  )
    RedisQueuedLocks::Acquirer::ReleaseLock.release_lock(
      redis_client,
      lock_name,
      config['lock_index_enabled'],
      logger,
      instrumenter,
      instrument,
      log_sampling_enabled,
      log_sampling_percent,
      log_sampler,
      log_sample_this,
      instr_sampling_enabled,
      instr_sampling_percent,
      instr_sampler,
      instr_sample_this,
      tracer,
      trace_sampling_enabled,
      trace_sampling_percent,
      trace_sampler,
      trace_sample_this,
      trace_lock_names,
      config['trace_lock_key_digest_length'],
      trace_attributes
    )
  end
  alias_method :release_lock, :unlock

  # Releases the read lock of the current acquirer (or of the custom acquirer passed via
  # `acquirer_id:`) only: other read locks, the write lock and lock requests are not affected
  # (`#unlock` releases the lock entirely). It is suitable for read locks obtained without
  # a block of code.
  #
  # @param lock_name [String] The lock name whose read lock should be released.
  # @option acquirer_id [String,NilClass]
  #   - the acquirer whose read lock should be released (`nil` by default);
  #   - `nil` => the current acquirer is used (calculated from `identity:`,
  #     see `#current_acquirer_id`);
  #   - can be extracted from the lock data (`#lock_info`, `#locks_info`, `#queue_info`,
  #     `#queues_info`);
  # @option identity [String]
  #   Unique acquirer identity (the same as for `#lock`) that is used to calculate the current
  #   acquirer id (see `#current_acquirer_id`). Ignored when `acquirer_id:` is passed: the
  #   acquirer id already contains its own identity.
  # @option logger [::Logger,#debug]
  # @option instrumenter [#notify]
  # @option instrument [NilClass,Any]
  # @option log_sampling_enabled [Boolean]
  # @option log_sampling_percent [Integer]
  # @option log_sampler [#sampling_happened?,Module<RedisQueuedLocks::Logging::Sampler>]
  # @option log_sample_this [Boolean]
  # @option instr_sampling_enabled [Boolean]
  # @option instr_sampling_percent [Integer]
  # @option instr_sampler [#sampling_happened?,Module<RedisQueuedLocks::Instrument::Sampler>]
  # @option instr_sample_this [Boolean]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  # @option trace_lock_names [Symbol]
  # @option trace_attributes [Hash<String,Any>,NilClass]
  # @return [Hash<Symbol,Any>]
  #   Format: {
  #     ok: true,
  #     result: {
  #       rel_time: Numeric, # <milliseconds>
  #       rel_key: String, # lock key
  #       rel_acq_id: String, # read lock acquirer
  #       lock_res: Symbol # :released or :nothing_to_release
  #     }
  #   }
  #
  # @example Release the read lock of the current acquirer:
  #   client.unlock_read('report')
  #
  # @example Release the read lock of a different acquirer:
  #   client.unlock_read('report', acquirer_id: "rql:acq:62681/2016/2024/2032/b30ec5e4bea10512")
  #
  # @api public
  # @since 1.18.0
  # @version 2.2.0
  def unlock_read(
    lock_name,
    acquirer_id: nil,
    identity: uniq_identity,
    logger: config['logger'],
    instrumenter: config['instrumenter'],
    instrument: nil,
    log_sampling_enabled: config['log_sampling_enabled'],
    log_sampling_percent: config['log_sampling_percent'],
    log_sampler: config['log_sampler'],
    log_sample_this: false,
    instr_sampling_enabled: config['instr_sampling_enabled'],
    instr_sampling_percent: config['instr_sampling_percent'],
    instr_sampler: config['instr_sampler'],
    instr_sample_this: false,
    tracer: config['tracer'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_lock_names: config['trace_lock_names'],
    trace_attributes: nil
  )
    RedisQueuedLocks::Acquirer::ReleaseReadLock.release_read_lock(
      redis_client,
      lock_name,
      acquirer_id || current_acquirer_id(identity:),
      logger,
      instrumenter,
      instrument,
      log_sampling_enabled,
      log_sampling_percent,
      log_sampler,
      log_sample_this,
      instr_sampling_enabled,
      instr_sampling_percent,
      instr_sampler,
      instr_sample_this,
      tracer,
      trace_sampling_enabled,
      trace_sampling_percent,
      trace_sampler,
      trace_sample_this,
      trace_lock_names,
      config['trace_lock_key_digest_length'],
      trace_attributes
    )
  end
  alias_method :release_read_lock, :unlock_read

  # @param lock_name [String]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  #   See `config['tracer']` docs for details.
  # @option trace_info_queries [Boolean]
  #   Trace the query (`config['trace_info_queries']`, `false` by default: info queries are not
  #   traced).
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  #   Trace the query despite the enabled trace sampling (works with `trace_info_queries`).
  # @option trace_lock_names [Symbol] `:plain`, `:digest` or `:hidden` (see `#lock`).
  # @option trace_attributes [Hash<String,Any>,NilClass] Custom attributes of the span.
  # @return [Boolean] Is the lock obtained by a writer or by any reader.
  #
  # @api public
  # @since 1.0.0
  # @version 2.2.0
  def locked?(
    lock_name,
    tracer: config['tracer'],
    trace_info_queries: config['trace_info_queries'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_lock_names: config['trace_lock_names'],
    trace_attributes: nil
  )
    RedisQueuedLocks::Acquirer::IsLocked.locked?(
      redis_client,
      lock_name,
      tracer,
      trace_info_queries,
      trace_sampling_enabled,
      trace_sampling_percent,
      trace_sampler,
      trace_sample_this,
      trace_lock_names,
      config['trace_lock_key_digest_length'],
      trace_attributes
    )
  end

  # @param lock_name [String]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  #   See `config['tracer']` docs for details.
  # @option trace_info_queries [Boolean]
  #   Trace the query (`config['trace_info_queries']`, `false` by default: info queries are not
  #   traced).
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  #   Trace the query despite the enabled trace sampling (works with `trace_info_queries`).
  # @option trace_lock_names [Symbol] `:plain`, `:digest` or `:hidden` (see `#lock`).
  # @option trace_attributes [Hash<String,Any>,NilClass] Custom attributes of the span.
  # @return [Boolean] Are there any write or read lock requests.
  #
  # @api public
  # @since 1.0.0
  # @version 2.2.0
  def queued?(
    lock_name,
    tracer: config['tracer'],
    trace_info_queries: config['trace_info_queries'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_lock_names: config['trace_lock_names'],
    trace_attributes: nil
  )
    RedisQueuedLocks::Acquirer::IsQueued.queued?(
      redis_client,
      lock_name,
      tracer,
      trace_info_queries,
      trace_sampling_enabled,
      trace_sampling_percent,
      trace_sampler,
      trace_sample_this,
      trace_lock_names,
      config['trace_lock_key_digest_length'],
      trace_attributes
    )
  end

  # @param lock_name [String]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  #   See `config['tracer']` docs for details.
  # @option trace_info_queries [Boolean]
  #   Trace the query (`config['trace_info_queries']`, `false` by default: info queries are not
  #   traced).
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  #   Trace the query despite the enabled trace sampling (works with `trace_info_queries`).
  # @option trace_lock_names [Symbol] `:plain`, `:digest` or `:hidden` (see `#lock`).
  # @option trace_attributes [Hash<String,Any>,NilClass] Custom attributes of the span.
  # @return [Hash<String,String|Numeric|Array<Hash<String,String|Numeric>>>,NilClass]
  #   - write lock info or read locks info (when there is no write lock);
  #   - see `RedisQueuedLocks::Acquirer::LockInfo.lock_info` for details;
  #
  # @api public
  # @since 1.0.0
  # @version 2.2.0
  def lock_info(
    lock_name,
    tracer: config['tracer'],
    trace_info_queries: config['trace_info_queries'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_lock_names: config['trace_lock_names'],
    trace_attributes: nil
  )
    RedisQueuedLocks::Acquirer::LockInfo.lock_info(
      redis_client,
      lock_name,
      tracer,
      trace_info_queries,
      trace_sampling_enabled,
      trace_sampling_percent,
      trace_sampler,
      trace_sample_this,
      trace_lock_names,
      config['trace_lock_key_digest_length'],
      trace_attributes
    )
  end

  # @param lock_name [String]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  #   See `config['tracer']` docs for details.
  # @option trace_info_queries [Boolean]
  #   Trace the query (`config['trace_info_queries']`, `false` by default: info queries are not
  #   traced).
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  #   Trace the query despite the enabled trace sampling (works with `trace_info_queries`).
  # @option trace_lock_names [Symbol] `:plain`, `:digest` or `:hidden` (see `#lock`).
  # @option trace_attributes [Hash<String,Any>,NilClass] Custom attributes of the span.
  # @return [Hash<String,String|Array<Hash<String,String|Numeric|NilClass>>,NilClass]
  #   - write lock requests and read lock requests (when they exist);
  #   - see `RedisQueuedLocks::Acquirer::QueueInfo.queue_info` for details;
  #
  # @api public
  # @since 1.0.0
  # @version 2.2.0
  def queue_info(
    lock_name,
    tracer: config['tracer'],
    trace_info_queries: config['trace_info_queries'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_lock_names: config['trace_lock_names'],
    trace_attributes: nil
  )
    RedisQueuedLocks::Acquirer::QueueInfo.queue_info(
      redis_client,
      lock_name,
      tracer,
      trace_info_queries,
      trace_sampling_enabled,
      trace_sampling_percent,
      trace_sampler,
      trace_sample_this,
      trace_lock_names,
      config['trace_lock_key_digest_length'],
      trace_attributes
    )
  end

  # Retrun the current acquirer identifier.
  #
  # @option process_id [Integer,Any] Process identifier.
  # @option thread_id [Integer,Any] Thread identifier.
  # @option fiber_id [Integer,Any] Fiber identifier.
  # @option ractor_id [Integer,Any] Ractor identifier.
  # @option identity [String] Unique per-process string. See `config['uniq_identifier']`.
  # @return [String]
  #
  # @see RedisQueuedLocks::Resource.acquirer_identifier
  # @see RedisQueuedLocks::Resource.get_process_id
  # @see RedisQueuedLocks::Resource.get_thread_id
  # @see RedisQueuedLocks::Resource.get_fiber_id
  # @see RedisQueuedLocks::Resource.get_ractor_id
  # @see RedisQueuedLocks::Client#uniq_identity
  #
  # @api public
  # @since 1.8.0
  def current_acquirer_id(
    process_id: RedisQueuedLocks::Resource.get_process_id,
    thread_id: RedisQueuedLocks::Resource.get_thread_id,
    fiber_id: RedisQueuedLocks::Resource.get_fiber_id,
    ractor_id: RedisQueuedLocks::Resource.get_ractor_id,
    identity: uniq_identity
  )
    RedisQueuedLocks::Resource.acquirer_identifier(
      process_id,
      thread_id,
      fiber_id,
      ractor_id,
      identity
    )
  end
  alias_method :current_acq_id, :current_acquirer_id
  alias_method :acq_id, :current_acquirer_id

  # Retrun the current host identifier.
  #
  # @option process_id [Integer,Any] Process identifier.
  # @option thread_id [Integer,Any] Thread identifier.
  # @option fiber_id [Integer,Any] Fiber identifier.
  # @option ractor_id [Integer,Any] Ractor identifier.
  # @option identity [String] Unique per-process string. See `config['uniq_identifier']`.
  # @return [String]
  #
  # @see RedisQueuedLocks::Resource.host_identifier
  # @see RedisQueuedLocks::Resource.get_process_id
  # @see RedisQueuedLocks::Resource.get_thread_id
  # @see RedisQueuedLocks::Resource.get_ractor_id
  # @see RedisQueuedLocks::Client#uniq_identity
  #
  # @api public
  # @since 1.9.0
  def current_host_id(
    process_id: RedisQueuedLocks::Resource.get_process_id,
    thread_id: RedisQueuedLocks::Resource.get_thread_id,
    ractor_id: RedisQueuedLocks::Resource.get_ractor_id,
    identity: uniq_identity
  )
    RedisQueuedLocks::Resource.host_identifier(
      process_id,
      thread_id,
      ractor_id,
      identity
    )
  end
  alias_method :current_hst_id, :current_host_id
  alias_method :hst_id, :current_host_id

  # Return the list of possible host identifiers that can be reached from the current ractor.
  #
  # @param identity [String] Unique identity (RedisQueuedLocks::Client#uniq_identity by default)
  # @return [Array<String>]
  #
  # @api public
  # @since 1.9.0
  def possible_host_ids(identity = uniq_identity)
    RedisQueuedLocks::Resource.possible_host_identifiers(identity)
  end

  # The write lock TTL is extended atomically by one Lua script (`PTTL` + `PEXPIRE` with
  # "current pttl + additional milliseconds") without the lock owner check: when your lock is
  # expired and newly obtained by another acquirer, the lock of that acquirer is extended.
  # Use it at your own risk and consider async nature when calling this method.
  #
  # @param lock_name [String]
  # @param milliseconds [Integer]
  #   How many milliseconds should be added: a positive Integer.
  # @option rw_mode [Symbol]
  #   - `:write` (default) - extends the write lock (the method description above);
  #   - `:read` - extends the read lock of the current acquirer only (an expired read lock or
  #     a read lock replaced by a writer is not extended);
  # @option all_read_locks [Boolean]
  #   `:read` mode only (ignored for `:write` mode): extends all live read locks of the lock
  #   instead of the read lock of the current acquirer (`false` by default).
  # @option identity [String]
  #   Unique acquirer identity (the same as for `#lock`) that is used to calculate the current
  #   acquirer id for `:read` mode (see `#current_acquirer_id`).
  # @option logger [::Logger,#debug]
  # @option instrumenter [#notify] See `config['instrumenter']` docs for details.
  # @option instrument [NilClass,Any]
  # @option log_sampling_enabled [Boolean]
  # @option log_sampling_percent [Integer]
  # @option log_sampler [#sampling_happened?,Module<RedisQueuedLocks::Logging::Sampler>]
  # @option log_sample_this [Boolean]
  # @option instr_sampling_enabled [Boolean]
  # @option instr_sampling_percent [Integer]
  # @option instr_sampler [#sampling_happened?,Module<RedisQueuedLocks::Instrument::Sampler>]
  # @option instr_sample_this [Boolean]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  # @option trace_lock_names [Symbol]
  # @option trace_attributes [Hash<String,Any>,NilClass]
  # @return [Hash<Symbol,Boolean|Symbol|Hash<Symbol,Integer>>]
  #   - { ok: true, result: { extended_locks_count: Integer } } - the number of extended locks:
  #     `1` for the write lock and for the read lock of the current acquirer,
  #     the number of extended read locks for `all_read_locks: true`;
  #   - { ok: false, result: :async_expire_or_no_lock }
  #
  # @api public
  # @since 1.0.0
  # @version 2.2.0
  # rubocop:disable Metrics/MethodLength
  def extend_lock_ttl(
    lock_name,
    milliseconds,
    rw_mode: :write,
    all_read_locks: false,
    identity: uniq_identity,
    logger: config['logger'],
    instrumenter: config['instrumenter'],
    instrument: nil,
    log_sampling_enabled: config['log_sampling_enabled'],
    log_sampling_percent: config['log_sampling_percent'],
    log_sampler: config['log_sampler'],
    log_sample_this: false,
    instr_sampling_enabled: config['instr_sampling_enabled'],
    instr_sampling_percent: config['instr_sampling_percent'],
    instr_sampler: config['instr_sampler'],
    instr_sample_this: false,
    tracer: config['tracer'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_lock_names: config['trace_lock_names'],
    trace_attributes: nil
  )
    RedisQueuedLocks::Acquirer::ExtendLockTTL.extend_lock_ttl(
      redis_client,
      lock_name,
      milliseconds,
      rw_mode,
      all_read_locks,
      current_acquirer_id(identity:),
      config['lock_index_enabled'],
      logger,
      instrumenter,
      instrument,
      log_sampling_enabled,
      log_sampling_percent,
      log_sampler,
      log_sample_this,
      instr_sampling_enabled,
      instr_sampling_percent,
      instr_sampler,
      instr_sample_this,
      tracer,
      trace_sampling_enabled,
      trace_sampling_percent,
      trace_sampler,
      trace_sample_this,
      trace_lock_names,
      config['trace_lock_key_digest_length'],
      trace_attributes
    )
  end
  # rubocop:enable Metrics/MethodLength

  # Releases all queues and locks.
  # Returns:
  #   - :rel_time - (milliseconds) - time spent to release all locks and queues;
  #   - :rel_key_cnt - (integer) - the number of released redis keys (queus+locks);
  # Locks are found via the keyspace SCAN or via the lock index (`config['lock_index_enabled']`).
  #
  # @option batch_size [Integer]
  # @option logger [::Logger,#debug]
  # @option instrumenter [#notify] See `config['instrumenter']` docs for details.
  # @option instrument [NilClass,Any]
  # @option log_sampling_enabled [Boolean]
  # @option log_sampling_percent [Integer]
  # @option log_sampler [#sampling_happened?,Module<RedisQueuedLocks::Logging::Sampler>]
  # @option log_sample_this [Boolean]
  # @option instr_sampling_enabled [Boolean]
  # @option instr_sampling_percent [Integer]
  # @option instr_sampler [#sampling_happened?,Module<RedisQueuedLocks::Instrument::Sampler>]
  # @option instr_sample_this [Boolean]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  # @option trace_attributes [Hash<String,Any>,NilClass]
  # @return [Hash<Symbol,Boolean|Hash<Symbol,Numeric>>]
  #   Example: { ok: true, result { rel_key_cnt: 100, rel_time: 0.01 } }
  #
  # @api public
  # @since 1.0.0
  # @version 2.2.0
  def clear_locks(
    batch_size: config['lock_release_batch_size'],
    logger: config['logger'],
    instrumenter: config['instrumenter'],
    instrument: nil,
    log_sampling_enabled: config['log_sampling_enabled'],
    log_sampling_percent: config['log_sampling_percent'],
    log_sampler: config['log_sampler'],
    log_sample_this: false,
    instr_sampling_enabled: config['instr_sampling_enabled'],
    instr_sampling_percent: config['instr_sampling_percent'],
    instr_sampler: config['instr_sampler'],
    instr_sample_this: false,
    tracer: config['tracer'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_attributes: nil
  )
    RedisQueuedLocks::Acquirer::ReleaseAllLocks.release_all_locks(
      redis_client,
      batch_size,
      config['lock_index_enabled'],
      logger,
      instrumenter,
      instrument,
      log_sampling_enabled,
      log_sampling_percent,
      log_sampler,
      log_sample_this,
      instr_sampling_enabled,
      instr_sampling_percent,
      instr_sampler,
      instr_sample_this,
      tracer,
      trace_sampling_enabled,
      trace_sampling_percent,
      trace_sampler,
      trace_sample_this,
      trace_attributes
    )
  end
  alias_method :release_locks, :clear_locks

  # Release all locks of the passed acquirer/host and remove this acquirer/host from all queues;
  #
  # This is a cleanup helper intended for operational and debugging scenarios (for example: your
  # current puma request thread is killed by Rack::Timeout and you need to cleanup all zombie RQL
  # locks and lock reuqests obtained during the request processing).
  #
  # Locks are found via the keyspace SCAN or via the lock index (`config['lock_index_enabled']`).
  #
  # Identifiers can be extracted via:
  #   - `#current_host_id`
  #   - `#current_acquirer_id`
  #   - `#possible_host_ids`
  #   - lock data (extracted from Redis via #lock_info, #locks_info, #queue_info, #queues_info)
  #
  # @option host_id [String] Host identifier whose locks/queues should be released.
  # @option acquirer_id [String] Acquirer identifier, associated with the `host_id`.
  # @option lock_scan_size [Integer]
  # @option queue_scan_size [Integer]
  # @option logger [::Logger,#debug]
  # @option instrumenter [#notify] See `config['instrumenter']` docs for details.
  # @option instrument [NilClass,Any]
  # @option log_sampling_enabled [Boolean]
  # @option log_sampling_percent [Integer]
  # @option log_sampler [#sampling_happened?,Module<RedisQueuedLocks::Logging::Sampler>]
  # @option log_sample_this [Boolean]
  # @option instr_sampling_enabled [Boolean]
  # @option instr_sampling_percent [Integer]
  # @option instr_sampler [#sampling_happened?,Module<RedisQueuedLocks::Instrument::Sampler>]
  # @option instr_sample_this [Boolean]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  # @option trace_attributes [Hash<String,Any>,NilClass]
  # @return [Hash<Symbol,Boolean|Hash<Symbol,Numeric>>]
  #   Example: { ok: true, result: { rel_key_cnt: 100, tch_queue_cnt: 2, rel_time: 0.01 } }
  #
  # @example Release locks of the current process:
  #   client.clear_locks_of(
  #     host_id: client.current_host_id,
  #     acquirer_id: client.current_acquirer_id
  #   )
  #
  # @example Release locks of a different host/acquirer:
  #   client.clear_locks_of(
  #     host_id: "rql:hst:62681/2016/2032/b30ec5e4bea10512",
  #     acquirer_id: "rql:acq:62681/2016/2024/2032/b30ec5e4bea10512"
  #   )
  #
  # @see #clear_current_locks
  # @see #current_host_id
  # @see #current_acquirer_id
  # @see #possible_host_ids
  # @see #lock_info
  # @see #locks_info
  # @see #queue_info
  # @see #queues_info
  #
  # @api public
  # @since 1.14.0
  # @version 2.2.0
  def clear_locks_of(
    host_id:,
    acquirer_id:,
    lock_scan_size: config['clear_locks_of__lock_scan_size'],
    queue_scan_size: config['clear_locks_of__queue_scan_size'],
    logger: config['logger'],
    instrumenter: config['instrumenter'],
    instrument: nil,
    log_sampling_enabled: config['log_sampling_enabled'],
    log_sampling_percent: config['log_sampling_percent'],
    log_sampler: config['log_sampler'],
    log_sample_this: false,
    instr_sampling_enabled: config['instr_sampling_enabled'],
    instr_sampling_percent: config['instr_sampling_percent'],
    instr_sampler: config['instr_sampler'],
    instr_sample_this: false,
    tracer: config['tracer'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_attributes: nil
  )
    RedisQueuedLocks::Acquirer::ReleaseLocksOf.release_locks_of(
      host_id,
      acquirer_id,
      redis_client,
      lock_scan_size,
      queue_scan_size,
      config['lock_index_enabled'],
      logger,
      instrumenter,
      instrument,
      log_sampling_enabled,
      log_sampling_percent,
      log_sampler,
      log_sample_this,
      instr_sampling_enabled,
      instr_sampling_percent,
      instr_sampler,
      instr_sample_this,
      tracer,
      trace_sampling_enabled,
      trace_sampling_percent,
      trace_sampler,
      trace_sample_this,
      trace_attributes
    )
  end
  alias_method :release_locks_of, :clear_locks_of

  # Release all locks of the current acquirer/host and
  # remove the current acquirer/host from all queues;
  #
  # @option lock_scan_size [Integer]
  # @option queue_scan_size [Integer]
  # @option logger [::Logger,#debug]
  # @option instrumenter [#notify] See `config['instrumenter']` docs for details.
  # @option instrument [NilClass,Any]
  # @option log_sampling_enabled [Boolean]
  # @option log_sampling_percent [Integer]
  # @option log_sampler [#sampling_happened?,Module<RedisQueuedLocks::Logging::Sampler>]
  # @option log_sample_this [Boolean]
  # @option instr_sampling_enabled [Boolean]
  # @option instr_sampling_percent [Integer]
  # @option instr_sampler [#sampling_happened?,Module<RedisQueuedLocks::Instrument::Sampler>]
  # @option instr_sample_this [Boolean]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  # @option trace_attributes [Hash<String,Any>,NilClass]
  # @return [Hash<Symbol,Boolean|Hash<Symbol,Numeric>>]
  #   Example: { ok: true, result: { rel_key_cnt: 100, tch_queue_cnt: 2, rel_time: 0.01 } }
  #
  # @see #clear_locks_of
  #
  # @api public
  # @since 1.14.0
  # @version 2.2.0
  def clear_current_locks(
    lock_scan_size: config['clear_locks_of__lock_scan_size'],
    queue_scan_size: config['clear_locks_of__queue_scan_size'],
    logger: config['logger'],
    instrumenter: config['instrumenter'],
    instrument: nil,
    log_sampling_enabled: config['log_sampling_enabled'],
    log_sampling_percent: config['log_sampling_percent'],
    log_sampler: config['log_sampler'],
    log_sample_this: false,
    instr_sampling_enabled: config['instr_sampling_enabled'],
    instr_sampling_percent: config['instr_sampling_percent'],
    instr_sampler: config['instr_sampler'],
    instr_sample_this: false,
    tracer: config['tracer'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_attributes: nil
  )
    clear_locks_of(
      host_id: current_host_id,
      acquirer_id: current_acquirer_id,
      lock_scan_size:,
      queue_scan_size:,
      logger:,
      instrumenter:,
      instrument:,
      log_sampling_enabled:,
      log_sampling_percent:,
      log_sampler:,
      log_sample_this:,
      instr_sampling_enabled:,
      instr_sampling_percent:,
      instr_sampler:,
      instr_sample_this:,
      tracer:,
      trace_sampling_enabled:,
      trace_sampling_percent:,
      trace_sampler:,
      trace_sample_this:,
      trace_attributes:
    )
  end
  alias_method :release_current_locks, :clear_current_locks

  # Release all locks (write and read) of the passed acquirer and remove this acquirer from all
  # lock queues (write and read), whatever its host is;
  #
  # This is a cleanup helper intended for operational and debugging scenarios (for example: a
  # thread/fiber is killed and you need to cleanup all RQL locks and lock requests it left).
  #
  # Locks are found via the keyspace SCAN or via the lock index (`config['lock_index_enabled']`).
  # Known limitation (the same as `#clear_locks_of`): a write lock owner is checked and the lock
  # is deleted in two round trips without `WATCH`.
  #
  # Identifiers can be extracted via `#current_acquirer_id` or from the lock data
  # (`#lock_info`, `#locks_info`, `#queue_info`, `#queues_info`).
  #
  # @param acquirer_id [String] Acquirer identifier whose locks/requests should be released.
  # @option lock_scan_size [Integer]
  # @option queue_scan_size [Integer]
  # @option logger [::Logger,#debug]
  # @option instrumenter [#notify] See `config['instrumenter']` docs for details.
  # @option instrument [NilClass,Any]
  # @option log_sampling_enabled [Boolean]
  # @option log_sampling_percent [Integer]
  # @option log_sampler [#sampling_happened?,Module<RedisQueuedLocks::Logging::Sampler>]
  # @option log_sample_this [Boolean]
  # @option instr_sampling_enabled [Boolean]
  # @option instr_sampling_percent [Integer]
  # @option instr_sampler [#sampling_happened?,Module<RedisQueuedLocks::Instrument::Sampler>]
  # @option instr_sample_this [Boolean]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  # @option trace_attributes [Hash<String,Any>,NilClass]
  # @return [Hash<Symbol,Boolean|Hash<Symbol,Numeric>>]
  #   Example: { ok: true, result: { rel_key_cnt: 100, tch_queue_cnt: 2, rel_time: 0.01 } }
  #
  # @example Release locks of the current acquirer (any host):
  #   client.clear_locks_of_acquirer(client.current_acquirer_id)
  #
  # @see #clear_locks_of
  # @see #clear_locks_of_host
  # @see #current_acquirer_id
  #
  # @api public
  # @since 2.1.0
  # @version 2.2.0
  def clear_locks_of_acquirer(
    acquirer_id,
    lock_scan_size: config['clear_locks_of__lock_scan_size'],
    queue_scan_size: config['clear_locks_of__queue_scan_size'],
    logger: config['logger'],
    instrumenter: config['instrumenter'],
    instrument: nil,
    log_sampling_enabled: config['log_sampling_enabled'],
    log_sampling_percent: config['log_sampling_percent'],
    log_sampler: config['log_sampler'],
    log_sample_this: false,
    instr_sampling_enabled: config['instr_sampling_enabled'],
    instr_sampling_percent: config['instr_sampling_percent'],
    instr_sampler: config['instr_sampler'],
    instr_sample_this: false,
    tracer: config['tracer'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_attributes: nil
  )
    RedisQueuedLocks::Acquirer::ReleaseLocksOfAcquirer.release_locks_of_acquirer(
      acquirer_id,
      redis_client,
      lock_scan_size,
      queue_scan_size,
      config['lock_index_enabled'],
      logger,
      instrumenter,
      instrument,
      log_sampling_enabled,
      log_sampling_percent,
      log_sampler,
      log_sample_this,
      instr_sampling_enabled,
      instr_sampling_percent,
      instr_sampler,
      instr_sample_this,
      tracer,
      trace_sampling_enabled,
      trace_sampling_percent,
      trace_sampler,
      trace_sample_this,
      trace_attributes
    )
  end
  alias_method :release_locks_of_acquirer, :clear_locks_of_acquirer

  # Release all locks (write and read) of all acquirers of the passed host (a host is a thread of
  # a process/ractor, its acquirers are the fibers of this thread) and remove the requests of
  # these acquirers from all lock queues (write and read);
  #
  # This is a cleanup helper intended for operational and debugging scenarios (for example: a
  # thread is killed and you need to cleanup all RQL locks and lock requests of its fibers).
  # The host of a read lock and of a lock request is derived from its acquirer id.
  #
  # Locks are found via the keyspace SCAN or via the lock index (`config['lock_index_enabled']`).
  # Known limitation (the same as `#clear_locks_of`): a write lock owner is checked and the lock
  # is deleted in two round trips without `WATCH`.
  #
  # Identifiers can be extracted via `#current_host_id`, `#possible_host_ids` or from the lock data
  # (`#lock_info`, `#locks_info`, `#queue_info`, `#queues_info`).
  #
  # @param host_id [String] Host identifier whose locks/requests should be released.
  # @option lock_scan_size [Integer]
  # @option queue_scan_size [Integer]
  # @option logger [::Logger,#debug]
  # @option instrumenter [#notify] See `config['instrumenter']` docs for details.
  # @option instrument [NilClass,Any]
  # @option log_sampling_enabled [Boolean]
  # @option log_sampling_percent [Integer]
  # @option log_sampler [#sampling_happened?,Module<RedisQueuedLocks::Logging::Sampler>]
  # @option log_sample_this [Boolean]
  # @option instr_sampling_enabled [Boolean]
  # @option instr_sampling_percent [Integer]
  # @option instr_sampler [#sampling_happened?,Module<RedisQueuedLocks::Instrument::Sampler>]
  # @option instr_sample_this [Boolean]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  # @option trace_attributes [Hash<String,Any>,NilClass]
  # @return [Hash<Symbol,Boolean|Hash<Symbol,Numeric>>]
  #   Example: { ok: true, result: { rel_key_cnt: 100, tch_queue_cnt: 2, rel_time: 0.01 } }
  #
  # @example Release locks of the current host:
  #   client.clear_locks_of_host(client.current_host_id)
  #
  # @see #clear_locks_of
  # @see #clear_locks_of_acquirer
  # @see #current_host_id
  # @see #possible_host_ids
  #
  # @api public
  # @since 2.1.0
  # @version 2.2.0
  def clear_locks_of_host(
    host_id,
    lock_scan_size: config['clear_locks_of__lock_scan_size'],
    queue_scan_size: config['clear_locks_of__queue_scan_size'],
    logger: config['logger'],
    instrumenter: config['instrumenter'],
    instrument: nil,
    log_sampling_enabled: config['log_sampling_enabled'],
    log_sampling_percent: config['log_sampling_percent'],
    log_sampler: config['log_sampler'],
    log_sample_this: false,
    instr_sampling_enabled: config['instr_sampling_enabled'],
    instr_sampling_percent: config['instr_sampling_percent'],
    instr_sampler: config['instr_sampler'],
    instr_sample_this: false,
    tracer: config['tracer'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_attributes: nil
  )
    RedisQueuedLocks::Acquirer::ReleaseLocksOfHost.release_locks_of_host(
      host_id,
      redis_client,
      lock_scan_size,
      queue_scan_size,
      config['lock_index_enabled'],
      logger,
      instrumenter,
      instrument,
      log_sampling_enabled,
      log_sampling_percent,
      log_sampler,
      log_sample_this,
      instr_sampling_enabled,
      instr_sampling_percent,
      instr_sampler,
      instr_sample_this,
      tracer,
      trace_sampling_enabled,
      trace_sampling_percent,
      trace_sampler,
      trace_sample_this,
      trace_attributes
    )
  end
  alias_method :release_locks_of_host, :clear_locks_of_host

  # @option scan_size [Integer]
  #   The batch of scanned keys for Redis'es SCAN command.
  # @option with_info [Boolean]
  #   Extract lock info or not. If you want to extract a lock info too you have to consider
  #   that during info extration the lock key may expire. The keys extraction (SCAN) without
  #   any info extraction is doing first.
  #   Possible options:
  #   - `true` => returns a set of hashes that represents the lock state: <lock:, status:, info:>
  #     - :lock (String) - the lock key in Redis database;
  #     - :status (Symbol) - lock key state in redis. possible values:
  #       - :released - the lock is expired/released during the info extraction;
  #       - :alive - the lock still obtained;
  #     - :info (Hash) - see #lock_info method for detals;
  #   - `false` => returns a set of strings that represents an active locks
  #     at the moment of Redis'es SCAN;
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  #   See `config['tracer']` docs for details.
  # @option trace_info_queries [Boolean]
  #   Trace the query (`config['trace_info_queries']`, `false` by default: info queries are not
  #   traced).
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  #   Trace the query despite the enabled trace sampling (works with `trace_info_queries`).
  # @option trace_attributes [Hash<String,Any>,NilClass] Custom attributes of the span.
  # @return [Set<String>,Set<Hash<Symbol,Any>>]
  #
  # NOTE: locks are found via the keyspace SCAN or via the lock index (ZSCAN, the enabled
  #   `config['lock_index_enabled']`: `scan_size` is the number of locks in one batch);
  #
  # @api public
  # @since 1.0.0
  # @version 2.2.0
  def locks(
    scan_size: config['key_extraction_batch_size'],
    with_info: false,
    tracer: config['tracer'],
    trace_info_queries: config['trace_info_queries'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_attributes: nil
  )
    RedisQueuedLocks::Acquirer::Locks.locks(
      redis_client,
      scan_size:,
      with_info:,
      lock_index_enabled: config['lock_index_enabled'],
      tracer:,
      trace_info_queries:,
      trace_sampling_enabled:,
      trace_sampling_percent:,
      trace_sampler:,
      trace_sample_this:,
      trace_attributes:
    )
  end

  # Extracts lock keys with their info. See #locks(with_info: true) for details.
  #
  # @option scan_size [Integer]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  #   See `config['tracer']` docs for details.
  # @option trace_info_queries [Boolean]
  #   Trace the query (`config['trace_info_queries']`, `false` by default: info queries are not
  #   traced).
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  #   Trace the query despite the enabled trace sampling (works with `trace_info_queries`).
  # @option trace_attributes [Hash<String,Any>,NilClass] Custom attributes of the span.
  # @return [Set<Hash<Symbol,Any>>]
  #
  # @api public
  # @since 1.0.0
  # @version 2.2.0
  def locks_info(
    scan_size: config['key_extraction_batch_size'],
    tracer: config['tracer'],
    trace_info_queries: config['trace_info_queries'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_attributes: nil
  )
    locks(
      scan_size:,
      with_info: true,
      tracer:,
      trace_info_queries:,
      trace_sampling_enabled:,
      trace_sampling_percent:,
      trace_sampler:,
      trace_sample_this:,
      trace_attributes:
    ) #: RedisQueuedLocks::Acquirer::Locks::locksInfo
  end

  # @option scan_size [Integer]
  #   The batch of scanned keys for Redis'es SCAN command.
  # @option with_info [Boolean]
  #   Extract lock qeue info or not. If you want to extract a lock queue info too you have to
  #   consider that during info extration the lock queue may become empty. The queue key extraction
  #   (SCAN) without queue info extraction is doing first.
  #   Possible options:
  #   - `true` => returns a set of hashes that represents the queue state: <queue:, requests:>
  #     - :queue (String) - the lock queue key in Redis database;
  #     - :requests (Array<Hash<String,Any>>) - queue state in redis. see #queue_info for details;
  #   - `false` => returns a set of strings that represents an active queues
  #     at the moment of Redis'es SCAN;
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  #   See `config['tracer']` docs for details.
  # @option trace_info_queries [Boolean]
  #   Trace the query (`config['trace_info_queries']`, `false` by default: info queries are not
  #   traced).
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  #   Trace the query despite the enabled trace sampling (works with `trace_info_queries`).
  # @option trace_attributes [Hash<String,Any>,NilClass] Custom attributes of the span.
  # @return [Set<String>,Set<Hash<Symbol,Any>>]
  #
  # NOTE: lock queues are found via the keyspace SCAN or via the lock index (ZSCAN, the enabled
  #   `config['lock_index_enabled']`: `scan_size` is the number of locks in one batch);
  #
  # @api public
  # @since 1.0.0
  # @version 2.2.0
  def queues(
    scan_size: config['key_extraction_batch_size'],
    with_info: false,
    tracer: config['tracer'],
    trace_info_queries: config['trace_info_queries'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_attributes: nil
  )
    RedisQueuedLocks::Acquirer::Queues.queues(
      redis_client,
      scan_size:,
      with_info:,
      lock_index_enabled: config['lock_index_enabled'],
      tracer:,
      trace_info_queries:,
      trace_sampling_enabled:,
      trace_sampling_percent:,
      trace_sampler:,
      trace_sample_this:,
      trace_attributes:
    )
  end

  # Extracts lock queues with their info. See #queues(with_info: true) for details.
  #
  # @option scan_size [Integer]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  #   See `config['tracer']` docs for details.
  # @option trace_info_queries [Boolean]
  #   Trace the query (`config['trace_info_queries']`, `false` by default: info queries are not
  #   traced).
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  #   Trace the query despite the enabled trace sampling (works with `trace_info_queries`).
  # @option trace_attributes [Hash<String,Any>,NilClass] Custom attributes of the span.
  # @return [Set<Hash<Symbol,Any>>]
  #
  # @api public
  # @since 1.0.0
  # @version 2.2.0
  def queues_info(
    scan_size: config['key_extraction_batch_size'],
    tracer: config['tracer'],
    trace_info_queries: config['trace_info_queries'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_attributes: nil
  )
    queues(
      scan_size:,
      with_info: true,
      tracer:,
      trace_info_queries:,
      trace_sampling_enabled:,
      trace_sampling_percent:,
      trace_sampler:,
      trace_sample_this:,
      trace_attributes:
    ) #: RedisQueuedLocks::Acquirer::Queues::queuesInfo
  end

  # @option scan_size [Integer]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  #   See `config['tracer']` docs for details.
  # @option trace_info_queries [Boolean]
  #   Trace the query (`config['trace_info_queries']`, `false` by default: info queries are not
  #   traced).
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  #   Trace the query despite the enabled trace sampling (works with `trace_info_queries`).
  # @option trace_attributes [Hash<String,Any>,NilClass] Custom attributes of the span.
  # @return [Set<String>]
  #   - the disabled lock index: all the RQL keys (`rql:lock*`) found via the keyspace SCAN;
  #   - the enabled lock index (`config['lock_index_enabled']`): the existing keys of the locks of
  #     the lock index (ZSCAN, `scan_size` is the number of locks in one batch);
  #
  # @api public
  # @since 1.0.0
  # @version 2.2.0
  def keys(
    scan_size: config['key_extraction_batch_size'],
    tracer: config['tracer'],
    trace_info_queries: config['trace_info_queries'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_attributes: nil
  )
    RedisQueuedLocks::Acquirer::Keys.keys(
      redis_client,
      scan_size:,
      lock_index_enabled: config['lock_index_enabled'],
      tracer:,
      trace_info_queries:,
      trace_sampling_enabled:,
      trace_sampling_percent:,
      trace_sampler:,
      trace_sample_this:,
      trace_attributes:
    )
  end

  # @option dead_ttl [Integer]
  #   - the time period (in millsiecnds) after whcih the lock request is
  #     considered as dead;
  #   - `config['dead_request_ttl']` is used by default;
  # @option scan_size [Integer]
  #   - the batch of scanned keys for Redis'es SCAN command (or the number of locks in one batch of
  #     the lock index ZSCAN pass: the enabled `config['lock_index_enabled']`);
  #   - `config['lock_release_batch_size']` is used by default;
  # @option by_priority [Boolean]
  #   - read only the first lock request of each priority in the lock queues instead of all lock
  #     requests (the dead requests of a priority are found by its first lock request): the
  #     transfer does not depend on the length of the lock queues, a batch of lock queues takes
  #     one round trip per priority of its lock queue with the most priorities + 1 (instead of two
  #     round trips): for long lock queues with few priorities;
  #   - `false` by default (all lock requests are read);
  # @option logger [::Logger,#debug]
  # @option instrumenter [#notify]
  # @option instrument [NilClass,Any]
  # @option log_sampling_enabled [Boolean]
  # @option log_sampling_percent [Integer]
  # @option log_sampler [#sampling_happened?,Module<RedisQueuedLocks::Logging::Sampler>]
  # @option log_sample_this [Boolean]
  # @option instr_sampling_enabled [Boolean]
  # @option instr_sampling_percent [Integer]
  # @option instr_sampler [#sampling_happened?,Module<RedisQueuedLocks::Instrument::Sampler>]
  # @option instr_sample_this [Boolean]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  # @option trace_attributes [Hash<String,Any>,NilClass]
  # @return [Hash<Symbol,Boolean|Hash<Symbol,Set<String>>>]
  #   Format: { ok: true, result: { processed_queues: Set<String> } }
  #
  # @api public
  # @since 1.0.0
  # @version 2.2.0
  def clear_dead_requests(
    dead_ttl: config['dead_request_ttl'],
    scan_size: config['lock_release_batch_size'],
    by_priority: false,
    logger: config['logger'],
    instrumenter: config['instrumenter'],
    instrument: nil,
    log_sampling_enabled: config['log_sampling_enabled'],
    log_sampling_percent: config['log_sampling_percent'],
    log_sampler: config['log_sampler'],
    log_sample_this: false,
    instr_sampling_enabled: config['instr_sampling_enabled'],
    instr_sampling_percent: config['instr_sampling_percent'],
    instr_sampler: config['instr_sampler'],
    instr_sample_this: false,
    tracer: config['tracer'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_attributes: nil
  )
    RedisQueuedLocks::Acquirer::ClearDeadRequests.clear_dead_requests(
      redis_client,
      scan_size,
      dead_ttl,
      by_priority,
      config['lock_index_enabled'],
      logger,
      instrumenter,
      instrument,
      log_sampling_enabled,
      log_sampling_percent,
      log_sampler,
      log_sample_this,
      instr_sampling_enabled,
      instr_sampling_percent,
      instr_sampler,
      instr_sample_this,
      tracer,
      trace_sampling_enabled,
      trace_sampling_percent,
      trace_sampler,
      trace_sample_this,
      trace_attributes
    )
  end

  # Adds the lock keys without the lock index entry (keys of older RQL versions, keys created while
  # the lock index was disabled) to the lock index (`rql:index:locks`). Invoke it once after the
  # lock index is enabled (`config['lock_index_enabled']`) on all your processes: lock-iterating
  # operations (the swarm, `#locks`, `#queues`, `#keys`, `#clear_locks`, ...) find locks via
  # the lock index only.
  #   - works regardless of `config['lock_index_enabled']` (the lock index is not used and not
  #     maintained while it is disabled);
  #   - one SCAN pass over the RQL keys;
  #   - lock queues without TTL (older RQL versions) get `queue_ttl` as their TTL;
  #   - idempotent: the lock index scores are never decreased, already indexed keys stay as is;
  #
  # @option scan_size [Integer]
  #   - the batch of scanned keys for Redis'es SCAN command;
  #   - `config['lock_release_batch_size']` is used by default;
  # @option queue_ttl [Integer]
  #   - TTL of the lock queues without TTL (in seconds);
  #   - `config['default_queue_ttl']` is used by default;
  # @option lock_index_grace_period [Integer]
  #   - the lock index score margin over the key lifetime (in milliseconds);
  #   - `config['lock_index_grace_period']` is used by default;
  # @option logger [::Logger,#debug]
  # @option instrumenter [#notify]
  # @option instrument [NilClass,Any]
  # @option log_sampling_enabled [Boolean]
  # @option log_sampling_percent [Integer]
  # @option log_sampler [#sampling_happened?,Module<RedisQueuedLocks::Logging::Sampler>]
  # @option log_sample_this [Boolean]
  # @option instr_sampling_enabled [Boolean]
  # @option instr_sampling_percent [Integer]
  # @option instr_sampler [#sampling_happened?,Module<RedisQueuedLocks::Instrument::Sampler>]
  # @option instr_sample_this [Boolean]
  # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
  # @option trace_sampling_enabled [Boolean]
  # @option trace_sampling_percent [Integer]
  # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
  # @option trace_sample_this [Boolean]
  # @option trace_attributes [Hash<String,Any>,NilClass]
  # @return [Hash<Symbol,Boolean|Hash<Symbol,Integer>>]
  #   Format: { ok: true, result: { idx_key_cnt: Integer } } (the number of indexed keys)
  #
  # @api public
  # @since 1.20.0
  # @version 2.2.0
  def reindex_locks(
    scan_size: config['lock_release_batch_size'],
    queue_ttl: config['default_queue_ttl'],
    lock_index_grace_period: config['lock_index_grace_period'],
    logger: config['logger'],
    instrumenter: config['instrumenter'],
    instrument: nil,
    log_sampling_enabled: config['log_sampling_enabled'],
    log_sampling_percent: config['log_sampling_percent'],
    log_sampler: config['log_sampler'],
    log_sample_this: false,
    instr_sampling_enabled: config['instr_sampling_enabled'],
    instr_sampling_percent: config['instr_sampling_percent'],
    instr_sampler: config['instr_sampler'],
    instr_sample_this: false,
    tracer: config['tracer'],
    trace_sampling_enabled: config['trace_sampling_enabled'],
    trace_sampling_percent: config['trace_sampling_percent'],
    trace_sampler: config['trace_sampler'],
    trace_sample_this: false,
    trace_attributes: nil
  )
    RedisQueuedLocks::Acquirer::ReindexLocks.reindex_locks(
      redis_client,
      scan_size,
      queue_ttl,
      lock_index_grace_period,
      logger,
      instrumenter,
      instrument,
      log_sampling_enabled,
      log_sampling_percent,
      log_sampler,
      log_sample_this,
      instr_sampling_enabled,
      instr_sampling_percent,
      instr_sampler,
      instr_sample_this,
      tracer,
      trace_sampling_enabled,
      trace_sampling_percent,
      trace_sampler,
      trace_sample_this,
      trace_attributes
    )
  end
end
# rubocop:enable Metrics/ClassLength
