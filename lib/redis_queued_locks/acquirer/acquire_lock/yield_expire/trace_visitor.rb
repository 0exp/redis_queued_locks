# frozen_string_literal: true

# The spans of the obtained lock (see `AcquireLock::TraceVisitor`): the block of code
# (`redis_queued_locks.lock.hold`, the lock keeper reports its events to it) and the release of
# the lock after the block (`redis_queued_locks.lock.release`), the children of the `lock` span.
#
# @api private
# @since 2.2.0
module RedisQueuedLocks::Acquirer::AcquireLock::YieldExpire::TraceVisitor
  class << self
    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param lock_span [Any,NilClass]
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param rw_mode [Symbol] The held mode.
    # @param timed [Boolean]
    # @param auto_extend [Boolean]
    # @param max_hold_time_during_auto_extend [Integer,NilClass]
    # @return [Any,NilClass] The span of the tracer (`nil`: not started).
    #
    # @api private
    # @since 2.2.0
    def start_lock_hold(
      tracer,
      lock_span,
      lock_key,
      rw_mode,
      timed,
      auto_extend,
      max_hold_time_during_auto_extend
    )
      return nil unless lock_span
      tracer.start_span('redis_queued_locks.lock.hold', {
        lock_key:, rw_mode:, timed:, auto_extend:,
        max_hold_time_during_auto_extend: (auto_extend ? max_hold_time_during_auto_extend : nil)
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass]
    # @param auto_extensions [Integer,NilClass]
    #   The number of the lock extensions by the lock keeper (`nil` without the auto extension).
    # @param lock_lost [Boolean,NilClass] The auto extended lock is lost.
    # @param hold_limit_reached [Boolean,NilClass] The hold limit of the auto extension is reached.
    # @param error [Exception,NilClass]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def finish_lock_hold(tracer, span, auto_extensions, lock_lost, hold_limit_reached, error)
      return unless span
      tracer.finish_span(span, {
        auto_extensions:, lock_lost:, hold_limit_reached:
      }, error) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param lock_span [Any,NilClass]
    # @param lock_key [String,NilClass] The lock key of the attributes (`trace_lock_names`).
    # @param rw_mode [Symbol] The held mode.
    # @param release_strategy [Symbol]
    #   - `:expire` - the lock is released;
    #   - `:decrease` - the ttl of the extended reentrant lock is decreased by the hold time;
    # @param owner_checked [Boolean]
    #   The release checks the owner of the lock (read locks and auto extended write locks).
    # @return [Any,NilClass] The span of the tracer (`nil`: not started).
    #
    # @api private
    # @since 2.2.0
    def start_lock_release(tracer, lock_span, lock_key, rw_mode, release_strategy, owner_checked)
      return nil unless lock_span
      tracer.start_span('redis_queued_locks.lock.release', {
        lock_key:, rw_mode:, release_strategy:, owner_checked:
      }) rescue nil
    end

    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
    # @param span [Any,NilClass]
    # @param decreased_ttl [Numeric,NilClass]
    #   The decreased ttl (`:decrease`, in milliseconds): the ttl is not changed when it is not
    #   positive (the ttl is spent by the block of code).
    # @param error [Exception,NilClass]
    # @return [void]
    #
    # @api private
    # @since 2.2.0
    def finish_lock_release(tracer, span, decreased_ttl, error)
      return unless span
      tracer.finish_span(span, { decreased_ttl: }, error) rescue nil
    end
  end
end
