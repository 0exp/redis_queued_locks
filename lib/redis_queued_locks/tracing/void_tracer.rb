# frozen_string_literal: true

# The default tracer: no spans (`RedisQueuedLocks::Tracing.should_trace?` never traces with it).
#
# @api public
# @since 2.2.0
module RedisQueuedLocks::Tracing::VoidTracer
  class << self
    # @param name [String]
    # @param attributes [Hash<Symbol|String,Any>]
    # @return [NilClass]
    #
    # @api public
    # @since 2.2.0
    def start_span(name, attributes)
      nil
    end

    # @param name [String]
    # @param attributes [Hash<Symbol|String,Any>]
    # @param linked_spans [Array<Any>]
    # @return [NilClass]
    #
    # @api public
    # @since 2.2.0
    def start_root_span(name, attributes, linked_spans)
      nil
    end

    # @param span [Any]
    # @param name [String]
    # @param attributes [Hash<Symbol|String,Any>]
    # @return [void]
    #
    # @api public
    # @since 2.2.0
    def add_event(span, name, attributes); end

    # @param span [Any]
    # @param attributes [Hash<Symbol|String,Any>]
    # @param error [Exception,NilClass]
    # @return [void]
    #
    # @api public
    # @since 2.2.0
    def finish_span(span, attributes, error); end
  end
end
