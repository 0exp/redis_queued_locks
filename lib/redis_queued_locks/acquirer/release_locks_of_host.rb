# frozen_string_literal: true

# @api private
# @since 2.1.0
# @version 2.2.0
# rubocop:disable Metrics/ModuleLength
module RedisQueuedLocks::Acquirer::ReleaseLocksOfHost
  # @since 2.1.0
  extend RedisQueuedLocks::Utilities

  # rubocop:disable Metrics/ClassLength
  class << self
    # Release all locks (write locks and read locks) and all lock requests (write and read queues)
    # of all acquirers of the given host (all fibers of the host thread).
    #
    # NOTE: (known limitation) a write lock owner is checked (`HGET`) and the lock is deleted
    #   (`DEL`) in two round trips without `WATCH`: a lock re-acquired in between by another
    #   acquirer can be deleted (the same as `ReleaseLocksOf`);
    #
    # @param refused_host_id [String]
    #   A host whose locks and requests (of all its acquirers) should be released.
    # @param redis [RedisClient]
    #   Redis connection client.
    # @param lock_scan_size [Integer]
    #   The number of lock keys (the disabled lock index: the SCAN count of the single SCAN pass
    #   over the lock keys and lock queues) or locks (lock names, the enabled lock index: the ZSCAN
    #   count of the single ZSCAN pass over the lock index) that should be processed in a time.
    # @param queue_scan_size [Integer]
    #   The number of lock queues that should be processed removing the host requests from them
    #   (in two round trips).
    # @param lock_index_enabled [Boolean]
    #   Find locks via the lock index instead of the keyspace SCAN.
    # @param logger [::Logger,#debug]
    #   - Logger object used from `configuration` layer (see config['logger']);
    #   - See RedisQueuedLocks::Logging::VoidLogger for example;
    # @param instrumenter [#notify]
    #   See RedisQueuedLocks::Instrument::ActiveSupport for example.
    # @param instrument [NilClass,Any]
    #    - Custom instrumentation data wich will be passed to the instrumenter's payload
    #      with :instrument key;
    # @param log_sampling_enabled [Boolean]
    #   - enables <log sampling>: only the configured percent of RQL cases will be logged;
    #   - disabled by default;
    #   - works in tandem with <config['log_sampling_percent']> and <config['log_sampler']>;
    # @param log_sampling_percent [Integer]
    #   - the percent of cases that should be logged;
    #   - take an effect when <config['log_sampling_enabled']> is true;
    #   - works in tandem with <config['log_sampling_enabled']> and <config['log_sampler']> configs;
    # @param log_sampler [#sampling_happened?,Module<RedisQueuedLocks::Logging::Sampler>]
    #   - percent-based log sampler that decides should be RQL case logged or not;
    #   - works in tandem with <config['log_sampling_enabled']> and
    #     <config['log_sampling_percent']> configs;
    #   - based on the ultra simple percent-based (weight-based) algorithm that uses
    #     SecureRandom.rand method so the algorithm error is ~(0%..13%);
    #   - you can provide your own log sampler with bettter algorithm that should realize
    #     `sampling_happened?(percent) => boolean` interface
    #     (see `RedisQueuedLocks::Logging::Sampler` for example);
    # @param log_sample_this [Boolean]
    #   - marks the method that everything should be logged despite the enabled log sampling;
    #   - makes sense when log sampling is enabled;
    # @param instr_sampling_enabled [Boolean]
    #   - enables <instrumentaion sampling>: only the configured percent
    #     of RQL cases will be instrumented;
    #   - disabled by default;
    #   - works in tandem with <config['instr_sampling_percent']> and <config['instr_sampler']>;
    # @param instr_sampling_percent [Integer]
    #   - the percent of cases that should be instrumented;
    #   - take an effect when <config['instr_sampling_enabled']> is true;
    #   - works in tandem with <config['instr_sampling_enabled']>
    #     and <config['instr_sampler']> configs;
    # @param instr_sampler [#sampling_happened?,Module<RedisQueuedLocks::Instrument::Sampler>]
    #   - percent-based log sampler that decides should be RQL case instrumented or not;
    #   - works in tandem with <config['instr_sampling_enabled']> and
    #     <config['instr_sampling_percent']> configs;
    #   - based on the ultra simple percent-based (weight-based) algorithm that uses
    #     SecureRandom.rand method so the algorithm error is ~(0%..13%);
    #   - you can provide your own log sampler with bettter algorithm that should realize
    #     `sampling_happened?(percent) => boolean` interface
    #     (see `RedisQueuedLocks::Instrument::Sampler` for example);
    # @param instr_sample_this [Boolean]
    #   - marks the method that everything should be instrumneted
    #     despite the enabled instrumentation sampling;
    #   - makes sense when instrumentation sampling is enabled;
    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    #   - the tracer of the span of the operation with the data of its instrumentation event
    #     (`redis_queued_locks.release_locks_of_host`, see `RedisQueuedLocks::Tracing`);
    # @param trace_sampling_enabled [Boolean]
    #   - enables <trace sampling>: only the configured percent of RQL cases will be traced;
    # @param trace_sampling_percent [Integer]
    #   - the percent of cases that should be traced;
    # @param trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
    #   - the sampler that decides should be RQL case traced or not;
    # @param trace_sample_this [Boolean]
    #   - marks the method that everything should be traced despite the enabled trace sampling;
    # @param trace_attributes [Hash<String,Any>,NilClass]
    #   - custom attributes of the span of the operation (String keys);
    # @return [Hash<Symbol,Any>]
    #   Format: {
    #     ok: true,
    #     result: {
    #       rel_key_cnt: Integer,
    #       tch_queue_cnt: Integer,
    #       rel_time: Numeric
    #     }
    #   }
    #
    # @api private
    # @since 2.1.0
    # @version 2.2.0
    # rubocop:disable Metrics/MethodLength
    def release_locks_of_host(
      refused_host_id,
      redis,
      lock_scan_size,
      queue_scan_size,
      lock_index_enabled,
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
      if !refused_host_id.is_a?(::String) || refused_host_id.empty?
        raise(
          RedisQueuedLocks::ArgumentError,
          "`host_id` argument should be a non-empty String, got #{refused_host_id.inspect}."
        )
      end
      # NOTE: (arguments) the same ranges as the config keys: zero/negative sizes fail SCAN/ZSCAN
      #   (`COUNT 0`) and the batching (`each_slice(0)`);
      if !lock_scan_size.is_a?(::Integer) || lock_scan_size <= 0
        raise(
          RedisQueuedLocks::ArgumentError,
          "`:lock_scan_size` argument should be a positive Integer, got #{lock_scan_size.inspect}."
        )
      end
      if !queue_scan_size.is_a?(::Integer) || queue_scan_size <= 0
        raise(
          RedisQueuedLocks::ArgumentError,
          "`:queue_scan_size` argument should be a positive Integer, " \
          "got #{queue_scan_size.inspect}."
        )
      end

      # NOTE: (tracing) the custom attributes have String keys (the attributes of RQL: Symbols)
      RedisQueuedLocks::Tracing.validate_attributes!(trace_attributes)

      # NOTE: (tracing) the span of the whole operation (the data of its instrumentation event):
      #   started before the work, finished after the work (with the error that leaves it);
      trace_sampled = RedisQueuedLocks::Tracing.should_trace?(
        tracer, trace_sampling_enabled, trace_sample_this, trace_sampling_percent, trace_sampler
      )
      trace_span = run_non_critical do
        attributes = { hst_id: refused_host_id } #: Hash[Symbol | String, untyped]
        attributes.merge!(trace_attributes) if trace_attributes
        tracer.start_span('redis_queued_locks.release_locks_of_host', attributes)
      end if trace_sampled
      # @type var trace_error: ::Exception?
      trace_error = nil
      rel_start_time = clock_gettime
      # @type var rel_end_time: Integer
      begin
        # steep:ignore:start
        fully_release_locks_of_host(
          refused_host_id,
          redis,
          lock_scan_size,
          queue_scan_size,
          lock_index_enabled
        ) => { ok:, result: }
        # steep:ignore:end
        # NOTE: the time of the operation is the time of its work (the span is finished after it);
        rel_end_time = clock_gettime
      rescue ::StandardError, ::Timeout::ExitException => error
        trace_error = error
        raise
      ensure
        run_non_critical do
          finish_attributes =
            if result
              { rel_key_cnt: result[:rel_key_cnt], tch_queue_cnt: result[:tch_queue_cnt] }
            else
              RedisQueuedLocks::Tracing::NO_ATTRIBUTES
            end
          tracer.finish_span(trace_span, finish_attributes, trace_error)
        end if trace_span
      end

      # @type var ok: bool
      # @type var result: Hash[Symbol,Integer]

      time_at = Time.now.to_f
      rel_time = ((rel_end_time - rel_start_time) / 1_000.0).ceil(2)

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

      run_non_critical do
        logger.debug do
          "[redis_queued_locks.release_locks_of_host] " \
          "at => #{time_at} " \
          "hst_id => '#{refused_host_id}' " \
          "rel_time => #{rel_time} " \
          "rel_key_cnt => #{result[:rel_key_cnt]} " \
          "tch_queue_cnt => #{result[:tch_queue_cnt]}"
        end
      end if log_sampled

      run_non_critical do
        instrumenter.notify('redis_queued_locks.release_locks_of_host', {
          at: time_at,
          hst_id: refused_host_id,
          rel_time: rel_time,
          rel_key_cnt: result[:rel_key_cnt],
          tch_queue_cnt: result[:tch_queue_cnt],
          instrument: instrument
        })
      end if instr_sampled

      {
        ok: true,
        result: {
          rel_key_cnt: result[:rel_key_cnt],
          tch_queue_cnt: result[:tch_queue_cnt],
          rel_time: rel_time
        }
      }
    end
    # rubocop:enable Metrics/MethodLength

    private

    # Releases the locks and the lock requests of all acquirers of the passed host found
    # in one pass:
    #   - the disabled lock index: one SCAN pass over the RQL keys (`KEY_PATTERN`): the found keys
    #     are processed in batches (batches are collected across SCAN pages);
    #   - the enabled lock index: one ZSCAN pass over the lock index (`LOCK_INDEX_KEY`: lock names,
    #     the keyspace is never scanned): the keys of each batch of `lock_scan_size` lock names are
    #     derived from the lock names; the lock names stay in the lock index (other keys of the
    #     locks can exist);
    # Batches (two round trips per batch: the owners/members, then the removal):
    #   - write locks of the passed host (`lock_scan_size` locks per batch);
    #   - (RW) read locks of the host acquirers (`lock_scan_size` readers registries per batch);
    #   - requests of the host acquirers in the lock queues (`queue_scan_size` queues per batch);
    # The host of a read lock / a request is derived from its acquirer id
    # (`Resource.host_identifier_from_acquirer`).
    #
    # @param refused_host_id [String]
    # @param redis [RedisClient]
    # @param lock_scan_size [Integer]
    #   SCAN count and the batch size of locks (the disabled lock index) or ZSCAN count and
    #   the batch size of locks (lock names, the enabled lock index).
    # @param queue_scan_size [Integer] The batch size of lock queues.
    # @param lock_index_enabled [Boolean]
    # @return [Hash<Symbol,Boolean|Hash<Symbol,Integer>>]
    #   - Example: { ok: true, result: { rel_key_cnt: 12345, tch_queue_cnt: 321 } }
    #
    # @api private
    # @since 2.1.0
    # rubocop:disable Metrics/MethodLength
    def fully_release_locks_of_host(
      refused_host_id,
      redis,
      lock_scan_size,
      queue_scan_size,
      lock_index_enabled
    )
      rel_key_cnt = 0
      tch_queue_cnt = 0

      redis.with do |rconn|
        # @type var lock_keys: Array[String]
        lock_keys = []
        # @type var lock_readers_keys: Array[String]
        lock_readers_keys = []
        # @type var lock_queues: Array[String]
        lock_queues = []

        if lock_index_enabled
          # NOTE: (lock index) the keys of each batch of lock names are derived from the lock names
          each_lock_name_batch(rconn, lock_scan_size) do |lock_names|
            lock_names.each do |lock_name|
              lock_keys << RedisQueuedLocks::Resource.prepare_lock_key(lock_name)
              lock_readers_keys << RedisQueuedLocks::Resource.prepare_lock_readers(lock_name)
              lock_queues << RedisQueuedLocks::Resource.prepare_lock_queue(lock_name)
              lock_queues << RedisQueuedLocks::Resource.prepare_read_lock_queue(lock_name)
            end

            # Step A: drop write locks of the passed host
            rel_key_cnt += release_refused_locks(rconn, lock_keys, refused_host_id)
            # Step A (RW): drop read locks of the host acquirers
            rel_key_cnt += release_refused_read_locks(rconn, lock_readers_keys, refused_host_id)
            # Step B: drop requests of the host acquirers from lock queues (write and read)
            lock_queues.each_slice(queue_scan_size) do |lock_queues_batch|
              tch_queue_cnt += dequeue_refused_requests(rconn, lock_queues_batch, refused_host_id)
            end

            lock_keys.clear
            lock_readers_keys.clear
            lock_queues.clear
          end
        else
          # NOTE: (keyspace) the found keys are collected into batches by their key families
          rconn.scan(
            'MATCH',
            RedisQueuedLocks::Resource::KEY_PATTERN,
            count: lock_scan_size
          ) do |key|
            case RedisQueuedLocks::Resource.lock_key_family(key)
            when :lock
              # Step A: drop write locks of the passed host
              lock_keys << key
              next if lock_keys.size < lock_scan_size

              rel_key_cnt += release_refused_locks(rconn, lock_keys, refused_host_id)
              lock_keys.clear
            when :lock_readers
              # Step A (RW): drop read locks of the host acquirers
              lock_readers_keys << key
              next if lock_readers_keys.size < lock_scan_size

              rel_key_cnt += release_refused_read_locks(rconn, lock_readers_keys, refused_host_id)
              lock_readers_keys.clear
            when :lock_queue, :read_lock_queue
              # Step B: drop requests of the host acquirers from lock queues (write and read)
              lock_queues << key
              next if lock_queues.size < queue_scan_size

              tch_queue_cnt += dequeue_refused_requests(rconn, lock_queues, refused_host_id)
              lock_queues.clear
            end
          end

          unless lock_keys.empty?
            rel_key_cnt += release_refused_locks(rconn, lock_keys, refused_host_id)
          end
          unless lock_readers_keys.empty?
            rel_key_cnt += release_refused_read_locks(rconn, lock_readers_keys, refused_host_id)
          end
          unless lock_queues.empty?
            tch_queue_cnt += dequeue_refused_requests(rconn, lock_queues, refused_host_id)
          end
        end
      end

      { ok: true, result: { rel_key_cnt:, tch_queue_cnt: } }
    end
    # rubocop:enable Metrics/MethodLength

    # Drops the write locks of the passed host from the given batch of write locks
    # (two round trips: lock hosts, then one `DEL` of the refused locks).
    #
    # @param redis_client [RedisClient]
    # @param lock_keys [Array<String>]
    # @param refused_host_id [String]
    # @return [Integer] The number of the refused locks.
    #
    # @api private
    # @since 2.1.0
    def release_refused_locks(redis_client, lock_keys, refused_host_id)
      # NOTE: (pipeline layout) one reply (the lock host) per lock in the batch order
      # @type var lock_hosts: Array[String?]
      lock_hosts = redis_client.pipelined do |pipeline|
        lock_keys.each { |lock_key| pipeline.call('HGET', lock_key, 'hst_id') }
      end

      # @type var refused_locks: Array[String]
      refused_locks = []
      lock_keys.each_with_index do |lock_key, index|
        refused_locks << lock_key if lock_hosts[index] == refused_host_id
      end
      return 0 if refused_locks.empty?

      redis_client.call('DEL', *refused_locks)
      refused_locks.size
    end

    # (RW) Drops the read locks of the host acquirers from the given batch of readers registries
    # (two round trips: registry members, then `ZREM` of the host readers + `DEL` of their read
    # lock data for each registry with such readers).
    #
    # NOTE: duplicates the member filtering of `FlushZombies.flush_zombie_read_locks` on purpose
    #   (operation modules don't depend on the swarm internals);
    #
    # @param redis_client [RedisClient]
    # @param lock_readers_keys [Array<String>]
    # @param refused_host_id [String]
    # @return [Integer] The number of the dropped read locks.
    #
    # @api private
    # @since 2.1.0
    def release_refused_read_locks(redis_client, lock_readers_keys, refused_host_id)
      # NOTE: (pipeline layout) one reply (read lock acquirers) per registry in the batch order
      # @type var read_lock_acquirers: Array[Array[String]]
      read_lock_acquirers = redis_client.pipelined do |pipeline|
        lock_readers_keys.each do |lock_readers_key|
          pipeline.call('ZRANGE', lock_readers_key, '0', '-1')
        end
      end

      # @type var refused_readers_batch: Array[[String, Array[String]]]
      refused_readers_batch = []
      lock_readers_keys.each_with_index do |lock_readers_key, index|
        refused_readers = select_host_acquirers(read_lock_acquirers[index], refused_host_id)
        refused_readers_batch << [lock_readers_key, refused_readers] unless refused_readers.empty?
      end
      return 0 if refused_readers_batch.empty?

      redis_client.pipelined do |pipeline|
        refused_readers_batch.each do |(lock_readers_key, refused_readers)|
          pipeline.call('ZREM', lock_readers_key, *refused_readers)
          lock_name = RedisQueuedLocks::Resource.lock_name_from_readers(lock_readers_key)
          pipeline.call(
            'DEL',
            *refused_readers.map do |acquirer_id|
              RedisQueuedLocks::Resource.prepare_read_lock_key(lock_name, acquirer_id)
            end
          )
        end
      end

      refused_readers_batch.sum { |(_lock_readers_key, refused_readers)| refused_readers.size }
    end

    # Drops the requests of the host acquirers from the given batch of lock queues (write and read)
    # in two round trips: queued acquirers, then one `ZREM` of the host requests per queue.
    #
    # NOTE: duplicates the member filtering of `FlushZombies.flush_zombie_requests` on purpose
    #   (operation modules don't depend on the swarm internals);
    #
    # @param redis_client [RedisClient]
    # @param lock_queues [Array<String>]
    # @param refused_host_id [String]
    # @return [Integer] The number of the touched lock queues.
    #
    # @api private
    # @since 2.1.0
    def dequeue_refused_requests(redis_client, lock_queues, refused_host_id)
      # NOTE: (pipeline layout) one reply (queued acquirers) per queue in the batch order
      # @type var queued_acquirers: Array[Array[String]]
      queued_acquirers = redis_client.pipelined do |pipeline|
        lock_queues.each { |lock_queue| pipeline.call('ZRANGE', lock_queue, '0', '-1') }
      end

      # @type var refused_requests_batch: Array[[String, Array[String]]]
      refused_requests_batch = []
      lock_queues.each_with_index do |lock_queue, index|
        refused_requests = select_host_acquirers(queued_acquirers[index], refused_host_id)
        refused_requests_batch << [lock_queue, refused_requests] unless refused_requests.empty?
      end
      return 0 if refused_requests_batch.empty?

      redis_client.pipelined do |pipeline|
        refused_requests_batch.each do |(lock_queue, refused_requests)|
          pipeline.call('ZREM', lock_queue, *refused_requests)
        end
      end

      refused_requests_batch.size
    end

    # Selects the acquirer ids that belong to the passed host.
    #
    # NOTE: (manual writes) a member that is not an acquirer id has no host (`nil`): it never
    #   belongs to the host (it stays in the registry/queue, both lookup modes);
    #
    # @param acquirer_ids [Array<String>] Readers registry or lock queue members.
    # @param refused_host_id [String]
    # @return [Array<String>]
    #
    # @api private
    # @since 2.1.0
    def select_host_acquirers(acquirer_ids, refused_host_id)
      acquirer_ids.select do |acquirer_id|
        RedisQueuedLocks::Resource.host_identifier_from_acquirer(acquirer_id) == refused_host_id
      end
    end

    # Iterates over the lock names of the lock index (one ZSCAN pass) in batches of `scan_size`
    # lock names (batches are collected across ZSCAN pages). Expired lock names (not dropped from
    # the index yet) are skipped: all their keys are expired (`+inf` names, keys without TTL, never
    # expire: see `RedisQueuedLocks::Resource.lock_index_score_expired?`).
    #
    # NOTE: each operation module iterates over the lock index by itself (duplicated on purpose:
    #   operation modules are independent of each other, see `Locks.each_lock_name_batch`);
    #
    # @param redis_client [RedisClient]
    # @param scan_size [Integer] ZSCAN count and the number of lock names in one batch.
    # @yield [lock_names]
    # @yieldparam lock_names [Array<String>] The batch of lock names (reused between batches).
    # @return [void]
    #
    # @api private
    # @since 2.1.0
    def each_lock_name_batch(redis_client, scan_size)
      lock_index_time = RedisQueuedLocks::Resource.lock_index_time
      # @type var lock_names: Array[String]
      lock_names = []

      redis_client.zscan(
        RedisQueuedLocks::Resource::LOCK_INDEX_KEY, count: scan_size
      ) do |lock_name, lock_index_score|
        next if RedisQueuedLocks::Resource.lock_index_score_expired?(
          lock_index_score, lock_index_time
        )

        lock_names << lock_name
        next if lock_names.size < scan_size

        yield(lock_names)
        lock_names.clear
      end

      yield(lock_names) unless lock_names.empty?
    end
  end
  # rubocop:enable Metrics/ClassLength
end
# rubocop:enable Metrics/ModuleLength
