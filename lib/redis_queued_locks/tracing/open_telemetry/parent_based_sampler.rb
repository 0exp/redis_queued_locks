# frozen_string_literal: true

# The trace sampler that follows the sampling decision of the current OpenTelemetry trace: an RQL
# operation inside a sampled trace is traced, inside a trace that is not sampled it is not, an RQL
# operation without a trace (a root one) is traced with the configured percent (traces of the
# application are never broken by the RQL sampling). Works with the enabled trace sampling
# (`config['trace_sampling_enabled']`); without the OpenTelemetry API it is the percent sampler.
#
# @api public
# @since 2.2.0
module RedisQueuedLocks::Tracing::OpenTelemetry::ParentBasedSampler
  class << self
    # @param sampling_percent [Integer]
    #   - the percent of the traced root operations (operations without a current trace);
    # @return [Boolean]
    #
    # @api public
    # @since 2.2.0
    def sampling_happened?(sampling_percent)
      if defined?(::OpenTelemetry::Trace)
        span_context = ::OpenTelemetry::Trace.current_span.context
        return span_context.trace_flags.sampled? if span_context.valid?
      end

      # NOTE: one of 100 equally probable values (0..99): `sampling_percent` of them are lower
      #   (0% => never, 100% => always);
      SecureRandom.rand(100) < sampling_percent
    end
  end
end
