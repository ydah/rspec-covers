# frozen_string_literal: true

require "minitest"
require "rspec/covers"

module Minitest
  module Covers
    class ExampleAdapter
      attr_reader :metadata, :full_description

      def initialize(test)
        @test = test
        file, line = source_location
        @metadata = test.class.rspec_covers_metadata_for(test.name).merge(
          id: id,
          file_path: file,
          line_number: line
        )
        @full_description = "#{test.class}##{test.name}"
      end

      def id
        "#{@test.class}##{@test.name}"
      end

      def exception
        @test.failures.first if @test.respond_to?(:failures)
      end

      private

      def source_location
        @test.method(@test.name).source_location || ["(unknown)", 0]
      rescue NameError
        ["(unknown)", 0]
      end
    end

    module ClassMethods
      def covers(*items, target: nil)
        rspec_covers_metadata_store[metadata_key(target)][:covers].concat(items)
      end

      def uses(*items, target: nil)
        rspec_covers_metadata_store[metadata_key(target)][:uses].concat(items)
      end

      def rspec_covers_metadata_for(test_name)
        metadata = superclass.respond_to?(:rspec_covers_metadata_for) ? superclass.rspec_covers_metadata_for(nil) : base_metadata
        own = rspec_covers_metadata_store.fetch(:__class__, base_metadata)
        method_metadata = rspec_covers_metadata_store.fetch(metadata_key(test_name), base_metadata)

        merge_metadata(metadata, own, method_metadata)
      end

      private

      def rspec_covers_metadata_store
        @rspec_covers_metadata_store ||= Hash.new { |hash, key| hash[key] = base_metadata }
      end

      def metadata_key(test_name)
        test_name&.to_sym || :__class__
      end

      def base_metadata
        { covers: [], uses: [] }
      end

      def merge_metadata(*items)
        {
          covers: items.flat_map { |item| item[:covers] },
          uses: items.flat_map { |item| item[:uses] }
        }
      end
    end

    module InstanceMethods
      def assert(test, msg = nil)
        RSpec::Covers.record_expectation_actual(test)
        super
      end

      def before_setup
        Thread.current[:rspec_covers_expectation_object_ids] = []
        @rspec_covers_before_snapshot = RSpec::Covers.coverage_probe.snapshot
        RSpec::Covers.call_log_probe.start_example if call_log_enabled?
        super
      end

      def after_teardown
        super
      ensure
        begin
          call_log = call_log_enabled? ? RSpec::Covers.call_log_probe.stop_example : empty_call_log
          after_snapshot = RSpec::Covers.coverage_probe.snapshot
          executed = RSpec::Covers.coverage_probe.difference(@rspec_covers_before_snapshot || {}, after_snapshot)

          RSpec::Covers.process_example(ExampleAdapter.new(self), executed, call_log)
        ensure
          Thread.current[:rspec_covers_expectation_object_ids] = nil
        end
      end

      private

      def call_log_enabled?
        config = RSpec::Covers.configuration
        config.suggest || config.mode == :checked || config.validate_declarations
      end

      def empty_call_log
        RSpec::Covers::Probe::CallLog.new(calls: [], returns_by_object_id: {})
      end
    end

    module_function

    def configure
      yield RSpec::Covers.configuration if block_given?
      install!
      RSpec::Covers.configuration
    end

    def install!
      return if @installed

      ::Minitest::Test.extend(ClassMethods)
      ::Minitest::Test.prepend(InstanceMethods)
      @installed = true
    end
  end
end
