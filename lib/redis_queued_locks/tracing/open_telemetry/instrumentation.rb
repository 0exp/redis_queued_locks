# frozen_string_literal: true

# NOTE: (opt-in file) not loaded by `require 'redis_queued_locks'`: it registers the instrumentation
#   in the instrumentation registry of the OpenTelemetry SDK, so it is required after the SDK
#   (`require 'opentelemetry/sdk'`) and before `OpenTelemetry::SDK.configure`;
require 'redis_queued_locks'

unless defined?(OpenTelemetry::Instrumentation) &&
       OpenTelemetry::Instrumentation.respond_to?(:registry)
  raise(
    LoadError,
    "The OpenTelemetry instrumentation registry is not loaded: require 'opentelemetry/sdk' " \
    "before 'redis_queued_locks/tracing/open_telemetry/instrumentation'."
  )
end

# The OpenTelemetry instrumentation of RQL: `c.use 'RedisQueuedLocks::Tracing::OpenTelemetry'`
# (or `c.use_all`) in `OpenTelemetry::SDK.configure` makes the OpenTelemetry tracer the default
# tracer of the RQL clients (`config['tracer']`) with the parent-based trace sampler
# (`config['trace_sampler']`) and the given options (the tracing config keys) as their defaults:
#
#   require 'opentelemetry/sdk'
#   require 'redis_queued_locks/tracing/open_telemetry/instrumentation'
#
#   OpenTelemetry::SDK.configure do |c|
#     c.use 'RedisQueuedLocks::Tracing::OpenTelemetry', { trace_lock_names: :digest }
#   end
#
# - the defaults of the clients created after the installation (a client copies the defaults when
#   it is created); the config of a client still wins (`Client.new(redis) { |config| ... }`);
# - options (Symbol or String keys): `enabled` (`false`: not installed) and the tracing config keys
#   (`trace_lock_try`, `trace_info_queries`, `trace_sampling_enabled`, `trace_sampling_percent`,
#   `trace_sampler`, `trace_lock_names`, `trace_lock_key_digest_length`,
#   `lock_keeper.trace_ticks`), validated like the config values: an invalid option fails the
#   installation (`RedisQueuedLocks::ArgumentError`: the registry of the SDK reports it to
#   `OpenTelemetry.handle_error`, nothing is changed);
# - installed once per process (the duck-typed protocol of the instrumentation registry, like
#   `OpenTelemetry::Instrumentation::Base`: `name`, `version`, `install`, `installed?`,
#   `present?`, `compatible?`, `enabled?`, `config`; RQL has no dependency on the
#   `opentelemetry-instrumentation-base` gem);
#
# @api public
# @since 2.2.0
class RedisQueuedLocks::Tracing::OpenTelemetry::Instrumentation
  # The name of the instrumentation (`c.use '<NAME>'`).
  #
  # @return [String]
  #
  # @api public
  # @since 2.2.0
  NAME = 'RedisQueuedLocks::Tracing::OpenTelemetry'

  # The options of the instrumentation: the tracing config keys (`enabled` is not a config key).
  #
  # @return [Array<String>]
  #
  # @api private
  # @since 2.2.0
  OPTIONS = %w[
    trace_lock_try
    trace_info_queries
    trace_sampling_enabled
    trace_sampling_percent
    trace_sampler
    trace_lock_names
    trace_lock_key_digest_length
    lock_keeper.trace_ticks
  ].freeze

  class << self
    # The instrumentation of the process (the registry asks the registered class for it).
    #
    # @return [RedisQueuedLocks::Tracing::OpenTelemetry::Instrumentation]
    #
    # @api public
    # @since 2.2.0
    def instance
      INSTANCE
    end
  end

  # The installed options: the config defaults set by the installation (String keys).
  #
  # @return [Hash<String,Any>]
  #
  # @api public
  # @since 2.2.0
  attr_reader :config

  # @return [void]
  #
  # @api private
  # @since 2.2.0
  def initialize
    config = {} #: Hash[String, untyped]
    @installed = false
    @config = config.freeze
  end

  # @return [String]
  #
  # @api public
  # @since 2.2.0
  def name
    NAME
  end

  # @return [String]
  #
  # @api public
  # @since 2.2.0
  def version
    RedisQueuedLocks::VERSION
  end

  # The instrumented library is present (it is RQL itself).
  #
  # @return [Boolean]
  #
  # @api public
  # @since 2.2.0
  def present?
    true
  end

  # @return [Boolean]
  #
  # @api public
  # @since 2.2.0
  def compatible?
    true
  end

  # @return [Boolean]
  #
  # @api public
  # @since 2.2.0
  def installed?
    @installed
  end

  # @param config [Hash<Symbol|String,Any>,NilClass] The options of the instrumentation.
  # @return [Boolean] `false` with the `enabled: false` option.
  #
  # @api public
  # @since 2.2.0
  def enabled?(config = nil)
    return true unless config
    config[:enabled] != false && config['enabled'] != false
  end

  # Sets the tracing config defaults of the RQL clients: the OpenTelemetry tracer, the
  # parent-based trace sampler and the given options (validated before anything is set).
  #
  # @param config [Hash<Symbol|String,Any>,NilClass] The options of the instrumentation.
  # @return [Boolean] Installed or not (`enabled: false`); `true` when it is already installed.
  #
  # @raise [RedisQueuedLocks::ArgumentError] Invalid options.
  #
  # @api public
  # @since 2.2.0
  def install(config = nil)
    return true if @installed
    return false unless enabled?(config)

    settings = validated_settings(config)
    settings.each_pair do |config_key, value|
      RedisQueuedLocks::Config.setting(config_key, value)
    end
    @config = settings.freeze
    @installed = true
  end

  private

  # The config defaults of the installation (validated: nothing is set with an invalid option).
  #
  # @param config [Hash<Symbol|String,Any>,NilClass] The options of the instrumentation.
  # @return [Hash<String,Any>] The config keys and their values.
  #
  # @raise [RedisQueuedLocks::ArgumentError] Invalid options.
  #
  # @api private
  # @since 2.2.0
  # rubocop:disable Metrics/MethodLength
  def validated_settings(config)
    settings = {
      'tracer' => RedisQueuedLocks::Tracing::OpenTelemetry,
      'trace_sampler' => RedisQueuedLocks::Tracing::OpenTelemetry::ParentBasedSampler
    } #: Hash[String, untyped]
    config&.each_pair do |option, value|
      option_name = option.to_s
      if option_name == 'enabled'
        next if value == true || value == false
        raise(
          RedisQueuedLocks::ArgumentError,
          "Invalid value of the :enabled option of the #{NAME} instrumentation " \
          "(true or false), got #{value.inspect}."
        )
      end
      unless OPTIONS.include?(option_name)
        raise(
          RedisQueuedLocks::ArgumentError,
          "Unknown option #{option.inspect} of the #{NAME} instrumentation " \
          "(the options: :enabled, #{OPTIONS.map { |name| name.to_sym.inspect }.join(', ')})."
        )
      end
      settings[option_name] = value
    end
    settings.each_pair do |config_key, value|
      next if RedisQueuedLocks::Config.config_validators.fetch(config_key).call(value)
      raise(
        RedisQueuedLocks::ArgumentError,
        "Invalid value of the #{config_key.inspect} option of the #{NAME} instrumentation, " \
        "got #{value.inspect}."
      )
    end
    settings
  end
  # rubocop:enable Metrics/MethodLength
end

# The instrumentation of the process.
#
# @return [RedisQueuedLocks::Tracing::OpenTelemetry::Instrumentation]
#
# @api private
# @since 2.2.0
RedisQueuedLocks::Tracing::OpenTelemetry::Instrumentation::INSTANCE =
  RedisQueuedLocks::Tracing::OpenTelemetry::Instrumentation.new

OpenTelemetry::Instrumentation.registry.register(
  RedisQueuedLocks::Tracing::OpenTelemetry::Instrumentation
)
