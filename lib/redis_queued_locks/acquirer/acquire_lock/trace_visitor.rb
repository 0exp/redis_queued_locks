# frozen_string_literal: true

# The spans and the span events of the lock acquirement (see README "Tracing"):
#   - `redis_queued_locks.lock` (the whole `lock` invocation) =>
#     - `redis_queued_locks.lock.acquire` (the obtaining) =>
#       - `redis_queued_locks.lock.try` (each attempt, `trace_lock_try` only);
#       - `redis_queued_locks.lock.dequeue` (the cleanup of the failed acquirement);
#     - `redis_queued_locks.lock.hold` and `redis_queued_locks.lock.release` (see `YieldExpire`);
#
# The started span is passed down instead of the sampling decision: `nil` means "not traced" (the
# operation is not sampled or the tracer has failed to start the span), so the children of a span
# that is not started are not started too. A span is finished with the error that leaves it
# (`StandardError` or `Timeout::ExitException` of the outer logic, `nil` otherwise).
#
# @api private
# @since 2.2.0
# rubocop:disable Metrics/ModuleLength
module RedisQueuedLocks::Acquirer::AcquireLock::TraceVisitor
  # rubocop:disable Metrics/ClassLength
  class << self
    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param trace_sampled [Boolean]
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param rw_mode [Symbol] The requested mode.
    # @param priority [Integer] The lock request priority.
    # @param ttl [Integer]
    # @param queue_ttl [Integer]
    # @param timeout [Integer,NilClass]
    # @param retry_count [Integer,NilClass]
    # @param fail_fast [Boolean]
    # @param access_strategy [Symbol]
    # @param conflict_strategy [Symbol]
    # @param timed [Boolean]
    # @param auto_extend [Boolean]
    # @param acq_id [String]
    # @param hst_id [String]
    # @param lock_index_enabled [Boolean]
    # @param trace_attributes [Hash<String,Any>,NilClass] The custom attributes of the span.
    # @return [Any,NilClass] The span of the tracer (`nil`: not started).
    #
    # @api private
    # @since 2.2.0
    def start_lock(
      tracer,
      trace_sampled,
      lock_key,
      rw_mode,
      priority,
      ttl,
      queue_ttl,
      timeout,
      retry_count,
      fail_fast,
      access_strategy,
      conflict_strategy,
      timed,
      auto_extend,
      acq_id,
      hst_id,
      lock_index_enabled,
      trace_attributes
    )
      return nil unless trace_sampled
      attributes = {
        lock_key:, rw_mode:, priority:, ttl:, queue_ttl:, timeout:, retry_count:, fail_fast:,
        access_strategy:, conflict_strategy:, timed:, auto_extend:, acq_id:, hst_id:,
        lock_index_enabled:
      } #: Hash[Symbol | String, untyped]
      attributes.merge!(trace_attributes) if trace_attributes
      tracer.start_span('redis_queued_locks.lock', attributes) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass]
    # @param acquired [Boolean]
    # @param result [Hash<Symbol,Any>,Symbol,NilClass]
    #   The result of the acquirement (`acq_process[:result]`): the data of the obtained lock or the
    #   failure result. Reported: the process of the obtained lock (`:lock_obtaining`,
    #   `:conflict_work_through`, `:extendable_conflict_work_through`) or the failure result (`nil`
    #   when the acquirement is broken by an error that is not an error of the acquirement: the
    #   result of the last attempt says nothing then).
    # @param tries [Integer]
    # @param acq_time [Numeric,NilClass] In milliseconds.
    # @param hold_time [Numeric,NilClass] In milliseconds.
    # @param error [Exception,NilClass]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def finish_lock(tracer, span, acquired, result, tries, acq_time, hold_time, error)
      return unless span
      reported_result =
        if result.is_a?(::Hash) # NOTE: the data of the obtained lock
          result[:process]
        elsif error == nil || error.is_a?(RedisQueuedLocks::Error)
          result
        end
      tracer.finish_span(span, {
        acquired:, result: reported_result, tries:, acq_time:, hold_time:
      }, error) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param lock_span [Any,NilClass]
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param rw_mode [Symbol]
    # @param priority [Integer]
    # @return [Any,NilClass] The span of the tracer (`nil`: not started).
    #
    # @api private
    # @since 2.2.0
    def start_lock_acquirement(tracer, lock_span, lock_key, rw_mode, priority)
      return nil unless lock_span
      tracer.start_span('redis_queued_locks.lock.acquire', {
        lock_key:, rw_mode:, priority:
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass]
    # @param acquired [Boolean]
    # @param result [Hash<Symbol,Any>,Symbol,NilClass] See `finish_lock`.
    # @param should_try [Boolean]
    #   The acquirement is not completed (`acq_process[:should_try]`): it is interrupted by the
    #   acquirement timeout or by an error.
    # @param tries [Integer]
    # @param error [Exception,NilClass]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def finish_lock_acquirement(tracer, span, acquired, result, should_try, tries, error)
      return unless span
      reported_result =
        if result.is_a?(::Hash) # NOTE: the data of the obtained lock
          result[:process]
        elsif !should_try
          result
        elsif error == nil || error.is_a?(RedisQueuedLocks::LockAcquirementTimeoutError)
          :timeout_reached
        end
      tracer.finish_span(span, { acquired:, result: reported_result, tries: }, error) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param acq_span [Any,NilClass]
    # @param trace_lock_try [Boolean]
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param tries [Integer] The failed attempts (`acq_process[:tries]`).
    # @param reentrant_retries [Integer]
    #   The repeated reentrant attempts (`acq_process[:reentrant_retries]`): the number of the
    #   attempt is `tries + reentrant_retries + 1`.
    # @return [Any,NilClass] The span of the tracer (`nil`: not started).
    #
    # @api private
    # @since 2.2.0
    def start_lock_try(tracer, acq_span, trace_lock_try, lock_key, tries, reentrant_retries)
      return nil unless acq_span && trace_lock_try
      tracer.start_span('redis_queued_locks.lock.try', {
        lock_key:, try_number: tries + reentrant_retries + 1, retry_attempt: tries > 0
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass]
    # @param result [Hash<Symbol,Any>,Symbol,NilClass]
    #   The result of the attempt: the data of the obtained lock (its process is reported) or the
    #   failure result, `nil`: the attempt is interrupted (by the acquirement timeout: reported as
    #   `:interrupted`) or broken by the error.
    # @param error [Exception,NilClass]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def finish_lock_try(tracer, span, result, error)
      return unless span
      reported_result =
        case result
        when ::Hash then result[:process]
        when nil then error ? nil : :interrupted
        else result
        end
      tracer.finish_span(span, { result: reported_result }, error) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the acquirement.
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param priority [Integer]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def dead_score_reached__reset_acquirer_position(tracer, span, lock_key, priority)
      return unless span
      tracer.add_event(span, 'dead_score_reached__reset_acquirer_position', {
        lock_key:, priority:
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the acquirement.
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param tries [Integer] See `start_lock_try`.
    # @param reentrant_retries [Integer] See `start_lock_try`.
    # @param result [Symbol] The failure result of the attempt (the obstacle).
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def lock_try_failed(tracer, span, lock_key, tries, reentrant_retries, result)
      return unless span
      tracer.add_event(span, 'lock_try_failed', {
        lock_key:, try_number: tries + reentrant_retries + 1, result:
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the acquirement.
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param reentrant_retries [Integer]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def reentrant_lock_is_changed(tracer, span, lock_key, reentrant_retries)
      return unless span
      tracer.add_event(span, 'reentrant_lock_is_changed', {
        lock_key:, reentrant_retries:
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the acquirement.
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param timeout [Integer,NilClass] In seconds.
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def lock_acquirement_timeout(tracer, span, lock_key, timeout)
      return unless span
      tracer.add_event(span, 'lock_acquirement_timeout', { lock_key:, timeout: }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param acq_span [Any,NilClass]
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param rw_mode [Symbol]
    # @param unconfirmed_lock [Boolean]
    #   The lock of an interrupted obtaining transaction is released too (see
    #   `DequeueFromLockQueue#release_unconfirmed_lock`).
    # @return [Any,NilClass] The span of the tracer (`nil`: not started).
    #
    # @api private
    # @since 2.2.0
    def start_lock_dequeue(tracer, acq_span, lock_key, rw_mode, unconfirmed_lock)
      return nil unless acq_span
      tracer.start_span('redis_queued_locks.lock.dequeue', {
        lock_key:, rw_mode:, unconfirmed_lock:
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass]
    # @param error [Exception,NilClass]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def finish_lock_dequeue(tracer, span, error)
      return unless span
      tracer.finish_span(span, RedisQueuedLocks::Tracing::NO_ATTRIBUTES, error) rescue nil
    end
  end
  # rubocop:enable Metrics/ClassLength
end
# rubocop:enable Metrics/ModuleLength
