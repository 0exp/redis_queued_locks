# frozen_string_literal: true

# The span of `RedisQueuedLocks::Tracing::OpenTelemetry`: the OpenTelemetry span and the token of
# its context (the span is the current one till it is finished).
#
# @api private
# @since 2.2.0
class RedisQueuedLocks::Tracing::OpenTelemetry::SpanHandle
  # @return [OpenTelemetry::Trace::Span]
  #
  # @api private
  # @since 2.2.0
  attr_reader :otel_span

  # @return [Object] The token of `OpenTelemetry::Context.attach`.
  #
  # @api private
  # @since 2.2.0
  attr_reader :context_token

  # @param otel_span [OpenTelemetry::Trace::Span]
  # @param context_token [Object]
  # @return [void]
  #
  # @api private
  # @since 2.2.0
  def initialize(otel_span, context_token)
    @otel_span = otel_span
    @context_token = context_token
  end
end
