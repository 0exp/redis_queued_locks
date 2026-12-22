# frozen_string_literal: true

# The spans and the span events of the lock series (the same tree as the spans of `lock`, see
# `AcquireLock::TraceVisitor`):
#   - `redis_queued_locks.lock_series` (the whole `lock_series` invocation) =>
#     - `redis_queued_locks.lock_series.acquire` (the obtaining of the series) =>
#       - `redis_queued_locks.lock_series.try` (each attempt, `trace_lock_try` only);
#       - `redis_queued_locks.lock_series.dequeue` (the cleanup of the failed acquirement);
#     - `redis_queued_locks.lock_series.hold` (the block of code, the lock keeper reports to it);
#     - `redis_queued_locks.lock_series.release` (the release of the series after the block);
#
# @api private
# @since 2.2.0
# rubocop:disable Metrics/ModuleLength
module RedisQueuedLocks::Acquirer::LockSeries::TraceVisitor
  # rubocop:disable Metrics/ClassLength
  class << self
    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param trace_sampled [Boolean]
    # @param lock_keys [Array<String>,NilClass] The lock keys of the attributes.
    # @param rw_mode [Symbol] The mode of the series.
    # @param priority [Integer] The priority of the series.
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
    def start_lock_series(
      tracer,
      trace_sampled,
      lock_keys,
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
        lock_keys:, rw_mode:, priority:, ttl:, queue_ttl:, timeout:, retry_count:, fail_fast:,
        access_strategy:, conflict_strategy:, timed:, auto_extend:, acq_id:, hst_id:,
        lock_index_enabled:
      } #: Hash[Symbol | String, untyped]
      attributes.merge!(trace_attributes) if trace_attributes
      tracer.start_span('redis_queued_locks.lock_series', attributes) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass]
    # @param acquired [Boolean]
    # @param result [Symbol,NilClass]
    #   The result of the acquirement (`:lock_series_obtaining` or the failure result); reported
    #   as `nil` when the acquirement is broken by an error that is not an error of the
    #   acquirement (the result of the last attempt says nothing then).
    # @param failed_lock_name [String,NilClass] The lock that blocks the series.
    # @param trace_lock_names [Symbol] The lock key of the lock that blocks the series.
    # @param trace_lock_key_digest_length [Integer] See `Tracing.lock_key_attribute`.
    # @param tries [Integer]
    # @param acq_time [Numeric,NilClass] In milliseconds.
    # @param hold_time [Numeric,NilClass] In milliseconds.
    # @param error [Exception,NilClass]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def finish_lock_series(
      tracer,
      span,
      acquired,
      result,
      failed_lock_name,
      trace_lock_names,
      trace_lock_key_digest_length,
      tries,
      acq_time,
      hold_time,
      error
    )
      return unless span
      reported_result =
        (acquired || error == nil || error.is_a?(RedisQueuedLocks::Error)) ? result : nil
      tracer.finish_span(span, {
        acquired:,
        result: reported_result,
        failed_lock_key: (
          if !acquired && failed_lock_name
            RedisQueuedLocks::Tracing.lock_key_attribute(
              RedisQueuedLocks::Resource.prepare_lock_key(failed_lock_name),
              trace_lock_names,
              trace_lock_key_digest_length
            )
          end
        ),
        tries:,
        acq_time:,
        hold_time:
      }, error) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param lock_span [Any,NilClass]
    # @param lock_keys [Array<String>,NilClass] The lock keys of the attributes.
    # @param rw_mode [Symbol]
    # @param priority [Integer]
    # @return [Any,NilClass] The span of the tracer (`nil`: not started).
    #
    # @api private
    # @since 2.2.0
    def start_lock_series_acquirement(tracer, lock_span, lock_keys, rw_mode, priority)
      return nil unless lock_span
      tracer.start_span('redis_queued_locks.lock_series.acquire', {
        lock_keys:, rw_mode:, priority:
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass]
    # @param acquired [Boolean]
    # @param result [Symbol,NilClass] See `finish_lock_series`.
    # @param should_try [Boolean]
    #   The acquirement is not completed (`acq_process[:should_try]`): it is interrupted by the
    #   acquirement timeout or by an error.
    # @param tries [Integer]
    # @param error [Exception,NilClass]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def finish_lock_series_acquirement(tracer, span, acquired, result, should_try, tries, error)
      return unless span
      reported_result =
        if acquired || !should_try
          result
        elsif error == nil || error.is_a?(RedisQueuedLocks::Error)
          :timeout_reached
        end
      tracer.finish_span(span, { acquired:, result: reported_result, tries: }, error) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param acq_span [Any,NilClass]
    # @param trace_lock_try [Boolean]
    # @param lock_keys [Array<String>,NilClass] The lock keys of the attributes.
    # @param tries [Integer] The failed attempts (`acq_process[:tries]`).
    # @param reentrant_retries [Integer]
    #   The repeated reentrant attempts: the number of the attempt is
    #   `tries + reentrant_retries + 1`.
    # @return [Any,NilClass] The span of the tracer (`nil`: not started).
    #
    # @api private
    # @since 2.2.0
    def start_lock_series_try(tracer, acq_span, trace_lock_try, lock_keys, tries, reentrant_retries)
      return nil unless acq_span && trace_lock_try
      tracer.start_span('redis_queued_locks.lock_series.try', {
        lock_keys:, try_number: tries + reentrant_retries + 1, retry_attempt: tries > 0
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass]
    # @param attempt [Hash<Symbol,Any>,NilClass]
    #   The result of the attempt (see `TryToLockSeries#try_to_lock_series`: the result and the
    #   lock that blocks the series are reported), `nil`: the attempt is interrupted (by the
    #   acquirement timeout: reported as `:interrupted`) or broken by the error.
    # @param trace_lock_names [Symbol] The lock key of the lock that blocks the series.
    # @param trace_lock_key_digest_length [Integer] See `Tracing.lock_key_attribute`.
    # @param error [Exception,NilClass]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def finish_lock_series_try(
      tracer,
      span,
      attempt,
      trace_lock_names,
      trace_lock_key_digest_length,
      error
    )
      return unless span
      failed_lock_name = attempt ? attempt[:lock_name] : nil
      result =
        if attempt
          attempt[:result]
        elsif error == nil
          :interrupted
        end
      tracer.finish_span(span, {
        result:,
        failed_lock_key: (
          if failed_lock_name
            RedisQueuedLocks::Tracing.lock_key_attribute(
              RedisQueuedLocks::Resource.prepare_lock_key(failed_lock_name),
              trace_lock_names,
              trace_lock_key_digest_length
            )
          end
        )
      }, error) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the acquirement.
    # @param lock_keys [Array<String>,NilClass] The lock keys of the attributes.
    # @param priority [Integer]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def dead_score_reached__reset_series_position(tracer, span, lock_keys, priority)
      return unless span
      tracer.add_event(span, 'dead_score_reached__reset_series_position', {
        lock_keys:, priority:
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the acquirement.
    # @param lock_keys [Array<String>,NilClass] The lock keys of the attributes.
    # @param tries [Integer] See `start_lock_series_try`.
    # @param reentrant_retries [Integer] See `start_lock_series_try`.
    # @param result [Symbol] The failure result of the attempt.
    # @param failed_lock_name [String,NilClass] The lock that blocks the series.
    # @param trace_lock_names [Symbol] The lock key of the lock that blocks the series.
    # @param trace_lock_key_digest_length [Integer] See `Tracing.lock_key_attribute`.
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def lock_try_failed(
      tracer,
      span,
      lock_keys,
      tries,
      reentrant_retries,
      result,
      failed_lock_name,
      trace_lock_names,
      trace_lock_key_digest_length
    )
      return unless span
      tracer.add_event(span, 'lock_try_failed', {
        lock_keys:,
        try_number: tries + reentrant_retries + 1,
        result:,
        failed_lock_key: (
          if failed_lock_name
            RedisQueuedLocks::Tracing.lock_key_attribute(
              RedisQueuedLocks::Resource.prepare_lock_key(failed_lock_name),
              trace_lock_names,
              trace_lock_key_digest_length
            )
          end
        )
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the acquirement.
    # @param lock_keys [Array<String>,NilClass] The lock keys of the attributes.
    # @param reentrant_retries [Integer]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def reentrant_lock_is_changed(tracer, span, lock_keys, reentrant_retries)
      return unless span
      tracer.add_event(span, 'reentrant_lock_is_changed', {
        lock_keys:, reentrant_retries:
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the acquirement.
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param lock_keys [Array<String>,NilClass] The lock keys of the attributes.
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def lock_series_intermediate_lock_obtained(tracer, span, lock_key, lock_keys)
      return unless span
      tracer.add_event(span, 'lock_series_intermediate_lock_obtained', {
        lock_key:, lock_keys:
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the acquirement.
    # @param lock_keys [Array<String>,NilClass] The lock keys of the attributes.
    # @param timeout [Integer,NilClass] In seconds.
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def lock_acquirement_timeout(tracer, span, lock_keys, timeout)
      return unless span
      tracer.add_event(span, 'lock_acquirement_timeout', { lock_keys:, timeout: }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param acq_span [Any,NilClass]
    # @param lock_keys [Array<String>,NilClass] The lock keys of the attributes.
    # @param rw_mode [Symbol]
    # @param unconfirmed_locks [Boolean]
    #   The locks of an interrupted obtaining transaction are released too (see
    #   `ReleaseLockSeries#drop_failed_lock_series`).
    # @return [Any,NilClass] The span of the tracer (`nil`: not started).
    #
    # @api private
    # @since 2.2.0
    def start_lock_series_dequeue(tracer, acq_span, lock_keys, rw_mode, unconfirmed_locks)
      return nil unless acq_span
      tracer.start_span('redis_queued_locks.lock_series.dequeue', {
        lock_keys:, rw_mode:, unconfirmed_locks:
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass]
    # @param error [Exception,NilClass]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def finish_lock_series_dequeue(tracer, span, error)
      return unless span
      tracer.finish_span(span, RedisQueuedLocks::Tracing::NO_ATTRIBUTES, error) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param lock_span [Any,NilClass]
    # @param lock_keys [Array<String>,NilClass] The lock keys of the attributes.
    # @param rw_mode [Symbol]
    # @param timed [Boolean]
    # @param auto_extend [Boolean]
    # @param max_hold_time_during_auto_extend [Integer,NilClass]
    # @return [Any,NilClass] The span of the tracer (`nil`: not started).
    #
    # @api private
    # @since 2.2.0
    def start_lock_series_hold(
      tracer,
      lock_span,
      lock_keys,
      rw_mode,
      timed,
      auto_extend,
      max_hold_time_during_auto_extend
    )
      return nil unless lock_span
      tracer.start_span('redis_queued_locks.lock_series.hold', {
        lock_keys:, rw_mode:, timed:, auto_extend:,
        max_hold_time_during_auto_extend: (auto_extend ? max_hold_time_during_auto_extend : nil)
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass]
    # @param auto_extensions [Integer,NilClass]
    #   The number of the lock extensions by the lock keeper (`nil` without the auto extension).
    # @param lock_lost [Boolean,NilClass] An auto extended lock of the series is lost.
    # @param hold_limit_reached [Boolean,NilClass] The hold limit of the auto extension is reached.
    # @param error [Exception,NilClass]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def finish_lock_series_hold(tracer, span, auto_extensions, lock_lost, hold_limit_reached, error)
      return unless span
      tracer.finish_span(span, {
        auto_extensions:, lock_lost:, hold_limit_reached:
      }, error) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param lock_span [Any,NilClass]
    # @param lock_keys [Array<String>,NilClass] The lock keys of the attributes.
    # @param rw_mode [Symbol]
    # @return [Any,NilClass] The span of the tracer (`nil`: not started).
    #
    # @api private
    # @since 2.2.0
    def start_lock_series_release(tracer, lock_span, lock_keys, rw_mode)
      return nil unless lock_span
      tracer.start_span('redis_queued_locks.lock_series.release', {
        lock_keys:, rw_mode:
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass]
    # @param decreased_ttl [Numeric,NilClass]
    #   The decrease of the ttl of the extended reentrant locks (ms, `nil`: no extended locks or
    #   the ttl is spent by the block of code).
    # @param error [Exception,NilClass]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def finish_lock_series_release(tracer, span, decreased_ttl, error)
      return unless span
      tracer.finish_span(span, { decreased_ttl: }, error) rescue nil
    end
  end
  # rubocop:enable Metrics/ClassLength
end
# rubocop:enable Metrics/ModuleLength
