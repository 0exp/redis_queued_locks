# frozen_string_literal: true

# @api private
# @since 1.0.0
# @version 2.2.0
# rubocop:disable Metrics/ModuleLength
module RedisQueuedLocks::Acquirer::QueueInfo
  # @since 2.2.0
  extend RedisQueuedLocks::Utilities

  # rubocop:disable Metrics/ClassLength
  class << self
    # Returns an information about the required lock queue by the lock name. The result
    # represnts the ordered lock request queue that is ordered by score (Redis sets) and shows
    # lock acquirers and their position in queue. The write lock queue is empty when only
    # the queue of read lock requests exists.
    #
    # @param redis_client [RedisClient]
    # @param lock_name [String]
    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    #   - the tracer of the span of the query (`redis_queued_locks.queue_info`, see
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
    # @return [Hash<String,String|Array<Hash<String,String|Numeric|NilClass>>,NilClass]
    #   - `nil` is returned when lock queues (write and read) do not exist;
    #   - result format: {
    #     "lock_queue" => "rql:lock_queue:your_lock_name", # lock queue key in redis,
    #     "queue" => [
    #       {
    #         "acq_id" => "rql:acq:123/456/789/987/id",
    #         "hst_id" => "rql:hst:123/456/987/id",
    #         "score" => 123.456,
    #         "rw_mode" => "write",
    #         "priority" => 0
    #       },
    #       ...
    #     ] # ordered set (by score) with information about an acquirer, its host (derived from
    #       # the acquirer id: `nil` for a member that is not an acquirer id, see
    #       # `RedisQueuedLocks::Resource.host_identifier_from_acquirer`), their position in queue
    #       # (the enqueue time shifted by the priority band: see
    #       # `RedisQueuedLocks::Resource::LOCK_PRIORITY_BAND`), the requested lock mode and
    #       # the lock request priority (decoded from the position)
    #     <additional keys when the queue of read lock requests exists>:
    #     "read_lock_queue" => "rql:lock_read_queue:your_lock_name", # read lock queue key in redis
    #     "read_queue" => [
    #       {
    #         "acq_id" => "rql:acq:123/456/789/987/id",
    #         "hst_id" => "rql:hst:123/456/987/id",
    #         "score" => 123.456,
    #         "rw_mode" => "read",
    #         "priority" => 0
    #       },
    #       ...
    #     ] # read lock requests (positions are comparable with the write lock request positions)
    #   }
    #
    # @api private
    # @since 1.0.0
    # @version 2.2.0
    # rubocop:disable Metrics/MethodLength
    def queue_info(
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
      return fully_queue_info(redis_client, lock_name) unless trace_sampled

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
        tracer.start_span('redis_queued_locks.queue_info', attributes)
      end
      # @type var trace_error: ::Exception?
      trace_error = nil
      # @type var queue_data: RedisQueuedLocks::Acquirer::QueueInfo::queueInfo?
      queue_data = nil
      query_completed = false
      begin
        queue_data = fully_queue_info(redis_client, lock_name)
        query_completed = true
      rescue ::StandardError, ::Timeout::ExitException => error
        trace_error = error
        raise
      ensure
        run_non_critical do
          finish_attributes =
            if query_completed
              { found: queue_data != nil, req_cnt: requests_count(queue_data) }
            else
              RedisQueuedLocks::Tracing::NO_ATTRIBUTES
            end
          tracer.finish_span(trace_span, finish_attributes, trace_error)
        end if trace_span
      end
      queue_data
    end
    # rubocop:enable Metrics/MethodLength

    # The work of `queue_info` without the tracing.
    #
    # NOTE: not private: the details of the acquirement timeout error
    #   (`AcquireLock::WithAcqTimeout`) are not a user's query (they are never traced);
    #
    # @param redis_client [RedisClient]
    # @param lock_name [String]
    # @return [Hash<String,Any>,NilClass] See `queue_info`.
    #
    # @api private
    # @since 2.2.0
    # rubocop:disable Metrics/MethodLength
    def fully_queue_info(redis_client, lock_name)
      lock_key_queue = RedisQueuedLocks::Resource.prepare_lock_queue(lock_name)
      read_lock_key_queue = RedisQueuedLocks::Resource.prepare_read_lock_queue(lock_name)

      # NOTE:
      #   redis deletes empty sorted sets, so an empty ZRANGE result means that the queue
      #   does not exist (no need for EXISTS checks);
      result = redis_client.pipelined do |pipeline|
        pipeline.call('ZRANGE', lock_key_queue, '0', '-1', 'WITHSCORES')
        pipeline.call('ZRANGE', read_lock_key_queue, '0', '-1', 'WITHSCORES')
      end

      # @type var result: [Array[[String,Integer|Float]],Array[[String,Integer|Float]]]
      zrange_cmd_res = result[0]
      read_zrange_cmd_res = result[1]

      if !zrange_cmd_res.empty? || !read_zrange_cmd_res.empty?
        # NOTE: queue existed during the piepline invocation
        # @type var queue_info: RedisQueuedLocks::Acquirer::QueueInfo::queueInfo
        queue_info = {
          'lock_queue' => lock_key_queue,
          'queue' => zrange_cmd_res.map do |val|
            {
              'acq_id' => val[0],
              'hst_id' => RedisQueuedLocks::Resource.host_identifier_from_acquirer(val[0]),
              'score' => val[1],
              'rw_mode' => 'write',
              'priority' => RedisQueuedLocks::Resource.lock_request_priority(val[1])
            }
          end
        }
        # NOTE: (RW) the queue of read lock requests
        unless read_zrange_cmd_res.empty?
          queue_info['read_lock_queue'] = read_lock_key_queue
          queue_info['read_queue'] = read_zrange_cmd_res.map do |val|
            {
              'acq_id' => val[0],
              'hst_id' => RedisQueuedLocks::Resource.host_identifier_from_acquirer(val[0]),
              'score' => val[1],
              'rw_mode' => 'read',
              'priority' => RedisQueuedLocks::Resource.lock_request_priority(val[1])
            }
          end
        end
        queue_info
      else
        # NOTE: queue did not exist during the pipeline invocation
        nil
      end
    end
    # rubocop:enable Metrics/MethodLength

    private

    # @param queue_data [Hash<String,Any>,NilClass] See `queue_info`.
    # @return [Integer] The number of the write and read lock requests.
    #
    # @api private
    # @since 2.2.0
    def requests_count(queue_data)
      return 0 unless queue_data

      read_requests = queue_data['read_queue']
      queue_data['queue'].size + (read_requests ? read_requests.size : 0)
    end
  end
  # rubocop:enable Metrics/ClassLength
end
# rubocop:enable Metrics/ModuleLength
