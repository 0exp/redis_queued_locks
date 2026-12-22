# frozen_string_literal: true

# @api private
# @since 1.18.0
# @version 2.2.0
# rubocop:disable Metrics/ModuleLength
module RedisQueuedLocks::Acquirer::ReleaseReadLock
  # @since 1.18.0
  extend RedisQueuedLocks::Utilities

  # rubocop:disable Metrics/ClassLength
  class << self
    # Release the read lock of the concrete acquirer (other read locks, the write lock and
    # lock requests are not affected): drop the acquirer from the readers registry and drop
    # its read lock data.
    #
    # @param redis [RedisClient]
    #   Redis connection client.
    # @param lock_name [String]
    #   The lock name whose read lock should be released.
    # @param acquirer_id [String]
    #   The read lock acquirer.
    # @param logger [::Logger,#debug]
    #   - Logger object used from `configuration` layer (see config['logger']);
    #   - See RedisQueuedLocks::Logging::VoidLogger for example;
    # @param instrumenter [#notify]
    #   See RedisQueuedLocks::Instrument::ActiveSupport for example.
    # @param instrument [NilClass,Any]
    #   - Custom instrumentation data wich will be passed to the instrumenter's payload
    #     with :instrument key;
    # @param log_sampling_enabled [Boolean]
    # @param log_sampling_percent [Integer]
    # @param log_sampler [#sampling_happened?,Module<RedisQueuedLocks::Logging::Sampler>]
    # @param log_sample_this [Boolean]
    # @param instr_sampling_enabled [Boolean]
    #   - enables <instrumentaion sampling>: only the configured percent
    #     of RQL cases will be instrumented;
    # @param instr_sampling_percent [Integer]
    #   - the percent of cases that should be instrumented;
    # @param instr_sampler [#sampling_happened?,Module<RedisQueuedLocks::Instrument::Sampler>]
    #   - percent-based sampler that decides should be RQL case instrumented or not;
    # @param instr_sample_this [Boolean]
    #   - marks the method that everything should be instrumneted
    #     despite the enabled instrumentation sampling;
    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    #   - the tracer of the span of the operation with the data of its instrumentation event
    #     (`redis_queued_locks.explicit_read_lock_release`, see `RedisQueuedLocks::Tracing`);
    # @param trace_sampling_enabled [Boolean]
    #   - enables <trace sampling>: only the configured percent of RQL cases will be traced;
    # @param trace_sampling_percent [Integer]
    #   - the percent of cases that should be traced;
    # @param trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
    #   - the sampler that decides should be RQL case traced or not;
    # @param trace_sample_this [Boolean]
    #   - marks the method that everything should be traced despite the enabled trace sampling;
    # @param trace_lock_names [Symbol]
    #   - the lock keys in the span attributes: `:plain`, `:digest` or `:hidden`
    #     (see `RedisQueuedLocks::Tracing.lock_key_attribute`);
    # @param trace_lock_key_digest_length [Integer]
    #   - the length of the lock key digest (`trace_lock_names: :digest`), client-wide:
    #     `config['trace_lock_key_digest_length']`;
    # @param trace_attributes [Hash<String,Any>,NilClass]
    #   - custom attributes of the span of the operation (String keys);
    # @return [Hash<Symbol,Boolean<Hash<Symbol,Numeric|String|Symbol>>]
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
    # @api private
    # @since 1.18.0
    # @version 2.2.0
    # rubocop:disable Metrics/MethodLength
    def release_read_lock(
      redis,
      lock_name,
      acquirer_id,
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
      trace_lock_key_digest_length,
      trace_attributes
    )
      lock_key = RedisQueuedLocks::Resource.prepare_lock_key(lock_name)
      lock_readers_key = RedisQueuedLocks::Resource.prepare_lock_readers(lock_name)
      read_lock_key = RedisQueuedLocks::Resource.prepare_read_lock_key(lock_name, acquirer_id)

      # NOTE: (tracing) the custom attributes have String keys (the attributes of RQL: Symbols)
      RedisQueuedLocks::Tracing.validate_lock_names!(trace_lock_names)
      RedisQueuedLocks::Tracing.validate_attributes!(trace_attributes)

      # NOTE: (tracing) the span of the whole operation (the data of its instrumentation event):
      #   started before the work, finished after the work (with the error that leaves it);
      trace_sampled = RedisQueuedLocks::Tracing.should_trace?(
        tracer, trace_sampling_enabled, trace_sample_this, trace_sampling_percent, trace_sampler
      )
      trace_span = run_non_critical do
        attributes = {
          lock_key: RedisQueuedLocks::Tracing.lock_key_attribute(
            lock_key, trace_lock_names, trace_lock_key_digest_length
          ),
          acq_id: acquirer_id
        } #: Hash[Symbol | String, untyped]
        attributes.merge!(trace_attributes) if trace_attributes
        tracer.start_span('redis_queued_locks.explicit_read_lock_release', attributes)
      end if trace_sampled
      # @type var trace_error: ::Exception?
      trace_error = nil
      rel_start_time = clock_gettime
      # @type var rel_end_time: Integer
      begin
        # steep:ignore:start
        fully_release_read_lock(
          redis, lock_readers_key, read_lock_key, acquirer_id
        ) => { ok:, result: }
        # steep:ignore:end
        # NOTE: the time of the operation is the time of its work (the span is finished after it);
        rel_end_time = clock_gettime
      rescue ::StandardError, ::Timeout::ExitException => error
        trace_error = error
        raise
      ensure
        run_non_critical do
          tracer.finish_span(
            trace_span,
            result ? { lock_res: result[:lock] } : RedisQueuedLocks::Tracing::NO_ATTRIBUTES,
            trace_error
          )
        end if trace_span
      end

      # @type var ok: bool
      # @type var result: Hash[Symbol,Symbol]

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
          "[redis_queued_locks.explicit_read_lock_release] " \
          "lock_key => '#{lock_key}' " \
          "acq_id => '#{acquirer_id}' " \
          "lock_res => '#{result[:lock]}' " \
          "rel_time => #{rel_time} " \
          "at => #{time_at}"
        end
      end if log_sampled

      run_non_critical do
        instrumenter.notify('redis_queued_locks.explicit_read_lock_release', {
          lock_key: lock_key,
          acq_id: acquirer_id,
          lock_res: result[:lock],
          rel_time: rel_time,
          at: time_at,
          instrument: instrument
        })
      end if instr_sampled

      {
        ok: true,
        result: {
          rel_time: rel_time,
          rel_key: lock_key,
          rel_acq_id: acquirer_id,
          lock_res: result[:lock]
        }
      }
    end
    # rubocop:enable Metrics/MethodLength

    private

    # @param redis [RedisClient]
    # @param lock_readers_key [String]
    # @param read_lock_key [String]
    # @param acquirer_id [String]
    # @return [Hash<Symbol,Boolean|Hash<Symbol,Symbol>>]
    #   Format: { ok: true, result: { lock: :released/:nothing_to_release } }
    #
    # @api private
    # @since 1.18.0
    def fully_release_read_lock(redis, lock_readers_key, read_lock_key, acquirer_id)
      # @type var result: [Integer,Integer]
      result = redis.with do |rconn|
        rconn.multi do |transact|
          transact.call('ZREM', lock_readers_key, acquirer_id)
          transact.call('DEL', read_lock_key)
        end
      end

      { ok: true, result: { lock: (result[0] != 0) ? :released : :nothing_to_release } }
    end
  end
  # rubocop:enable Metrics/ClassLength
end
# rubocop:enable Metrics/ModuleLength
