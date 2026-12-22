# frozen_string_literal: true

# @api private
# @since 1.0.0
# @version 2.2.0
module RedisQueuedLocks::Acquirer::IsQueued
  # @since 2.2.0
  extend RedisQueuedLocks::Utilities

  class << self
    # @param redis_client [RedisClient]
    # @param lock_name [String]
    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    #   - the tracer of the span of the query (`redis_queued_locks.is_queued`, see
    #     `RedisQueuedLocks::Tracing`);
    # @param trace_info_queries [Boolean]
    #   - the info queries are traced (`false`: no span, no sampling decision);
    # @param trace_sampling_enabled [Boolean]
    #   - enables <trace sampling>: only the configured percent of RQL cases will be traced;
    # @param trace_sampling_percent [Integer]
    #   - the percent of cases that should be traced;
    # @param trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
    #   - the sampler that decides should be RQL case traced or not;
    # @param trace_sample_this [Boolean]
    #   - marks the method that everything should be traced despite the enabled trace sampling
    #     (the traced info queries only: `trace_info_queries`);
    # @param trace_lock_names [Symbol]
    #   - the lock keys in the span attributes: `:plain`, `:digest` or `:hidden`
    #     (see `RedisQueuedLocks::Tracing.lock_key_attribute`);
    # @param trace_lock_key_digest_length [Integer]
    #   - the length of the lock key digest (`trace_lock_names: :digest`), client-wide:
    #     `config['trace_lock_key_digest_length']`;
    # @param trace_attributes [Hash<String,Any>,NilClass]
    #   - custom attributes of the span of the query (String keys);
    # @return [Boolean] Are there any write or read lock requests.
    #
    # @api private
    # @since 1.0.0
    # @version 2.2.0
    # rubocop:disable Metrics/MethodLength
    def queued?(
      redis_client,
      lock_name,
      tracer,
      trace_info_queries,
      trace_sampling_enabled,
      trace_sampling_percent,
      trace_sampler,
      trace_sample_this,
      trace_lock_names,
      trace_lock_key_digest_length,
      trace_attributes
    )
      # NOTE: (tracing) the custom attributes have String keys (the attributes of RQL: Symbols)
      RedisQueuedLocks::Tracing.validate_lock_names!(trace_lock_names)
      RedisQueuedLocks::Tracing.validate_attributes!(trace_attributes)

      # NOTE: (tracing) opt-in (`trace_info_queries`): no sampling decision when it is disabled
      trace_sampled = trace_info_queries && RedisQueuedLocks::Tracing.should_trace?(
        tracer, trace_sampling_enabled, trace_sample_this, trace_sampling_percent, trace_sampler
      )
      return fully_queued?(redis_client, lock_name) unless trace_sampled

      # NOTE: (tracing) the span of the whole query: started before the work, finished after the
      #   work (with the error that leaves it);
      trace_span = run_non_critical do
        attributes = {
          lock_key: RedisQueuedLocks::Tracing.lock_key_attribute(
            RedisQueuedLocks::Resource.prepare_lock_key(lock_name),
            trace_lock_names,
            trace_lock_key_digest_length
          ),
          lock_key_queue: RedisQueuedLocks::Tracing.lock_key_attribute(
            RedisQueuedLocks::Resource.prepare_lock_queue(lock_name),
            trace_lock_names,
            trace_lock_key_digest_length
          )
        } #: Hash[Symbol | String, untyped]
        attributes.merge!(trace_attributes) if trace_attributes
        tracer.start_span('redis_queued_locks.is_queued', attributes)
      end
      # @type var trace_error: ::Exception?
      trace_error = nil
      # @type var queued: bool
      begin
        queued = fully_queued?(redis_client, lock_name)
      rescue ::StandardError, ::Timeout::ExitException => error
        trace_error = error
        raise
      ensure
        run_non_critical do
          finish_attributes =
            if queued != nil
              { queued: }
            else
              RedisQueuedLocks::Tracing::NO_ATTRIBUTES
            end
          tracer.finish_span(trace_span, finish_attributes, trace_error)
        end if trace_span
      end
      queued
    end
    # rubocop:enable Metrics/MethodLength

    private

    # The work of `queued?`.
    #
    # @param redis_client [RedisClient]
    # @param lock_name [String]
    # @return [Boolean] Are there any write or read lock requests.
    #
    # @api private
    # @since 2.2.0
    def fully_queued?(redis_client, lock_name)
      lock_key_queue = RedisQueuedLocks::Resource.prepare_lock_queue(lock_name)
      read_lock_key_queue = RedisQueuedLocks::Resource.prepare_read_lock_queue(lock_name)
      # NOTE: EXISTS returns the number of existing keys
      redis_client.call('EXISTS', lock_key_queue, read_lock_key_queue) > 0
    end
  end
end
