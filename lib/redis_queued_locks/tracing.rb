# frozen_string_literal: true

# Tracing of the RQL logic: spans of the lock acquirement (`lock`, `lock_series`), the lock auto
# extension, the lock mutation operations and (opt-in: `trace_info_queries`) the info queries (see
# README "Tracing").
#
# The tracer is a duck-typed port (like the logger and the instrumenter): any object with
# - `start_span(name, attributes)`: starts a span as the current one (its children and the
#   commands of the Redis instrumentation are nested in it) and returns its handle (an object of
#   the tracer, `nil` when the span is not started);
# - `start_root_span(name, attributes, linked_spans)`: starts a root span (a new trace, out of the
#   current one) linked to the given spans (handles of `start_span`) as the current one and returns
#   its handle (the lock keeper thread: the span of a tick linked to the hold spans of its locks);
# - `add_event(span, name, attributes)`: adds an event to the span (it may be called by another
#   thread: the lock keeper thread reports to the span of the block of code);
# - `finish_span(span, attributes, error)`: adds the final attributes, records the error (an
#   exception that leaves the span, `nil` otherwise) and finishes the span (it is not the current
#   one anymore);
# Attributes are Hashes with the values of the instrumentation payloads (String, Symbol, Integer,
# Float, Boolean, `nil`, Arrays of Strings or Integers): Symbol keys are the RQL attributes (the
# keys of the instrumentation payloads), String keys are the custom attributes of the
# `trace_attributes:` option (the names of your application, recorded as is); the tracer converts
# them (see `RedisQueuedLocks::Tracing::OpenTelemetry`). The attribute Hashes are read-only.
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
    # @param tracer [#start_span,#start_root_span,#add_event,#finish_span]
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

    # The value of a lock key (a lock key or a lock request queue key) in the span attributes:
    # - `:plain` - the key itself;
    # - `:digest` - the first `trace_lock_key_digest_length` hex characters of the SHA-256 digest
    #   of the key (`Digest::SHA256.hexdigest(lock_key)[0, 16]` by default): the same key gives the
    #   same digest, the lock name does not leave your application;
    # - `:hidden` - `nil` (the OpenTelemetry tracer drops the attribute);
    #
    # @param lock_key [String]
    # @param trace_lock_names [Symbol] `:plain`, `:digest` or `:hidden`.
    # @param trace_lock_key_digest_length [Integer]
    #   The length of the digest (`config['trace_lock_key_digest_length']`: client-wide, so one key
    #   gives one digest in all operations of the client).
    # @return [String,NilClass]
    #
    # @api private
    # @since 2.2.0
    def lock_key_attribute(lock_key, trace_lock_names, trace_lock_key_digest_length)
      case trace_lock_names
      when :plain then lock_key
      when :digest then Digest::SHA256.hexdigest(lock_key)[0, trace_lock_key_digest_length]
      when :hidden then nil
      end
    end

    # The values of the lock keys of a lock series in the span attributes (see
    # `#lock_key_attribute`): the keys themselves (`:plain`), their digests (`:digest`) or `nil`
    # (`:hidden`: no attribute).
    #
    # @param lock_keys [Array<String>]
    # @param trace_lock_names [Symbol] `:plain`, `:digest` or `:hidden`.
    # @param trace_lock_key_digest_length [Integer] See `#lock_key_attribute`.
    # @return [Array<String>,NilClass]
    #
    # @api private
    # @since 2.2.0
    def lock_keys_attribute(lock_keys, trace_lock_names, trace_lock_key_digest_length)
      case trace_lock_names
      when :plain then lock_keys
      when :digest
        lock_keys.map do |lock_key|
          Digest::SHA256.hexdigest(lock_key)[0, trace_lock_key_digest_length] #: String
        end
      when :hidden then nil
      end
    end

    # A per-call `trace_lock_names` option (the same values as `config['trace_lock_names']`).
    #
    # @param trace_lock_names [Symbol]
    # @return [void]
    #
    # @raise [RedisQueuedLocks::ArgumentError]
    #
    # @api private
    # @since 2.2.0
    def validate_lock_names!(trace_lock_names)
      case trace_lock_names
      when :plain, :digest, :hidden then return
      end

      raise(
        RedisQueuedLocks::ArgumentError,
        "`:trace_lock_names` argument should be `:plain`, `:digest` or `:hidden`, " \
        "got #{trace_lock_names.inspect}."
      )
    end

    # A per-call `trace_attributes` option: `nil` or a Hash with String keys (the custom attributes
    # never overwrite the RQL attributes, whose keys are Symbols).
    #
    # @param trace_attributes [Hash<String,Any>,NilClass,Any]
    # @return [void]
    #
    # @raise [RedisQueuedLocks::ArgumentError]
    #
    # @api private
    # @since 2.2.0
    def validate_attributes!(trace_attributes)
      return if trace_attributes == nil
      return if trace_attributes.is_a?(::Hash) && trace_attributes.each_key.all?(::String)

      raise(
        RedisQueuedLocks::ArgumentError,
        "`:trace_attributes` argument should be nil or a Hash with String keys, " \
        "got #{trace_attributes.inspect}."
      )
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
        #   - start_root_span(name, attributes, linked_spans);
        #   - add_event(span, name, attributes);
        #   - finish_span(span, attributes, error);
        tracer.respond_to?(:start_span) &&
          tracer.respond_to?(:start_root_span) &&
          tracer.respond_to?(:add_event) &&
          tracer.respond_to?(:finish_span) &&
          positional_signature?(tracer.method(:start_span), 2) &&
          positional_signature?(tracer.method(:start_root_span), 3) &&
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
