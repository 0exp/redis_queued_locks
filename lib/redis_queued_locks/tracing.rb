# frozen_string_literal: true

# Tracing of the RQL logic: spans of the lock acquirement (`lock`, `lock_series`), the lock auto
# extension and the lock mutation operations (see README "Tracing").
#
# The tracer is a duck-typed port (like the logger and the instrumenter): any object with
# - `start_span(name, attributes)`: starts a span as the current one (its children and the
#   commands of the Redis instrumentation are nested in it) and returns its handle (an object of
#   the tracer, `nil` when the span is not started);
# - `add_event(span, name, attributes)`: adds an event to the span (it may be called by another
#   thread: the lock keeper thread reports to the span of the block of code);
# - `finish_span(span, attributes, error)`: adds the final attributes, records the error (an
#   exception that leaves the span, `nil` otherwise) and finishes the span (it is not the current
#   one anymore);
# Attributes are Hashes with Symbol keys and the values of the instrumentation payloads (String,
# Symbol, Integer, Float, Boolean, `nil`, Arrays of Strings or Integers): the tracer converts them
# (see `RedisQueuedLocks::Tracing::OpenTelemetry`).
#
# @api public
# @since 2.2.0
module RedisQueuedLocks::Tracing
  require_relative 'tracing/void_tracer'
  require_relative 'tracing/sampler'
  require_relative 'tracing/open_telemetry'

  # The attributes of a span or an event without attributes (no Hash per span).
  #
  # @return [Hash<Symbol,Any>]
  #
  # @api private
  # @since 2.2.0
  NO_ATTRIBUTES = {}.freeze # steep:ignore

  class << self
    # The sampling decision of the operation (computed once per operation, like the log and the
    # instrumentation sampling decisions): the void tracer never traces (no spans to start).
    #
    # @param tracer [#start_span,#add_event,#finish_span]
    # @param trace_sampling_enabled [Boolean]
    # @param trace_sample_this [Boolean]
    # @param trace_sampling_percent [Integer]
    # @param trace_sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
    # @return [Boolean]
    #
    # @api private
    # @since 2.2.0
    def should_trace?(
      tracer,
      trace_sampling_enabled,
      trace_sample_this,
      trace_sampling_percent,
      trace_sampler
    )
      return false if tracer.equal?(RedisQueuedLocks::Tracing::VoidTracer)
      return true unless trace_sampling_enabled
      return true if trace_sample_this
      trace_sampler.sampling_happened?(trace_sampling_percent)
    end

    # @param sampler [#sampling_happened?,Module<RedisQueuedLocks::Tracing::Sampler>]
    # @return [Boolean]
    #
    # @api private
    # @since 2.2.0
    def valid_sampler?(sampler)
      return false unless sampler.respond_to?(:sampling_happened?)

      # NOTE: required method signature: (sampling_percent)
      positional_signature?(sampler.method(:sampling_happened?), 1)
    end

    # @param tracer [Class,Module,Object]
    # @return [Boolean]
    #
    # @api public
    # @since 2.2.0
    def valid_interface?(tracer)
      if tracer == RedisQueuedLocks::Tracing::OpenTelemetry
        # NOTE: the OpenTelemetry API (`opentelemetry-api` gem) should be required in your app
        !!defined?(::OpenTelemetry::Trace)
      else
        # NOTE: required method signatures:
        #   - start_span(name, attributes);
        #   - add_event(span, name, attributes);
        #   - finish_span(span, attributes, error);
        tracer.respond_to?(:start_span) &&
          tracer.respond_to?(:add_event) &&
          tracer.respond_to?(:finish_span) &&
          positional_signature?(tracer.method(:start_span), 2) &&
          positional_signature?(tracer.method(:add_event), 3) &&
          positional_signature?(tracer.method(:finish_span), 3)
      end
    end

    private

    # @param method_object [Method]
    # @param arguments_count [Integer]
    # @return [Boolean]
    #   The method can be called with the given number of positional arguments (optional keyword
    #   parameters and a block parameter are allowed, required keyword parameters are not).
    #
    # @api private
    # @since 2.2.0
    def positional_signature?(method_object, arguments_count)
      required = 0
      optional = 0
      rest = false

      method_object.parameters.each do |parameter|
        case parameter[0]
        when :req then required += 1
        when :opt then optional += 1
        when :rest then rest = true
        when :keyreq then return false
        end
      end

      required <= arguments_count && (rest || arguments_count <= required + optional)
    end
  end
end
