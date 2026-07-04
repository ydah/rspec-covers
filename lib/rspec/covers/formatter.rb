# frozen_string_literal: true

require "json"

module RSpec
  module Covers
    class Formatter
      ::RSpec::Core::Formatters.register self, :example_finished, :dump_summary if defined?(::RSpec::Core::Formatters)

      def initialize(output)
        @output = output
      end

      def dump_summary(_notification)
        reporter = RSpec::Covers.reporter
        return if reporter.results.empty?

        @output.puts "\nrspec-covers:"
        @output.puts "  risky examples: #{reporter.risky_results.length}"
        @output.puts "  declaration warnings: #{reporter.validation_warnings.length}"
        @output.puts "  suggestions: #{reporter.suggestions.length}"

        reporter.risky_results.each do |result|
          @output.puts "  risky: #{result.file}:#{result.line} #{result.description}"
          result.verdict.grouped_evidence(limit: 5).each do |evidence|
            @output.puts "    #{evidence[:file]}:#{evidence[:lines].join(",")}"
            @output.puts "      methods: #{evidence[:methods].join(", ")}" if evidence[:methods].any?
            @output.puts "      note: #{evidence[:note]}" if evidence[:note]
          end
        end

        reporter.validation_warnings.each do |result|
          validation = result.declaration_validation
          @output.puts "  declaration warning: #{result.file}:#{result.line} #{result.description}"
          @output.puts "    weak: #{validation.unsupported_labels.join(", ")}"
        end

        reporter.results.each do |result|
          next if Array(result.unchecked_locations).empty?

          @output.puts colorize("  unchecked: #{result.file}:#{result.line} #{result.description}", 33)
          result.unchecked_locations.group_by(&:file).each do |file, locations|
            @output.puts colorize("    #{file}:#{locations.map(&:line).sort.join(",")}", 33)
          end
        end
      end

      def example_finished(notification)
        return unless RSpec::Covers.configuration.json_events

        result = RSpec::Covers.reporter.results.find { |item| item.id == notification.example.id }
        return unless result

        @output.puts JSON.generate(type: "rspec_covers.example", example: result.to_h)
      end

      private

      def colorize(text, code)
        return text unless color_enabled?

        "\e[#{code}m#{text}\e[0m"
      end

      def color_enabled?
        defined?(::RSpec) && ::RSpec.respond_to?(:configuration) && ::RSpec.configuration.color_enabled?
      end
    end
  end
end
