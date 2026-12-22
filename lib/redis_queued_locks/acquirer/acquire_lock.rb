# frozen_string_literal: true

# @api private
# @since 1.0.0
# @version 2.2.0
# rubocop:disable Metrics/ModuleLength
# rubocop:disable Metrics/MethodLength
# rubocop:disable Metrics/ClassLength
# rubocop:disable Metrics/BlockNesting
module RedisQueuedLocks::Acquirer::AcquireLock
  require_relative 'acquire_lock/log_visitor'
  require_relative 'acquire_lock/instr_visitor'
  require_relative 'acquire_lock/trace_visitor'
  require_relative 'acquire_lock/delay_execution'
  require_relative 'acquire_lock/with_acq_timeout'
  require_relative 'acquire_lock/yield_expire'
  require_relative 'acquire_lock/try_to_lock'
  require_relative 'acquire_lock/dequeue_from_lock_queue'

  # @since 1.14.0
  extend RedisQueuedLocks::Utilities
  # @since 1.0.0
  extend TryToLock
  # @since 1.0.0
  extend DelayExecution
  # @since 1.3.0
  extend YieldExpire
  # @since 1.0.0
  extend WithAcqTimeout
  # @since 1.7.0
  extend DequeueFromLockQueue

  class << self
    # @param redis [RedisClient]
    #   Redis connection client.
    # @param lock_name [String]
    #   Lock name to be acquirer.
    # @option process_id [Integer,String]
    #   The process that want to acquire a lock.
    # @option thread_id [Integer,String]
    #   The process's thread that want to acquire a lock.
    # @option fiber_id [Integer,String]
    #   A current fiber that want to acquire a lock.
    # @option ractor_id [Integer,String]
    #   The current ractor that want to acquire a lock.
    # @option ttl [Integer]
    #   Lock's time to live (in milliseconds). A positive Integer (both modes).
    # @option queue_ttl [Integer]
    #   Lifetime of the acuier's lock request. In seconds.
    # @option lock_index_enabled [Boolean]
    #   - Maintain the lock index (`rql:index:locks`): the lock request and the obtained lock are
    #     indexed, the lock request queue gets TTL, expired lock names are dropped from the index;
    #   - `config['lock_index_enabled']` (the client-wide mode, not a per-call option);
    # @option lock_index_grace_period [Integer]
    #   - The lock index score margin over the lock key lifetime (in milliseconds): the lock name
    #     stays in the lock index for this period after the expiration of the lock keys;
    #   - tolerance of the client clock skew (between hosts) and of the network latency;
    #   - pre-configured in `config['lock_index_grace_period']`;
    #   - used only with the enabled lock index (`lock_index_enabled`);
    # @option timeout [Integer,NilClass]
    #   Time period whe should try to acquire the lock (in seconds). Nil means "without timeout"
    #   (`0` is the same as `nil`: `Timeout.timeout(0)` sets no timeout).
    # @option timed [Boolean]
    #   Limit the invocation time period of the passed block of code by the lock's TTL.
    # @option auto_extend [Boolean]
    #   Keep the lock alive while the passed block of code is running: see `Client#lock`.
    # @option auto_extend_ttl [Integer,NilClass]
    #   How long the lock lives after an auto extension (in milliseconds), `nil`: the lock ttl.
    # @option max_hold_time_during_auto_extend [Integer,NilClass]
    #   The limit of the auto extension (in milliseconds), `nil`: no limit; the block of code can
    #   move it (`RedisQueuedLocks::LockKeeper::LockLease#hold_for`).
    # @option lock_keeper [RedisQueuedLocks::LockKeeper]
    #   The lock keeper of the client.
    # @option retry_count [Integer,NilClass]
    #   How many times we should try to acquire a lock. Nil means "infinite retries".
    # @option retry_delay [Integer]
    #   A time-interval between the each retry (in milliseconds).
    # @option retry_jitter [Integer]
    #   Time-shift range for retry-delay (in milliseconds).
    # @option raise_errors [Boolean]
    #   Raise errors on exceptional cases.
    # @option instrumenter [#notify]
    #   See RedisQueuedLocks::Instrument::ActiveSupport for example.
    # @option identity [String]
    #   Unique acquire identifier that is also should be unique between processes and pods
    #   on different machines. By default the uniq identity string is
    #   a 16-character hex string (`SecureRandom.hex(8)`).
    # @option fail_fast [Boolean]
    #   Should the required lock to be checked before the try and exit immidetly if lock is
    #   already obtained.
    # @option meta [NilClass,Hash<String|Symbol,Any>]
    #   - A custom metadata wich will be passed to the lock data in addition to the existing data;
    #   - Metadata can not contain reserved lock data keys;
    # @option detailed_acq_timeout_error [Boolean]
    #   - Add additional data to the acquirement timeout error such as the current lock queue state
    #   and the required lock state;
    #   - See `config['detailed_acq_timeout_error']` for details;
    # @option logger [::Logger,#debug]
    #   - Logger object used from the configuration layer (see config['logger']);
    #   - See `RedisQueuedLocks::Logging::VoidLogger` for example;
    #   - Supports `SemanticLogger::Logger` (see "semantic_logger" gem)
    # @option log_lock_try [Boolean]
    #   - should be logged the each try of lock acquiring (a lot of logs can be generated depending
    #     on your retry configurations);
    #   - see `config['log_lock_try']`;
    # @option instrument [NilClass,Any]
    #   - Custom instrumentation data wich will be passed to the instrumenter's payload
    #     with :instrument key;
    # @option conflict_strategy [Symbol]
    #   - The conflict strategy mode for cases when the process that obtained the lock
    #     want to acquire this lock again;
    #   - By default uses `:wait_for_lock` strategy;
    #   - pre-confured in `config['default_conflict_strategy']`;
    #   - Supports:
    #     - `:work_through`;
    #     - `:extendable_work_through`;
    #     - `:wait_for_lock`;
    #     - `:dead_locking`;
    # @option rw_mode [Symbol]
    #   - `:write` (default) - exclusive lock: waits for the write lock and for all read locks;
    #   - `:read` - shared lock: waits for the write lock only (read locks do not block each other);
    #   - `:queued` access strategy orders read and write requests in FIFO between modes
    #     (read request waits for earlier write requests, write request waits for earlier
    #     read requests and for earlier write requests);
    #   - `:meta` of the read lock is stored in the read lock data of the acquirer;
    #   - same-process conflicts: read-to-write lock upgrade fails with
    #     `RedisQueuedLocks::ConflictLockObtainError` for any conflict strategy except
    #     `:wait_for_lock` (it waits for the read lock expiration);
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
    #   - The lock request priority: from `RedisQueuedLocks::Resource::MIN_LOCK_PRIORITY` (`-100`)
    #     to `RedisQueuedLocks::Resource::MAX_LOCK_PRIORITY` (`100`), `0` by default, or a priority
    #     name of `lock_priorities` (resolved to its Integer priority: the lock request queues,
    #     the logs and the instrumentation use the Integer priority);
    #   - `:queued` access strategy: the lock request is placed in the lock request queue after all
    #     requests of the same or higher priority and before all requests of the lower priority
    #     (strict priority, FIFO inside the same priority; between modes too: the read and write
    #     lock request queues use the same positions);
    #   - `:random` access strategy: the lock request does not wait for its turn (it ignores the
    #     order of the lock request queues and the priorities of other requests), but it is queued
    #     at the position of its priority like a `:queued` one: `:queued` lock requests wait for it;
    #   - the obtained lock is never taken away: the priority orders the waiting lock requests only;
    #   - pre-configured in `config['default_lock_priority']`;
    # @option lock_priorities [Hash<Symbol,Integer>]
    #   - The priority names (`config['lock_priorities']`): a priority name => its Integer priority;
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
    #   - based on the ultra simple percent-based (weight-based) algorithm that uses
    #     SecureRandom.rand method so the algorithm error is ~(0%..13%);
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
    #   - based on the ultra simple percent-based (weight-based) algorithm that uses
    #     SecureRandom.rand method so the algorithm error is ~(0%..13%);
    #   - you can provide your own log sampler with bettter algorithm that should realize
    #     `sampling_happened?(percent) => boolean` interface
    #     (see `RedisQueuedLocks::Instrument::Sampler` for example);
    # @option instr_sample_this [Boolean]
    #   - marks the method that everything should be instrumneted
    #     despite the enabled instrumentation sampling;
    #   - makes sense when instrumentation sampling is enabled;
    # @option tracer [#start_span,#start_root_span,#add_event,#finish_span]
    #   - the tracer of the lock acquirement spans (see `RedisQueuedLocks::Tracing`);
    #   - pre-configured in `config['tracer']`;
    # @option trace_lock_try [Boolean]
    #   - the span of each lock attempt (`redis_queued_locks.lock.try`) with its obstacle event;
    #   - pre-configured in `config['trace_lock_try']`;
    # @option trace_sampling_enabled [Boolean]
    #   - enables <trace sampling>: only the configured percent of RQL cases will be traced;
    #   - pre-configured in `config['trace_sampling_enabled']`;
    # @option trace_sampling_percent [Integer]
    #   - the percent of cases that should be traced;
    #   - pre-configured in `config['trace_sampling_percent']`;
    # @option trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
    #   - the sampler that decides should be RQL case traced or not;
    #   - pre-configured in `config['trace_sampler']`;
    # @option trace_sample_this [Boolean]
    #   - marks the method that everything should be traced despite the enabled trace sampling;
    # @option trace_lock_names [Symbol]
    #   - the lock key in the span attributes: `:plain`, `:digest` or `:hidden`
    #     (see `RedisQueuedLocks::Tracing.lock_key_attribute`);
    #   - pre-configured in `config['trace_lock_names']`;
    # @option trace_lock_key_digest_length [Integer]
    #   - the length of the lock key digest (`trace_lock_names: :digest`);
    #   - client-wide: `config['trace_lock_key_digest_length']` (one key gives one digest);
    # @option trace_attributes [Hash<String,Any>,NilClass]
    #   - custom attributes of the `redis_queued_locks.lock` span (String keys);
    # @yield A block of code that should be executed after the successfully acquired lock.
    # @yieldparam lease [RedisQueuedLocks::LockKeeper::LockLease]
    #   The lease of an auto extended block of code (a block with arguments): see `Client#lock`.
    # @yieldreturn [Any]
    # @return [Hash<Symbol,Any>,yield]
    #  - Format: { ok: true/false, result: Any }
    #  - If block is given the result of block's yield will be returned.
    #
    # @api private
    # @since 1.0.0
    # @version 2.2.0
    def acquire_lock(
      redis,
      lock_name,
      process_id:,
      thread_id:,
      fiber_id:,
      ractor_id:,
      ttl:,
      queue_ttl:,
      lock_index_enabled:,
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
      meta:,
      detailed_acq_timeout_error:,
      instrument:,
      logger:,
      log_lock_try:,
      conflict_strategy:,
      rw_mode:,
      access_strategy:,
      priority:,
      lock_priorities:,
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
      trace_lock_key_digest_length:,
      trace_attributes:,
      &block
    )
      # Step 0: Prevent argument type incompatabilities
      # Step 0.1: prevent :meta incompatabiltiies (type)
      case meta # NOTE: do not ask why case/when is used here
      when Hash, NilClass then nil
      else
        raise(
          RedisQueuedLocks::ArgumentError,
          "`:meta` argument should be a type of NilClass or Hash, got #{meta.class}."
        )
      end

      # Step 0.1 (RW): prevent :rw_mode incompatabilities
      case rw_mode # NOTE: (steep) case/when narrows `Symbol` to `RQL::readWriteMode` below
      when :read, :write then nil
      else
        raise(
          RedisQueuedLocks::ArgumentError,
          "`:rw_mode` argument should be `:read` or `:write`, " \
          "got #{rw_mode.inspect}."
        )
      end

      # Step 0.1: prevent :ttl incompatibilities (both modes)
      #   - write lock: `PEXPIRE` with a non-positive ttl deletes the just obtained lock key in the
      #     obtaining transaction (the lock is "obtained" without the mutual exclusion);
      #   - read lock: the read lock expiration time is calculated from the lock ttl;
      if !ttl.is_a?(::Integer) || ttl <= 0
        raise(
          RedisQueuedLocks::ArgumentError,
          "`:ttl` argument should be a positive Integer, got #{ttl.inspect}."
        )
      end

      # Step 0.1: prevent :queue_ttl, :timeout, :retry_* and :lock_index_grace_period
      #   incompatibilities (the same ranges as their config keys):
      #   - a non-positive queue ttl drops the own lock request in the queueing pipeline (the lock
      #     request is always dead);
      #   - a negative timeout/retry delay/retry jitter fails `Timeout.timeout`/`sleep` in the
      #     middle of the acquirement (`0` timeout is the same as `nil`: no timeout);
      if !queue_ttl.is_a?(::Integer) || queue_ttl <= 0
        raise(
          RedisQueuedLocks::ArgumentError,
          "`:queue_ttl` argument should be a positive Integer, got #{queue_ttl.inspect}."
        )
      end
      if timeout != nil && (!timeout.is_a?(::Integer) || timeout < 0)
        raise(
          RedisQueuedLocks::ArgumentError,
          "`:timeout` argument should be nil or a non-negative Integer, got #{timeout.inspect}."
        )
      end
      if retry_count != nil && (!retry_count.is_a?(::Integer) || retry_count < 0)
        raise(
          RedisQueuedLocks::ArgumentError,
          "`:retry_count` argument should be nil or a non-negative Integer, " \
          "got #{retry_count.inspect}."
        )
      end
      if !retry_delay.is_a?(::Integer) || retry_delay < 0
        raise(
          RedisQueuedLocks::ArgumentError,
          "`:retry_delay` argument should be a non-negative Integer, got #{retry_delay.inspect}."
        )
      end
      if !retry_jitter.is_a?(::Integer) || retry_jitter < 0
        raise(
          RedisQueuedLocks::ArgumentError,
          "`:retry_jitter` argument should be a non-negative Integer, got #{retry_jitter.inspect}."
        )
      end
      if !lock_index_grace_period.is_a?(::Integer) || lock_index_grace_period < 0
        raise(
          RedisQueuedLocks::ArgumentError,
          "`:lock_index_grace_period` argument should be a non-negative Integer, " \
          "got #{lock_index_grace_period.inspect}."
        )
      end

      # Step 0.1: prevent :auto_extend_ttl and :max_hold_time_during_auto_extend incompatibilities
      #   (the same ranges as their config keys); the hold limit shorter than the lock ttl can not
      #   be reached: the lock is obtained for a longer time;
      if auto_extend_ttl != nil && (!auto_extend_ttl.is_a?(::Integer) || auto_extend_ttl <= 0)
        raise(
          RedisQueuedLocks::ArgumentError,
          "`:auto_extend_ttl` argument should be nil or a positive Integer, " \
          "got #{auto_extend_ttl.inspect}."
        )
      end
      if max_hold_time_during_auto_extend != nil &&
         (!max_hold_time_during_auto_extend.is_a?(::Integer) ||
          max_hold_time_during_auto_extend <= 0)
        raise(
          RedisQueuedLocks::ArgumentError,
          "`:max_hold_time_during_auto_extend` argument should be nil or a positive Integer, " \
          "got #{max_hold_time_during_auto_extend.inspect}."
        )
      end
      if auto_extend && block_given? &&
         max_hold_time_during_auto_extend && max_hold_time_during_auto_extend < ttl
        raise(
          RedisQueuedLocks::ArgumentError,
          "`:max_hold_time_during_auto_extend` argument of an auto extended lock should not " \
          "be less than `:ttl`, got #{max_hold_time_during_auto_extend.inspect} " \
          "(ttl: #{ttl.inspect})."
        )
      end

      # Step 0.1: prevent :priority incompatibilities (the same range as its config key)
      #   - a Symbol is a priority name of `config['lock_priorities']`: it is resolved to its
      #     Integer priority (the lock request queues, the logs and the instrumentation use the
      #     Integer priority; an unknown name stays a Symbol and fails the check);
      #   - each priority has its own band of positions in the lock request queues: the range
      #     bounds the shift of the positions (float scores lose precision with the shift: the FIFO
      #     order inside a priority keeps ~61 µs for -100..100, see `LOCK_PRIORITY_BAND`);
      priority = lock_priorities.fetch(priority, priority) if priority.is_a?(::Symbol)
      if !priority.is_a?(::Integer) ||
         priority < RedisQueuedLocks::Resource::MIN_LOCK_PRIORITY ||
         priority > RedisQueuedLocks::Resource::MAX_LOCK_PRIORITY
        raise(
          RedisQueuedLocks::ArgumentError,
          "`:priority` argument should be an Integer from " \
          "#{RedisQueuedLocks::Resource::MIN_LOCK_PRIORITY} to " \
          "#{RedisQueuedLocks::Resource::MAX_LOCK_PRIORITY} or a priority name of " \
          "`config['lock_priorities']` (#{lock_priorities.keys.map(&:inspect).join(', ')}), " \
          "got #{priority.inspect}."
        )
      end

      # Step 0.1: (tracing) prevent :trace_lock_names and :trace_attributes incompatibilities (the
      #   custom attributes have String keys: they never overwrite the attributes of RQL);
      RedisQueuedLocks::Tracing.validate_lock_names!(trace_lock_names)
      RedisQueuedLocks::Tracing.validate_attributes!(trace_attributes)

      # Step 0.2: prevent :meta incompatabiltiies (structure)
      #   - Symbol keys are written to the lock data as Strings (`Symbol#name`, as redis-client
      #     does it) and would overwrite the reserved lock data fields too;
      if meta.is_a?(::Hash) && (meta.any? do |key, _value|
        meta_key = key.is_a?(::Symbol) ? key.name : key
        meta_key == 'acq_id' ||
        meta_key == 'hst_id' ||
        meta_key == 'ts' ||
        meta_key == 'ini_ttl' ||
        meta_key == 'lock_key' ||
        meta_key == 'rem_ttl' ||
        meta_key == 'spc_ext_ttl' ||
        meta_key == 'spc_cnt' ||
        meta_key == 'l_spc_ext_ini_ttl' ||
        meta_key == 'l_spc_ext_ts' ||
        meta_key == 'l_spc_ts' ||
        meta_key == 'rw_mode'
      end)
        raise(
          RedisQueuedLocks::ArgumentError,
          '`:meta` keys can not overlap reserved lock data keys ' \
          '"acq_id", "hst_id", "ts", "ini_ttl", "lock_key", "rem_ttl", "spc_cnt", ' \
          '"spc_ext_ttl", "l_spc_ext_ini_ttl", "l_spc_ext_ts", "l_spc_ts", "rw_mode"'
        )
      end

      # Step 1: prepare lock requirements (generate lock name, calc lock ttl, etc).
      acquirer_id = RedisQueuedLocks::Resource.acquirer_identifier(
        process_id,
        thread_id,
        fiber_id,
        ractor_id,
        identity
      )
      host_id = RedisQueuedLocks::Resource.host_identifier(
        process_id,
        thread_id,
        ractor_id,
        identity
      )
      lock_ttl = ttl
      lock_key = RedisQueuedLocks::Resource.prepare_lock_key(lock_name)
      lock_key_queue = RedisQueuedLocks::Resource.prepare_lock_queue(lock_name)

      # NOTE: (RW) write lock requests use the classic lock queue (lock_key_queue)
      read_lock_key_queue = RedisQueuedLocks::Resource.prepare_read_lock_queue(lock_name)
      lock_readers_key = RedisQueuedLocks::Resource.prepare_lock_readers(lock_name)
      # NOTE: (RW) read lock data key is required by read lock requests only (write lock requests
      #   never obtain read locks: read-to-write lock upgrade is not supported);
      read_lock_key =
        if rw_mode == :read
          RedisQueuedLocks::Resource.prepare_read_lock_key(lock_name, acquirer_id)
        end

      # NOTE: the position in the lock request queue: the enqueue time shifted by the priority band
      #   (see `RedisQueuedLocks::Resource::LOCK_PRIORITY_BAND`);
      acquirer_position = RedisQueuedLocks::Resource.calc_initial_acquirer_position(priority)

      log_sampled = RedisQueuedLocks::Logging.should_log?(
        log_sampling_enabled,
        log_sample_this,
        log_sampling_percent,
        log_sampler
      )
      instr_sampled = RedisQueuedLocks::Instrument.should_instrument?(
        instr_sampling_enabled,
        instr_sample_this,
        instr_sampling_percent,
        instr_sampler
      )
      trace_sampled = RedisQueuedLocks::Tracing.should_trace?(
        tracer,
        trace_sampling_enabled,
        trace_sample_this,
        trace_sampling_percent,
        trace_sampler
      )
      # NOTE: (tracing) the lock key of the span attributes (`trace_lock_names`): computed once
      trace_lock_key =
        if trace_sampled
          RedisQueuedLocks::Tracing.lock_key_attribute(
            lock_key, trace_lock_names, trace_lock_key_digest_length
          )
        end

      # Step X: intermediate result observer
      # NOTE: (steep) an inline assertion: Steep ignores the `@type var` annotations of a method
      #   body with the method-level `ensure` (the spans of the tracing are finished there);
      acq_process = {
        lock_info: {},
        should_try: true,
        tries: 0,
        reentrant_retries: 0,
        acquired: false,
        lock_obtaining_sent: false, # NOTE: see `try_to_lock`
        result: nil,
        try_start_time: nil,
        acq_time: nil, # NOTE: in milliseconds
        hold_time: nil, # NOTE: in milliseconds
        rel_time: nil # NOTE: in milliseconds
      } #: Hash[Symbol,untyped]

      # NOTE: the cleanup of a failed acquirement (the timeout of `with_acq_timeout` and the
      #   failures of Step 2.2):
      #   - the lock is obtained right before the timeout: the acquirement is completed (`true`);
      #   - the obtaining transaction of an interrupted attempt can be applied by Redis without the
      #     reply (the timeout comes while the reply is read or before the lock is reported): this
      #     lock is released (owner-checked: it belongs to another acquirer when the transaction is
      #     aborted);
      #   - the lock request is dropped from the queue (`false`);
      # NOTE: (tracing) the span of the acquirement (Step 2): its events are reported by the cleanup
      #   of a failed acquirement too;
      # @type var acq_span: untyped
      acq_span = nil
      acq_dequeue = proc do
        next true if acq_process[:acquired]

        # NOTE: (tracing) the failures of Step 2.2 stop the cycle before the cleanup: the cycle is
        #   still running when the acquirement timeout comes;
        if acq_process[:should_try]
          TraceVisitor.lock_acquirement_timeout(tracer, acq_span, trace_lock_key, timeout)
        end
        dequeue_span = TraceVisitor.start_lock_dequeue(
          tracer, acq_span, trace_lock_key, rw_mode, acq_process[:lock_obtaining_sent]
        )
        # @type var dequeue_error: ::Exception?
        dequeue_error = nil
        begin
          if acq_process[:lock_obtaining_sent]
            release_unconfirmed_lock(
              redis, logger, lock_key, rw_mode, lock_readers_key, read_lock_key, queue_ttl,
              acquirer_id, host_id, access_strategy, log_sampled
            )
          end
          dequeue_from_lock_queue(
            redis,
            logger,
            lock_key,
            rw_mode,
            lock_key_queue,
            read_lock_key_queue,
            queue_ttl,
            acquirer_id,
            host_id,
            access_strategy,
            log_sampled,
            instr_sampled
          )
        rescue ::StandardError, ::Timeout::ExitException => error
          dequeue_error = error
          raise
        ensure
          TraceVisitor.finish_lock_dequeue(tracer, dequeue_span, dequeue_error)
        end
        false
      end

      # NOTE: (tracing) the span of the `lock` invocation: finished by the method-level `ensure`
      lock_span = TraceVisitor.start_lock(
        tracer, trace_sampled, trace_lock_key, rw_mode, priority, ttl, queue_ttl, timeout,
        retry_count, fail_fast, access_strategy, conflict_strategy, timed, auto_extend, acquirer_id,
        host_id, lock_index_enabled, trace_attributes
      )

      LogVisitor.start_lock_obtaining(
        logger, log_sampled, lock_key,
        queue_ttl, acquirer_id, host_id, access_strategy, rw_mode, priority
      )

      # Step 1.1: (auto extension) the lock keeper should be ready before the lock is obtained
      lock_keeper.start if auto_extend && block_given?

      # Step 2: try to lock with timeout
      # NOTE: the acquirement start time is defined out of the timeout block: the failed
      #   acquirement reports the acquirement time too (Steps 3.b and 3.c);
      acq_start_time = clock_gettime
      # NOTE: (tracing) the span of the acquirement: finished right after the acquirement (below) or
      #   by the method-level `ensure` (an error of the acquirement);
      acq_span =
        TraceVisitor.start_lock_acquirement(tracer, lock_span, trace_lock_key, rw_mode, priority)
      with_acq_timeout(
        redis,
        timeout,
        lock_key,
        lock_name,
        raise_errors,
        detailed_acq_timeout_error,
        on_timeout: acq_dequeue
      ) do
        # Step 2.1: cyclically try to obtain the lock
        while acq_process[:should_try]

          LogVisitor.start_try_to_lock_cycle(
            logger, log_sampled, lock_key,
            queue_ttl, acquirer_id, host_id, access_strategy, rw_mode, priority
          )

          # Step 2.X: check the actual score: is it in queue ttl limit or not?
          if RedisQueuedLocks::Resource.dead_score_reached?(acquirer_position, priority, queue_ttl)
            # Step 2.X.X: dead score reached => re-queue the lock request with the new score
            #   (the end of the requests of the same priority);
            acquirer_position = RedisQueuedLocks::Resource.calc_initial_acquirer_position(priority)

            LogVisitor.dead_score_reached__reset_acquirer_position(
              logger, log_sampled, lock_key,
              queue_ttl, acquirer_id, host_id, access_strategy, rw_mode, priority
            )
            TraceVisitor.dead_score_reached__reset_acquirer_position(
              tracer, acq_span, trace_lock_key, priority
            )
          end

          acq_process[:try_start_time] = clock_gettime

          # NOTE: (tracing) the span of the attempt (`trace_lock_try`): an attempt interrupted by
          #   the acquirement timeout is not an error of the attempt (see `finish_lock_try`)
          try_span = TraceVisitor.start_lock_try(
            tracer, acq_span, trace_lock_try, trace_lock_key,
            acq_process[:tries], acq_process[:reentrant_retries]
          )
          # @type var try_result: untyped
          try_result = nil
          # @type var try_error: ::Exception?
          try_error = nil
          begin
            # NOTE: (steep ignorance) pattern matching is not supported in steep
            # steep:ignore:start
            try_to_lock(
              redis,
              logger,
              log_lock_try,
              lock_key,
              rw_mode,
              lock_key_queue,
              read_lock_key_queue,
              lock_readers_key,
              read_lock_key,
              lock_name,
              acquirer_id,
              host_id,
              acquirer_position,
              priority,
              lock_ttl,
              queue_ttl,
              lock_index_enabled,
              lock_index_grace_period,
              fail_fast,
              conflict_strategy,
              access_strategy,
              meta,
              acq_process[:tries] > 0, # NOTE: retry attempt (see "pre-check" in `try_to_lock`)
              acq_process,
              log_sampled,
              instr_sampled,
              tracer,
              try_span || acq_span, # NOTE: (tracing) the span of the attempt events
              trace_lock_try,
              trace_lock_key
            ) => { ok:, result: }
            # steep:ignore:end
            try_result = result
          rescue ::StandardError, ::Timeout::ExitException => error
            try_error = error
            raise
          ensure
            TraceVisitor.finish_lock_try(tracer, try_span, try_result, try_error)
          end

          # @type var ok: bool
          # @type var result: Symbol|Hash[Symbol,untyped]

          acq_end_time = clock_gettime
          acq_time = ((acq_end_time - acq_start_time) / 1_000.0).ceil(2)

          # Step X: save the intermediate results to the result observer
          acq_process[:result] = result
          acq_process[:acq_end_time] = acq_end_time

          # Step 2.1: analyze an acquirement attempt
          if ok
            # @type var result: Hash[Symbol,untyped]

            # Step X: (instrumentation)
            if acq_process[:result][:process] == :extendable_conflict_work_through
              # instrumetnation: (reentrant lock with ttl extension)
              LogVisitor.extendable_reentrant_lock_obtained(
                logger, log_sampled, result[:lock_key],
                queue_ttl, acquirer_id, host_id, acq_time, access_strategy, rw_mode,
                priority
              )
              InstrVisitor.extendable_reentrant_lock_obtained(
                instrumenter, instr_sampled, result[:lock_key], rw_mode, priority,
                result[:ttl], result[:acq_id], result[:hst_id], result[:ts], acq_time,
                instrument
              )
            elsif acq_process[:result][:process] == :conflict_work_through
              # instrumetnation: (reentrant lock without ttl extension)
              LogVisitor.reentrant_lock_obtained(
                logger, log_sampled, result[:lock_key],
                queue_ttl, acquirer_id, host_id, acq_time, access_strategy, rw_mode,
                priority
              )
              InstrVisitor.reentrant_lock_obtained(
                instrumenter, instr_sampled, result[:lock_key], rw_mode, priority,
                result[:ttl], result[:acq_id], result[:hst_id], result[:ts], acq_time,
                instrument
              )
            else
              # instrumentation: (classic lock obtain)
              # NOTE: classic is: acq_process[:result][:process] == :lock_obtaining
              LogVisitor.lock_obtained(
                logger, log_sampled, result[:lock_key],
                queue_ttl, acquirer_id, host_id, acq_time, access_strategy, rw_mode,
                priority
              )
              InstrVisitor.lock_obtained(
                instrumenter, instr_sampled, result[:lock_key], rw_mode, priority,
                result[:ttl], result[:acq_id], result[:hst_id], result[:ts], acq_time,
                instrument
              )
            end

            # Step 2.1.a: successfully acquired => build the result
            acq_process[:lock_info] = {
              lock_key: result[:lock_key],
              acq_id: result[:acq_id],
              hst_id: result[:hst_id],
              ts: result[:ts],
              ttl: result[:ttl],
              process: result[:process]
            }
            # NOTE: (RW) the mode of the really held lock (internal, used for the lock release)
            acq_process[:held_rw_mode] = result[:rw_mode]
            acq_process[:acquired] = true
            acq_process[:should_try] = false
            acq_process[:acq_time] = acq_time
            acq_process[:acq_end_time] = acq_end_time
          else
            # @type var result: Symbol

            # NOTE: the failed attempt has obtained nothing (an aborted obtaining transaction too)
            acq_process[:lock_obtaining_sent] = false

            # Step 2.1.b: the already held lock is changed during the reentrant attempt (an
            #   extension of the lock keeper, for example): the lock is not lost and the attempt
            #   has failed nothing: the next attempt is made at once (no delay, no spent try, no
            #   `fail_fast` failure) and it sees the actual lock state;
            if result == :reentrant_lock_is_changed_during_extension &&
               acq_process[:reentrant_retries] < TryToLock::MAX_REENTRANT_EXTENSION_RETRIES
              acq_process[:reentrant_retries] += 1
              TraceVisitor.reentrant_lock_is_changed(
                tracer, acq_span, trace_lock_key, acq_process[:reentrant_retries]
              )
              next
            end

            TraceVisitor.lock_try_failed(
              tracer, acq_span, trace_lock_key, acq_process[:tries],
              acq_process[:reentrant_retries], result
            )

            # Step 2.2: failed to acquire. anylize each case and act in accordance
            case acq_process[:result]
            when :fail_fast_no_try # Step 2.2.a: fail without try
              acq_process[:should_try] = false

              if raise_errors
                raise(
                  RedisQueuedLocks::LockAlreadyObtainedError,
                  "Lock #{lock_key.inspect} is already obtained."
                )
              end
            when :conflict_dead_lock # Step 2.2.b: fail after dead lock
              acq_process[:tries] += 1
              acq_process[:should_try] = false
              acq_process[:result] = :conflict_dead_lock
              acq_dequeue.call

              if raise_errors
                raise(
                  RedisQueuedLocks::ConflictLockObtainError,
                  "Lock Conflict: trying to acquire the lock #{lock_key.inspect} that is " \
                  "already acquired by the current acquirer (acq_id: #{acquirer_id.inspect})."
                )
              end
            when :conflict_lock_upgrade # Step 2.2.c (RW): fail after lock upgrade attempt
              acq_process[:tries] += 1
              acq_process[:should_try] = false
              acq_process[:result] = :conflict_lock_upgrade
              acq_dequeue.call

              if raise_errors
                raise(
                  RedisQueuedLocks::ConflictLockObtainError,
                  "Lock Conflict: trying to acquire the write lock #{lock_key.inspect} while " \
                  "the current acquirer holds its read lock (acq_id: #{acquirer_id.inspect}): " \
                  "read-to-write lock upgrade is not supported " \
                  "(conflict strategy: :#{conflict_strategy})."
                )
              end
            else
              acq_process[:tries] += 1 # Step RETRY: possible retry case

              if fail_fast # Step RETRY.A: fail after try
                acq_process[:should_try] = false
                acq_process[:result] = :fail_fast_after_try
                acq_dequeue.call

                if raise_errors
                  raise(
                    RedisQueuedLocks::LockAlreadyObtainedError,
                    "Lock #{lock_key.inspect} is already obtained."
                  )
                end
              else
                # Step RETRY.B: fail cuz the retry count is reached
                if retry_count != nil && acq_process[:tries] >= retry_count
                  acq_process[:should_try] = false
                  acq_process[:result] = :retry_limit_reached
                  acq_dequeue.call

                  if raise_errors
                    raise(
                      RedisQueuedLocks::LockAcquirementRetryLimitError,
                      "Failed to acquire the lock #{lock_key.inspect} " \
                      "for the given retry_count limit (#{retry_count} times)."
                    )
                  end
                else
                  # Step RETRY.X: no significant failures => retry easily :)
                  # NOTE:
                  #   delay the exceution in order to prevent chaotic lock-acquire attempts
                  #   and to allow other processes and threads to obtain the lock too.
                  delay_execution(retry_delay, retry_jitter)
                end
              end
            end
          end
        end
      end

      # NOTE: (tracing) the acquirement is completed (the lock is obtained or the acquirement has
      #   failed): the span of the acquirement is finished before the hold span is started;
      if acq_span
        TraceVisitor.finish_lock_acquirement(
          tracer, acq_span, acq_process[:acquired], acq_process[:result],
          acq_process[:should_try], acq_process[:tries], nil
        )
        acq_span = nil
      end

      # Step 3: analyze acquirement result
      if acq_process[:acquired]
        # Step 3.a: acquired successfully => run logic or return the result of acquirement
        if block_given?
          begin
            yield_time = clock_gettime

            # NOTE: the budget of a `timed` block (see `Resource::REDIS_TIMESHIFT_ERROR`):
            #   - the lock ttl starts inside the attempt (write: `EXEC` of the transaction,
            #     read: `TIME` of the lock state read), this moment is unknown on the client:
            #     the time is counted from the start of the successful attempt (it is
            #     earlier, the budget can only be shorter than the real lifetime of the lock);
            #   - the Redis time error is a margin: it decreases the budget;
            ttl_shift = (
              (yield_time - acq_process[:try_start_time]) / 1_000.0 +
              RedisQueuedLocks::Resource::REDIS_TIMESHIFT_ERROR
            ).ceil(2)

            should_expire =
              acq_process[:result][:process] != :extendable_conflict_work_through &&
              acq_process[:result][:process] != :conflict_work_through

            should_decrease =
              acq_process[:result][:process] == :extendable_conflict_work_through

            yield_expire(
              redis,
              logger,
              lock_key,
              lock_readers_key,
              read_lock_key,
              acq_process[:held_rw_mode],
              lock_name,
              acquirer_id,
              host_id,
              access_strategy,
              timed,
              ttl_shift,
              ttl,
              queue_ttl,
              lock_index_enabled,
              lock_index_grace_period,
              meta,
              log_sampled,
              instr_sampled,
              should_expire, # NOTE: should expire the lock after the block execution
              should_decrease, # NOTE: should decrease the lock ttl in reentrant locks?
              lock_keeper,
              auto_extend,
              auto_extend_ttl,
              max_hold_time_during_auto_extend,
              acq_process[:try_start_time],
              instrumenter,
              instrument,
              tracer,
              lock_span,
              trace_lock_key,
              &block
            )
          ensure
            acq_process[:rel_time] = clock_gettime
            acq_process[:hold_time] = (
              (acq_process[:rel_time] - acq_process[:acq_end_time]) / 1_000.0
            ).ceil(2)

            if acq_process[:result][:process] == :extendable_conflict_work_through ||
               acq_process[:result][:process] == :conflict_work_through
              # Step X (instrumentation): reentrant_lock_hold_completes
              InstrVisitor.reentrant_lock_hold_completes(
                instrumenter,
                instr_sampled,
                acq_process[:lock_info][:lock_key],
                rw_mode,
                priority,
                acq_process[:lock_info][:ttl],
                acq_process[:lock_info][:acq_id],
                acq_process[:lock_info][:hst_id],
                acq_process[:lock_info][:ts],
                acq_process[:acq_time],
                acq_process[:hold_time],
                instrument
              )
            else
              # Step X (instrumentation): lock_hold_and_release
              InstrVisitor.lock_hold_and_release(
                instrumenter,
                instr_sampled,
                acq_process[:lock_info][:lock_key],
                rw_mode,
                priority,
                acq_process[:lock_info][:ttl],
                acq_process[:lock_info][:acq_id],
                acq_process[:lock_info][:hst_id],
                acq_process[:lock_info][:ts],
                acq_process[:acq_time],
                acq_process[:hold_time],
                instrument
              )
            end
          end
        else
          { ok: true, result: acq_process[:lock_info] } #: { ok: bool, result: Hash[Symbol,untyped] }
        end
      else
        if acq_process[:result] != :retry_limit_reached &&
           acq_process[:result] != :fail_fast_no_try &&
           acq_process[:result] != :fail_fast_after_try &&
           acq_process[:result] != :conflict_dead_lock &&
           acq_process[:result] != :conflict_lock_upgrade
          # NOTE: we have only two situations if lock is not acquired without explicit failures:
          #   - time limit is reached;
          #   - retry count limit is reached;
          #   - **(notice: in other cases the lock obtaining time and tries count are infinite)
          acq_process[:result] = :timeout_reached
        end
        # Step 3.b: lock is not acquired (acquirer is dequeued by timeout callback)
        acq_time = ((clock_gettime - acq_start_time) / 1_000.0).ceil(2)
        acq_process[:acq_time] = acq_time
        LogVisitor.lock_obtaining_failed(
          logger, log_sampled, lock_key, queue_ttl, acquirer_id, host_id,
          acq_time, access_strategy, rw_mode, priority, acq_process[:result]
        )
        InstrVisitor.lock_obtaining_failed(
          instrumenter, instr_sampled, lock_key, rw_mode, priority, lock_ttl, acquirer_id,
          host_id, Time.now.to_f, acq_time, acq_process[:result], instrument
        )
        { ok: false, result: acq_process[:result] } #: { ok: bool, result: Symbol }
      end
    rescue RedisQueuedLocks::LockAlreadyObtainedError,
           RedisQueuedLocks::ConflictLockObtainError,
           RedisQueuedLocks::LockAcquirementRetryLimitError,
           RedisQueuedLocks::LockAcquirementTimeoutError => error
      # Step 3.c: (raise_errors) the failed acquirement is reported before the error is raised
      #   (like Step 3.b); errors of the block of code under the obtained lock are not reported;
      # NOTE: (steep) the locals of the method body are nilable in the method-level `rescue` for
      #   Steep, but these errors are raised by the acquirement only (after Step 1: the locals
      #   are assigned);
      # steep:ignore:start
      unless acq_process[:acquired]
        if error.is_a?(RedisQueuedLocks::LockAcquirementTimeoutError)
          acq_process[:result] = :timeout_reached
        end
        acq_time = ((clock_gettime - acq_start_time) / 1_000.0).ceil(2)
        acq_process[:acq_time] = acq_time
        LogVisitor.lock_obtaining_failed(
          logger, log_sampled, lock_key, queue_ttl, acquirer_id, host_id,
          acq_time, access_strategy, rw_mode, priority, acq_process[:result]
        )
        InstrVisitor.lock_obtaining_failed(
          instrumenter, instr_sampled, lock_key, rw_mode, priority, lock_ttl, acquirer_id,
          host_id, Time.now.to_f, acq_time, acq_process[:result], instrument
        )
      end
      # steep:ignore:end
      trace_error = error
      raise
    rescue ::StandardError, ::Timeout::ExitException => error
      # NOTE: (tracing) the error that leaves the `lock` invocation (the acquirement or the block
      #   of code): the spans that are still open are finished with it (see `ensure`);
      trace_error = error
      raise
    ensure
      # NOTE: (tracing) the spans are finished in the reverse order of their start (the span of
      #   the acquirement is open only when the acquirement is broken by an error); the locals are
      #   assigned when the span of the `lock` invocation is started (after Step 1);
      # steep:ignore:start
      if lock_span
        if acq_span
          TraceVisitor.finish_lock_acquirement(
            tracer, acq_span, acq_process[:acquired], acq_process[:result],
            acq_process[:should_try], acq_process[:tries], trace_error
          )
        end
        TraceVisitor.finish_lock(
          tracer, lock_span, acq_process[:acquired], acq_process[:result], acq_process[:tries],
          acq_process[:acq_time], acq_process[:hold_time], trace_error
        )
      end
      # steep:ignore:end
    end
  end
end
# rubocop:enable Metrics/ModuleLength
# rubocop:enable Metrics/MethodLength
# rubocop:enable Metrics/ClassLength
# rubocop:enable Metrics/BlockNesting
