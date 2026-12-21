# frozen_string_literal: true

# The span events of the lock attempt (`TryToLock`, `TryToLockSeries` and their pre-checks):
#   - `dead_requests_dropped` (always): the dead lock requests of other priority bands dropped by
#     the attempt (see `TryToLock#drop_dead_requests_ahead`): the span of the attempt
#     (`trace_lock_try`) or the span of the acquirement;
#   - `lock_obstacle` (`trace_lock_try` only): the obstacle to the lock obtaining (the exit of the
#     failed attempt, see `TryToLock#lock_obstacle`): the span of the attempt;
# The event data is computed after the guards (no allocations and no priority decoding without the
# traced span).
#
# @api private
# @since 2.2.0
module RedisQueuedLocks::Acquirer::AcquireLock::TryToLock::TraceVisitor
  class << self
    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the attempt or of the acquirement.
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param dropped_requests [Array<Array<String,Integer>>]
    #   The acquirer and the priority of each dropped lock request.
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def dead_requests_dropped(tracer, span, lock_key, dropped_requests)
      return unless span
      tracer.add_event(span, 'dead_requests_dropped', {
        lock_key:,
        dead_acq_ids: dropped_requests.map(&:first),
        dead_priorities: dropped_requests.map(&:last)
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the attempt.
    # @param trace_lock_try [Boolean]
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param obstacle [Symbol] See `TryToLock#lock_obstacle`.
    # @param waiting_request [Array<String,Float>,NilClass]
    #   The first request of the queue of the requested mode (the acquirer and the position).
    # @param opposite_waiting_request [Array<String,Float>,NilClass]
    #   The first request of the opposite queue (the request ahead of the `*_request_is_ahead`
    #   obstacles).
    # @param current_lock_obtainer [String,NilClass] The acquirer of the write lock.
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def lock_obstacle(
      tracer,
      span,
      trace_lock_try,
      lock_key,
      obstacle,
      waiting_request,
      opposite_waiting_request,
      current_lock_obtainer
    )
      return unless span && trace_lock_try
      ahead_request =
        if obstacle == :write_request_is_ahead || obstacle == :read_request_is_ahead
          opposite_waiting_request
        end
      waiting_priority =
        waiting_request ? RedisQueuedLocks::Resource.lock_request_priority(waiting_request[1]) : nil
      ahead_priority =
        ahead_request ? RedisQueuedLocks::Resource.lock_request_priority(ahead_request[1]) : nil
      tracer.add_event(span, 'lock_obstacle', {
        lock_key:,
        obstacle:,
        first_acq_id_in_queue: waiting_request&.first,
        first_priority_in_queue: waiting_priority,
        ahead_acq_id: ahead_request&.first,
        ahead_priority:,
        lock_obtainer: current_lock_obtainer
      }) rescue nil
    end
  end
end
