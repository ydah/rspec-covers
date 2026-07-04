# frozen_string_literal: true

require_relative "checked_coverage"
require_relative "declaration"
require_relative "probe/call_log_probe"
require_relative "probe/coverage_probe"
require_relative "reporter"
require_relative "strict_verdict"
require_relative "tracer/composite"

module RSpec
  module Covers
    module Integration
      module_function

      def install!(rspec_config)
        return if RSpec::Covers.installed?

        RSpec::Covers.mark_installed!
        install_expect_hook

        rspec_config.before(:suite) do
          RSpec::Covers.coverage_probe.start
        end

        rspec_config.around(:example) do |example|
          RSpec::Covers.run_example(example)
        end

        rspec_config.after(:suite) do
          RSpec::Covers.reporter.finalize_suggestions(RSpec::Covers.configuration)
          RSpec::Covers.reporter.write_json(RSpec::Covers.configuration.report_path)
        end
      end

      def install_expect_hook
        return unless defined?(::RSpec::Matchers)
        return if ::RSpec::Matchers.ancestors.include?(ExpectHook)

        ::RSpec::Matchers.prepend(ExpectHook)
      end
    end

    module ExpectHook
      def expect(actual = ::RSpec::Expectations::ExpectationTarget::UndefinedValue, &block)
        RSpec::Covers.record_expectation_actual(actual) unless actual.equal?(
          ::RSpec::Expectations::ExpectationTarget::UndefinedValue
        )

        super
      end
    end
  end
end
