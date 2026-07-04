# frozen_string_literal: true

require "set"

require_relative "production_inventory"

module RSpec
  module Covers
    class StrictVerdict
      attr_reader :risky, :reason, :undeclared_locations, :declaration

      def initialize(risky:, reason:, undeclared_locations:, declaration:)
        @risky = risky
        @reason = reason
        @undeclared_locations = undeclared_locations
        @declaration = declaration
      end

      def risky?
        risky
      end

      def clean?
        !risky?
      end

      def message
        case reason
        when :undeclared_example
          "rspec-covers: example executed production code without covers metadata"
        when :strict_miss
          "rspec-covers: example executed production code outside covers/uses metadata"
        else
          "rspec-covers: clean"
        end
      end

      def grouped_evidence(limit: 10, config: RSpec::Covers.configuration)
        undeclared_locations.group_by(&:file).flat_map do |file, locations|
          lines = locations.map(&:line).sort.take(limit)
          methods = ProductionInventory.new(config).methods_for_locations(locations)
          [{
            file: file,
            lines: lines,
            methods: methods.map(&:label),
            note: "coverage from threads spawned inside the example may be included"
          }]
        end
      end

      def to_h
        {
          risky: risky?,
          reason: reason,
          undeclared_locations: undeclared_locations.map(&:to_h),
          evidence: grouped_evidence
        }
      end

      def self.call(executed_locations:, declaration:, config:)
        executed_locations = Set.new(executed_locations)

        if !declaration.declared?
          risky = config.undeclared == :risky && executed_locations.any?
          return new(
            risky: risky,
            reason: executed_locations.any? ? :undeclared_example : :clean,
            undeclared_locations: executed_locations,
            declaration: declaration
          )
        end

        allowed = declaration.locations
        misses = executed_locations.reject { |location| allowed.include?(location) }.to_set

        new(
          risky: config.strict && misses.any?,
          reason: misses.any? ? :strict_miss : :clean,
          undeclared_locations: misses,
          declaration: declaration
        )
      end
    end

    class StrictCoverageError < Error
      attr_reader :verdict

      def initialize(verdict)
        @verdict = verdict
        super(build_message(verdict))
      end

      private

      def build_message(verdict)
        evidence = verdict.grouped_evidence.flat_map do |item|
          lines = ["  #{item[:file]}:#{item[:lines].join(",")}"]
          lines << "    methods: #{item[:methods].join(", ")}" if item[:methods].any?
          lines << "    note: #{item[:note]}" if item[:note]
          lines
        end

        ([verdict.message] + evidence).join("\n")
      end
    end
  end
end
