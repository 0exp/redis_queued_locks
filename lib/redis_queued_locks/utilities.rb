# frozen_string_literal: true

# @api private
# @since 1.0.0
# @version 2.2.0
module RedisQueuedLocks::Utilities
  require_relative 'utilities/lock'

  module_function

  # Ractor class has no methods for Ractor object status identification.
  # The only one approach (without C/FFI extending) to give the status is to check
  # the status from the `#inspect/#to_s` methods. String representation has the following format:
  #   Format: "#<Ractor:##{id}#{name ? ' '+name : ''}#{loc ? " " + loc : ''} #{status}>"
  #   Example: #<Ractor:#2 (irb):2 terminated>
  # So we need to parse the `status` part of the inspect method and use it for our logic.
  # Current regexp object provides the pattern for this.
  #
  # @return [Regexp]
  #
  # @api private
  # @since 1.9.0
  RACTOR_LIVENESS_PATTERN = /\A.*?(created|running|blocking).*?\z/i

  # Ractor status as a string extracted from the object string representation.
  # This way is used cuz the ractor class has no any detailed status extraction API.
  # Possible statuses (at the moment of Ruby@3.4):
  #   - "created"
  #   - "blocking"
  #   - "running"
  #   - "terminated"
  #
  # @return [Regexp]
  #
  # @api private
  # @since 1.9.0
  RACTOR_STATUS_PATTERN = /\A.*?\s(?<status>\w+)>\z/i

  # @yield
  # @yieldreturn [Any]
  # @return [Any]
  #
  # @api private
  # @since 1.0.0
  def run_non_critical(&block)
    yield rescue nil
  end

  # @return [Integer]
  #
  # @api private
  # @since 1.14.0
  def clock_gettime
    ::Process.clock_gettime(::Process::CLOCK_MONOTONIC, :microsecond)
  end

  # The optimistic transaction (`WATCH`/`MULTI`/`EXEC`) in two round trips instead of the three ones
  # of `multi(watch:)`: the block sends `WATCH` itself, as the first command of the pipeline that
  # reads the watched state:
  #   - the guarantee is the same: Redis executes the commands of a connection in their order, so
  #     a watched key that is changed after its read aborts the transaction;
  #   - the block and the transaction use one connection without reconnections (as `multi(watch:)`
  #     does): the transaction on a new connection would be sent without the `WATCH` state;
  #   - the `WATCH` state does not stay on the connection: `EXEC` drops it, otherwise (an empty
  #     transaction, a `StandardError`) `UNWATCH` is sent; the interruptions by `::Exception`s (the
  #     timeouts) are processed by the caller, as with `multi(watch:)`: it closes the connection;
  #   - a client without `disable_reconnection` (`RedisClient::Decorator`): `multi(watch:)`, `WATCH`
  #     of the block is repeated for the same keys on the same connection (it changes nothing);
  #
  # @param rconn [RedisClient] The connection fetched by `redis.with` (never a pool).
  # @param watched_keys [Array<String>] The keys that the block sends in its `WATCH`.
  # @yield [transact] The block sends `WATCH` before the first read of the watched keys.
  # @yieldparam transact [RedisClient::Multi]
  # @yieldreturn [void]
  # @return [Array<Any>,NilClass]
  #   - the replies of the transaction;
  #   - `[]`: the block has added no commands (no transaction is sent);
  #   - `nil`: the transaction is aborted (a watched key is changed);
  #
  # @api private
  # @since 2.2.0
  def watched_transaction(rconn, watched_keys, &block)
    unless rconn.respond_to?(:disable_reconnection)
      return rconn.multi(watch: watched_keys, &block)
    end

    rconn.disable_reconnection do
      result = rconn.multi(&block)
      rconn.call('UNWATCH') if result.is_a?(::Array) && result.empty?
      result
    rescue ::StandardError
      # NOTE: a broken connection is closed: it has no `WATCH` state and should not be reconnected
      rconn.call('UNWATCH') if rconn.connected?
      raise
    end
  end

  # Possible statuses (at the moment of Ruby@3.4):
  #   - "created"
  #   - "blocking"
  #   - "running"
  #   - "terminated"
  #
  # @param ractor [Ractor]
  # @return [String]
  #
  # @api private
  # @since 1.9.0
  def ractor_status(ractor)
    ractor.to_s.match(RACTOR_STATUS_PATTERN)[:status] # steep:ignore
  end

  # @param ractor [Ractor]
  # @return [Boolean]
  #
  # @api private
  # @since 1.9.0
  def ractor_alive?(ractor)
    ractor.to_s.match?(RACTOR_LIVENESS_PATTERN)
  end

  # Returns the status of the passed thread object.
  # Possible statuses:
  #   - "run" (thread is executing);
  #   - "sleep" (thread is sleeping or waiting on I/O);
  #   - "aborting" (thread is aborting)
  #   - "dead" (thread is terminated normally);
  #   - "failed" (thread is terminated with an exception);
  # See Thread#status official documentation.
  #
  # @param thread [Thread]
  # @return [String]
  #
  # @api private
  # @since 1.9.0
  def thread_state(thread)
    status = thread.status
    return 'dead' if status == false
    return 'failed' if status == nil
    status #: String
  end
end
