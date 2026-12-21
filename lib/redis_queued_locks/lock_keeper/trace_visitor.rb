# frozen_string_literal: true

# The events of the lock auto extension: reported to the span of the block of code (the hold span
# of `lock`/`lock_series`, `RedisQueuedLocks::LockKeeper::Lease#trace_span`) by the keeper thread
# (and by the thread of `LockLease#hold_for`), one per lock; the successful extensions are counted
# (`Lease#auto_extensions`: the attribute of the hold span), not reported (one event per tick
# would exceed the event limits of the tracers for long blocks of code).
#
# @api private
# @since 2.2.0
module RedisQueuedLocks::LockKeeper::TraceVisitor
  class << self
    # @param tracer [#start_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the block of code.
    # @param lock_key [String]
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

    # @param tracer [#start_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the block of code.
    # @param lock_key [String]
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

    # @param tracer [#start_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the block of code.
    # @param lock_key [String]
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

    # @param tracer [#start_span,#add_event,#finish_span]
    # @param span [Any,NilClass] The span of the block of code.
    # @param lock_key [String]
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
