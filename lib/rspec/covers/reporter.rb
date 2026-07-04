# frozen_string_literal: true

require "fileutils"
require "json"

require_relative "declaration_validation"
require_relative "production_inventory"
require_relative "tracer/composite"
require_relative "tracer/dynamic_corpus"

module RSpec
  module Covers
    ExampleResult = Struct.new(
      :id,
      :file,
      :line,
      :description,
      :verdict,
      :suggestions,
      :declaration_validation,
      :declaration,
      :example,
      :call_log,
      :executed_locations,
      :measured_locations,
      :unchecked_locations,
      keyword_init: true
    ) do
      def risky?
        verdict.risky?
      end

      def to_h
        {
          id: id,
          file: file,
          line: line,
          description: description,
          verdict: verdict.to_h,
          suggestions: suggestions.map(&:to_h),
          declaration_validation: declaration_validation&.to_h,
          measured_locations: Array(measured_locations).map(&:to_h),
          unchecked_locations: Array(unchecked_locations).map(&:to_h),
          declaration: {
            covers: declaration.covers.map(&:to_h),
            uses: declaration.uses.map(&:to_h),
            unresolved: declaration.unresolved.map(&:to_s)
          }
        }
      end
    end

    class Reporter
      attr_reader :results

      def initialize
        @results = []
      end

      def record(result)
        results << result
      end

      def risky_results
        results.select(&:risky?)
      end

      def suggestions
        results.flat_map do |result|
          result.suggestions.map { |suggestion| [result, suggestion] }
        end
      end

      def declared_regions
        results.flat_map { |result| result.declaration.covers }
      end

      def finalize_suggestions(config)
        return unless config.suggest || config.validate_declarations

        corpus = Tracer::DynamicCorpus.new
        results.each do |result|
          corpus.record(result.id, result.call_log.labels) if result.call_log
        end

        finalize_declaration_validations(config, corpus)
        return unless config.suggest

        results.each do |result|
          next unless result.example
          next if result.declaration.declared?

          result.suggestions = Tracer::Composite.new(config, corpus: corpus).suggest(
            example: result.example,
            call_log: result.call_log,
            executed_locations: result.executed_locations || []
          )
        end
      end

      def validation_warnings
        results.select do |result|
          validation = result.declaration_validation
          validation && !validation.valid?
        end
      end

      def orphan_methods
        ProductionInventory.new(RSpec::Covers.configuration).orphan_methods(declared_regions)
      end

      def to_h
        orphans = orphan_methods

        {
          version: VERSION,
          summary: {
            examples: results.length,
            risky: risky_results.length,
            suggestions: suggestions.length,
            declaration_warnings: validation_warnings.length,
            orphan_methods: orphans.length
          },
          orphan_methods: orphans.map(&:to_h),
          examples: results.map(&:to_h)
        }
      end

      def write_json(path)
        return unless path

        FileUtils.mkdir_p(File.dirname(path))
        File.write(path, JSON.pretty_generate(to_h))
      end

      private

      def finalize_declaration_validations(config, corpus)
        results.each do |result|
          next unless result.example
          next unless result.declaration.declared?

          result.declaration_validation = validation_for(result, config, corpus)
        end
      end

      def validation_for(result, config, corpus)
        suggestions = Tracer::Composite.new(config, corpus: corpus).suggest(
          example: result.example,
          call_log: result.call_log,
          executed_locations: result.executed_locations || [],
          limit: nil
        )

        DeclarationValidator.new(config).call(
          declaration: result.declaration,
          suggestions: suggestions
        )
      end
    end
  end
end
