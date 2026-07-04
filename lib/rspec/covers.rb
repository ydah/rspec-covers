# frozen_string_literal: true

require "set"

require_relative "covers/version"

module RSpec
  module Covers
    class Error < StandardError; end

    class << self
      attr_writer :configuration, :reporter

      def configuration
        @configuration ||= Configuration.new
      end

      def configure(rspec_config = nil)
        yield configuration if block_given?

        Integration.install!(rspec_config) if rspec_config
        configuration
      end

      def install!(rspec_config)
        Integration.install!(rspec_config)
      end

      def installed?
        @installed == true
      end

      def mark_installed!
        @installed = true
      end

      def reporter
        @reporter ||= Reporter.new
      end

      def coverage_probe
        @coverage_probe ||= Probe::CoverageProbe.new(configuration)
      end

      def call_log_probe
        @call_log_probe ||= Probe::CallLogProbe.new(configuration)
      end

      def dynamic_corpus
        @dynamic_corpus ||= Tracer::DynamicCorpus.new
      end

      def run_example(example)
        Thread.current[:rspec_covers_expectation_object_ids] = []
        before_snapshot = coverage_probe.snapshot
        call_log_probe.start_example if call_log_enabled?

        example.run
      ensure
        call_log = call_log_enabled? ? call_log_probe.stop_example : Probe::CallLog.new(calls: [], returns_by_object_id: {})
        executed = coverage_probe.difference(before_snapshot || {}, coverage_probe.snapshot)
        process_example(example, executed, call_log) if example
        Thread.current[:rspec_covers_expectation_object_ids] = nil
      end

      def record_expectation_actual(actual)
        ids = Thread.current[:rspec_covers_expectation_object_ids]
        ids << actual.__id__ if ids
        call_log_probe.record_expectation(actual) if call_log_enabled?
      end

      def process_example(example, executed_locations, call_log)
        declaration = Declaration.from_example(example, configuration)
        dynamic_corpus.record(example.id, call_log.labels) if configuration.suggest || configuration.validate_declarations
        measured_locations = measured_locations(executed_locations, declaration, call_log)
        verdict = StrictVerdict.call(
          executed_locations: measured_locations,
          declaration: declaration,
          config: configuration
        )
        example.metadata[:rspec_covers_risky] = verdict.risky?
        suggestions = suggestions_for(example, declaration, call_log, executed_locations)
        validation = validation_for(example, declaration, call_log, executed_locations)
        unchecked_locations = unchecked_locations_for(executed_locations, measured_locations)

        reporter.record(
          ExampleResult.new(
            id: example.id,
            file: example.metadata[:file_path],
            line: example.metadata[:line_number],
            description: example.full_description,
            verdict: verdict,
            suggestions: suggestions,
            declaration_validation: validation,
            declaration: declaration,
            example: example,
            call_log: call_log,
            executed_locations: executed_locations,
            measured_locations: measured_locations,
            unchecked_locations: unchecked_locations
          )
        )

        emit_warning(example, verdict, suggestions, validation)
        raise StrictCoverageError, verdict if fail_risky?(verdict, example)
      end

      def reset!
        @configuration = Configuration.new
        @reporter = Reporter.new
        @coverage_probe = nil
        @call_log_probe = nil
        @dynamic_corpus = nil
        @installed = false
      end

      private

      def call_log_enabled?
        configuration.suggest || configuration.mode == :checked || configuration.validate_declarations
      end

      def measured_locations(executed_locations, declaration, call_log)
        return executed_locations unless configuration.mode == :checked

        CheckedCoverage.new(configuration).filter(
          executed_locations: executed_locations,
          call_log: call_log,
          expectation_object_ids: Thread.current[:rspec_covers_expectation_object_ids] || []
        )
      end

      def suggestions_for(example, declaration, call_log, executed_locations)
        return [] unless configuration.suggest
        return [] if declaration.declared?

        Tracer::Composite.new(configuration).suggest(
          example: example,
          call_log: call_log,
          executed_locations: executed_locations,
          corpus: dynamic_corpus
        )
      end

      def validation_for(example, declaration, call_log, executed_locations)
        return unless configuration.validate_declarations
        return unless declaration.declared?

        suggestions = Tracer::Composite.new(configuration).suggest(
          example: example,
          call_log: call_log,
          executed_locations: executed_locations,
          corpus: dynamic_corpus,
          limit: nil
        )

        DeclarationValidator.new(configuration).call(
          declaration: declaration,
          suggestions: suggestions
        )
      end

      def unchecked_locations_for(executed_locations, measured_locations)
        return [] unless configuration.mode == :checked

        Set.new(executed_locations).subtract(measured_locations).to_a
      end

      def fail_risky?(verdict, example)
        verdict.risky? && configuration.risky == :fail && example.exception.nil?
      end

      def emit_warning(example, verdict, suggestions, validation)
        messages = []
        messages << verdict.message if verdict.reason == :undeclared_example && configuration.undeclared == :warn

        suggestions.each do |suggestion|
          messages << "#{example.metadata[:file_path]}:#{example.metadata[:line_number]} " \
                      "suggestion: covers: #{suggestion.label.inspect} " \
                      "(score #{suggestion.score.round(2)}: #{suggestion.reasons.join(" + ")})"
        end

        if validation && !validation.valid?
          messages << "#{example.metadata[:file_path]}:#{example.metadata[:line_number]} " \
                      "covers declaration has weak traceability evidence: " \
                      "#{validation.unsupported_labels.join(", ")}"
        end

        messages.each { |message| rspec_message(message) }
      end

      def rspec_message(message)
        if defined?(::RSpec) && ::RSpec.respond_to?(:configuration)
          ::RSpec.configuration.reporter.message(message)
        else
          warn message
        end
      end
    end
  end
end

require_relative "covers/configuration"
require_relative "covers/code_location"
require_relative "covers/method_label"
require_relative "covers/source_range"
require_relative "covers/metadata_reader"
require_relative "covers/declaration"
require_relative "covers/declaration_validation"
require_relative "covers/method_entry"
require_relative "covers/probe/coverage_probe"
require_relative "covers/probe/call_log_probe"
require_relative "covers/strict_verdict"
require_relative "covers/checked_coverage"
require_relative "covers/static_method_scanner"
require_relative "covers/production_inventory"
require_relative "covers/tracer/composite"
require_relative "covers/reporter"
require_relative "covers/integration"
require_relative "covers/formatter"
require_relative "covers/evaluation"

module Rspec
  Covers = ::RSpec::Covers unless const_defined?(:Covers, false)
end
