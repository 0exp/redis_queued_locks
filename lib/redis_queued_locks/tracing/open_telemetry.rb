# frozen_string_literal: true

# The OpenTelemetry tracer of RQL (the `opentelemetry-api` gem should be required in your app;
# RQL has no dependency on it): spans of the `redis_queued_locks` tracer (with the version of the
# gem) of the global tracer provider (`OpenTelemetry.tracer_provider`), kind `:internal`.
#
# - a started span becomes the current one (`OpenTelemetry::Context.attach`): the spans of the
#   block of code and the commands of the Redis instrumentation
#   (`opentelemetry-instrumentation-redis`) are nested in it; the finished span is detached;
# - attribute names get the `redis_queued_locks.` prefix (`lock_key` =>
#   `redis_queued_locks.lock_key`);
#   Symbols are recorded as Strings, `nil` values are not recorded, Strings that are not valid UTF-8
#   (binary lock names, for example) are recorded inspected (exporters need UTF-8 strings);
# - an error is recorded as an exception event of the span with the error status;
# - attributes and events of a non-recording span (not sampled by OpenTelemetry) are not converted;
#
# @api public
# @since 2.2.0
module RedisQueuedLocks::Tracing::OpenTelemetry
  require_relative 'open_telemetry/span_handle'
  require_relative 'open_telemetry/parent_based_sampler'

  # @return [String]
  #
  # @api private
  # @since 2.2.0
  TRACER_NAME = 'redis_queued_locks'

  # @return [String]
  #
  # @api private
  # @since 2.2.0
  ATTRIBUTE_PREFIX = 'redis_queued_locks.'

  class << self
    # @param name [String]
    # @param attributes [Hash<Symbol,Any>]
    # @return [RedisQueuedLocks::Tracing::OpenTelemetry::SpanHandle]
    #
    # @api public
    # @since 2.2.0
    def start_span(name, attributes)
      otel_span = ::OpenTelemetry.tracer_provider.tracer(TRACER_NAME, RedisQueuedLocks::VERSION)
        .start_span(name, attributes: otel_attributes(attributes), kind: :internal)
      context_token =
        ::OpenTelemetry::Context.attach(::OpenTelemetry::Trace.context_with_span(otel_span))

      RedisQueuedLocks::Tracing::OpenTelemetry::SpanHandle.new(otel_span, context_token)
    end

    # @param span [RedisQueuedLocks::Tracing::OpenTelemetry::SpanHandle]
    # @param name [String]
    # @param attributes [Hash<Symbol,Any>]
    # @return [void]
    #
    # @api public
    # @since 2.2.0
    def add_event(span, name, attributes)
      otel_span = span.otel_span
      return unless otel_span.recording?

      otel_span.add_event(name, attributes: otel_attributes(attributes))
    end

    # @param span [RedisQueuedLocks::Tracing::OpenTelemetry::SpanHandle]
    # @param attributes [Hash<Symbol,Any>]
    # @param error [Exception,NilClass]
    # @return [void]
    #
    # @api public
    # @since 2.2.0
    def finish_span(span, attributes, error)
      otel_span = span.otel_span

      begin
        if otel_span.recording?
          otel_span.add_attributes(otel_attributes(attributes)) unless attributes.empty?

          if error
            otel_span.record_exception(error)
            otel_span.status =
              ::OpenTelemetry::Trace::Status.error("Unhandled exception of type: #{error.class}")
          end
        end
      ensure
        # NOTE: the span is never left as the current one (its children would get a wrong parent);
        ::OpenTelemetry::Context.detach(span.context_token)
        otel_span.finish
      end
    end

    private

    # @param attributes [Hash<Symbol,Any>]
    # @return [Hash<String,String|Integer|Float|Boolean|Array<String|Integer>>]
    #
    # @api private
    # @since 2.2.0
    def otel_attributes(attributes)
      # @type var otel_attributes: Hash[String, untyped]
      otel_attributes = {}
      attributes.each_pair do |name, value|
        otel_value = otel_attribute_value(value)
        otel_attributes["#{ATTRIBUTE_PREFIX}#{name}"] = otel_value unless otel_value == nil
      end
      otel_attributes
    end

    # @param value [Any]
    # @return [String,Integer,Float,Boolean,Array<String|Integer>,NilClass]
    #   `nil` for values that can not be recorded (`nil` itself, for example).
    #
    # @api private
    # @since 2.2.0
    def otel_attribute_value(value)
      case value
      when String then otel_string(value)
      when Symbol then value.name
      when Integer, Float, true, false then value
      when Array then value.map { |item| item.is_a?(String) ? otel_string(item) : item }
      end
    end

    # @param value [String]
    # @return [String] The string itself or its inspected version (not valid UTF-8).
    #
    # @api private
    # @since 2.2.0
    def otel_string(value)
      if value.ascii_only? || (value.encoding == Encoding::UTF_8 && value.valid_encoding?)
        value
      else
        value.inspect
      end
    end
  end
end
