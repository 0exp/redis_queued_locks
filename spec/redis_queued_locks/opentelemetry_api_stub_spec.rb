# frozen_string_literal: true

require 'rbs'

# NOTE: Redis-free spec: the hand-written stub of the OpenTelemetry API
#   (sig/vendor/opentelemetry.rbs: Steep checks `RedisQueuedLocks::Tracing::OpenTelemetry` against
#   it, the gem is not a dependency of RQL) matches the loaded `opentelemetry-api`: every class,
#   module and method of the stub exists in the gem and accepts every call of the stub signature
#   (positional arguments, keywords; the instrumentation registry of the stub: the loaded SDK,
#   required by `spec_helper`). CI checks it with the locked API (`Gemfile.lock`) and with the
#   minimal supported one (`gemfiles/opentelemetry_api_min.gemfile`, README "Requirements"); the
#   return values are checked by the specs of the OpenTelemetry tracer (real calls through the SDK).
RSpec.describe RedisQueuedLocks::Tracing::OpenTelemetry do
  # @param function [RBS::Types::Function] A signature of the stub.
  # @param method_object [Method,UnboundMethod] The method of the loaded API.
  # @return [Array<String>] The calls of the signature that the method does not accept.
  let(:call_mismatches) do
    lambda do |function, method_object|
      parameters = method_object.parameters
      kinds = parameters.map(&:first)
      required = kinds.count(:req)
      optional = kinds.count(:opt)
      keywords = parameters.filter_map { |kind, name| name if kind == :key || kind == :keyreq }
      required_keywords = parameters.filter_map { |kind, name| name if kind == :keyreq }
      stub_required = function.required_positionals.size + function.trailing_positionals.size
      stub_keywords = function.required_keywords.keys + function.optional_keywords.keys

      mismatches = []
      mismatches << "requires #{required} positional arguments" if required > stub_required
      unless kinds.include?(:rest) ||
             (!function.rest_positionals &&
              stub_required + function.optional_positionals.size <= required + optional)
        mismatches << "accepts #{required + optional} positional arguments at most"
      end
      unless kinds.include?(:keyrest)
        (stub_keywords - keywords).each { |name| mismatches << "has no keyword `#{name}:`" }
      end
      (required_keywords - function.required_keywords.keys).each do |name|
        mismatches << "requires the keyword `#{name}:`"
      end
      mismatches
    end
  end

  # @param rbs_source [String] The stub (RBS declarations of the API).
  # @return [Hash<Symbol,Array<String>>]
  #   Format: { checked: [the checked methods], mismatches: [what the loaded API lacks] }
  let(:check_stub) do
    lambda do |rbs_source|
      _, _, declarations = RBS::Parser.parse_signature(rbs_source)
      checked = []
      mismatches = []

      check_declaration = lambda do |declaration, namespace|
        constant_name = [namespace, declaration.name.to_s].compact.join('::')
        next mismatches << "#{constant_name}: no such constant" unless
          Object.const_defined?(constant_name)

        owner = Object.const_get(constant_name)
        stub_class = declaration.is_a?(RBS::AST::Declarations::Class)
        unless owner.is_a?(Module) && owner.is_a?(Class) == stub_class
          next mismatches << "#{constant_name}: not a #{stub_class ? 'class' : 'module'}"
        end

        declaration.members.each do |member|
          case member
          when RBS::AST::Declarations::Class, RBS::AST::Declarations::Module
            check_declaration.call(member, constant_name)
          when RBS::AST::Members::MethodDefinition
            singleton = member.kind != :instance
            method_name = "#{constant_name}#{singleton ? '.' : '#'}#{member.name}"
            checked << method_name
            method_object =
              if singleton
                owner.method(member.name) if owner.respond_to?(member.name)
              elsif owner.method_defined?(member.name) ||
                    owner.private_method_defined?(member.name)
                owner.instance_method(member.name)
              end
            next mismatches << "#{method_name}: no such method" unless method_object

            member.overloads.each do |overload|
              function = overload.method_type.type
              next unless function.is_a?(RBS::Types::Function)

              call_mismatches.call(function, method_object).each do |mismatch|
                mismatches << "#{method_name}: #{mismatch}"
              end
            end
          end
        end
      end
      declarations.each { |declaration| check_declaration.call(declaration, nil) }

      { checked:, mismatches: }
    end
  end

  specify 'the API stub (sig/vendor/opentelemetry.rbs) matches the loaded opentelemetry-api' do
    stub = File.read(File.expand_path('../../sig/vendor/opentelemetry.rbs', __dir__))
    result = check_stub.call(stub)

    aggregate_failures "opentelemetry-api #{Gem.loaded_specs['opentelemetry-api'].version}" do
      # NOTE: the stub is read (the methods of the adapter are checked)
      expect(result[:checked]).to include(
        'OpenTelemetry.tracer_provider',
        'OpenTelemetry::Context.attach',
        'OpenTelemetry::Trace::Tracer#start_span',
        'OpenTelemetry::Trace::Tracer#start_root_span',
        'OpenTelemetry::Trace::Link#initialize',
        'OpenTelemetry::Trace::Span#record_exception',
        'OpenTelemetry::Trace::Status.error',
        'OpenTelemetry::Instrumentation.registry',
        'OpenTelemetry::Instrumentation::Registry#register'
      )
      expect(result[:mismatches]).to eq([])
    end
  end

  specify 'the check of the stub: missing constants, methods, keywords and positional arguments' do
    result = check_stub.call(<<~RBS)
      module OpenTelemetry
        module Trace
          class Tracer
            def start_root_span: (String name, ?parent: untyped) -> untyped
            def start_span: () -> untyped
            def stop_span: () -> untyped
          end

          class Link
            def initialize: (untyped span_context, untyped attributes, untyped extra) -> void
          end

          module Status
          end

          class MissingClass
          end
        end
      end
    RBS

    expect(result[:mismatches]).to contain_exactly(
      'OpenTelemetry::Trace::Tracer#start_root_span: has no keyword `parent:`',
      'OpenTelemetry::Trace::Tracer#start_span: requires 1 positional arguments',
      'OpenTelemetry::Trace::Tracer#stop_span: no such method',
      'OpenTelemetry::Trace::Link#initialize: accepts 2 positional arguments at most',
      'OpenTelemetry::Trace::Status: not a module',
      'OpenTelemetry::Trace::MissingClass: no such constant'
    )
  end
end
