# frozen_string_literal: true

# The events of the lock auto extension: reported to the span of the block of code (the hold span
# of `lock`/`lock_series`, `RedisQueuedLocks::LockKeeper::Lease#trace_span`) by the keeper thread
# (and by the thread of `LockLease#hold_for`), one per lock; the successful extensions are counted
# (`Lease#auto_extensions`: the attribute of the hold span), not reported (one event per tick
# would exceed the event limits of the tracers for long blocks of code). The ticks themselves are
# root spans linked to the hold spans (`config['lock_keeper.trace_ticks']`, opt-in): one tick
# extends the locks of many blocks of code, so its span can not be a child of one hold span (and
# the traces of long blocks of code do not grow with their ticks).
#
# @api private
# @since 2.2.0
module RedisQueuedLocks::LockKeeper::TraceVisitor
  class << self
    # The root span of a keeper tick (`config['lock_keeper.trace_ticks']`) linked to the hold spans
    # of the extended locks (see `RedisQueuedLocks::LockKeeper#start_tick_spans`).
    #
    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param linked_spans [Array<Any>] The hold spans of the leases of the tick (this tracer).
    # @param leases [Integer] The leases of the tick (this tracer).
    # @param locks [Integer] The locks extended by the tick (this tracer).
    # @return [Any,NilClass] The span of the tracer (`nil`: not started).
    #
    # @api private
    # @since 2.2.0
    def start_lock_keeper_tick(tracer, linked_spans, leases, locks)
      return nil if linked_spans.empty?
      tracer.start_root_span(
        'redis_queued_locks.lock_keeper.tick', { leases:, locks: }, linked_spans
      ) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass]
    # @param extended_locks [Integer] The locks extended by the tick.
    # @param lost_locks [Integer]
    #   The locks that are not held by their acquirers anymore (expired, released or taken over).
    # @param error [StandardError,NilClass]
    #   The error of the extension commands (an attribute: the keeper retries the extension).
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def finish_lock_keeper_tick(tracer, span, extended_locks, lost_locks, error)
      return unless span
      attributes =
        if error
          { error: error.class.name.to_s }
        else
          { extended_locks:, lost_locks: }
        end
      tracer.finish_span(span, attributes, nil) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the block of code.
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param rw_mode [Symbol] The held mode.
    # @param ext_ttl [Integer]
    # @param error [String] The class of the error.
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def lock_auto_extension_failed(tracer, span, lock_key, rw_mode, ext_ttl, error)
      return unless span
      tracer.add_event(span, 'lock_auto_extension_failed', {
        lock_key:, rw_mode:, ext_ttl:, error:
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the block of code.
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param rw_mode [Symbol] The held mode.
    # @param hold_time [Integer] In milliseconds.
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def auto_extended_lock_lost(tracer, span, lock_key, rw_mode, hold_time)
      return unless span
      tracer.add_event(span, 'auto_extended_lock_lost', {
        lock_key:, rw_mode:, hold_time:
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the block of code.
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param rw_mode [Symbol] The held mode.
    # @param max_hold_time_during_auto_extend [Integer,NilClass] In milliseconds.
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def lock_hold_limit_reached(tracer, span, lock_key, rw_mode, max_hold_time_during_auto_extend)
      return unless span
      tracer.add_event(span, 'lock_hold_limit_reached', {
        lock_key:, rw_mode:, max_hold_time_during_auto_extend:
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the block of code.
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param rw_mode [Symbol] The held mode.
    # @param hold_time [Integer] The requested time (in milliseconds).
    # @param rem_hold_time [Integer,NilClass] The time left till the new hold limit.
    # @param ext_ttl [Integer]
    # @param rem_ttl [Integer]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def lock_hold_limit_extended(
      tracer,
      span,
      lock_key,
      rw_mode,
      hold_time,
      rem_hold_time,
      ext_ttl,
      rem_ttl
    )
      return unless span
      tracer.add_event(span, 'lock_hold_limit_extended', {
        lock_key:, rw_mode:, hold_time:, rem_hold_time:, ext_ttl:, rem_ttl:
      }) rescue nil
    end
  end
end
