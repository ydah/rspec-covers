# frozen_string_literal: true

require "set"

require_relative "../method_label"

module RSpec
  module Covers
    module Probe
      Call = Struct.new(:label, :file, :line, :event, keyword_init: true) do
        def to_h
          { label: label, file: file, line: line, event: event }
        end
      end

      Expectation = Struct.new(:actual_object_id, :call_index, keyword_init: true) do
        def to_h
          { actual_object_id: actual_object_id, call_index: call_index }
        end
      end

      class CallLog
        attr_reader :calls, :returns_by_object_id, :expectations

        def initialize(calls:, returns_by_object_id:, expectations: [])
          @calls = calls
          @returns_by_object_id = returns_by_object_id
          @expectations = expectations
        end

        def last_call
          calls.last
        end

        def calls_before_expectations
          expectations.filter_map do |expectation|
            next if expectation.call_index.to_i <= 0

            calls[expectation.call_index - 1]
          end
        end

        def labels_before_expectations
          calls_before_expectations.map(&:label).uniq
        end

        def labels
          calls.map(&:label)
        end

        def expectation_object_ids
          expectations.map(&:actual_object_id)
        end

        def return_labels_for(object_ids)
          object_ids.flat_map { |object_id| returns_by_object_id.fetch(object_id, []) }.uniq
        end
      end

      class CallLogProbe
        def initialize(config)
          @config = config
        end

        def start_example
          @calls = []
          @call_stack = []
          @expectations = []
          @returns_by_object_id = Hash.new { |hash, key| hash[key] = Set.new }
          @trace_point = TracePoint.new(:call, :return) { |trace_point| record(trace_point) }
          @trace_point.enable
        end

        def active?
          !@trace_point.nil?
        end

        def record_expectation(actual)
          return unless active?

          @expectations << Expectation.new(
            actual_object_id: actual.__id__,
            call_index: @calls.length
          )
        end

        def stop_example
          @trace_point&.disable

          CallLog.new(
            calls: @calls || [],
            returns_by_object_id: @returns_by_object_id || {},
            expectations: @expectations || []
          )
        ensure
          @trace_point = nil
          @calls = nil
          @call_stack = nil
          @expectations = nil
          @returns_by_object_id = nil
        end

        private

        def record(trace_point)
          return unless @config.production_file?(trace_point.path)

          case trace_point.event
          when :call
            call = Call.new(
              label: MethodLabel.from_trace_point(trace_point),
              file: File.expand_path(trace_point.path),
              line: trace_point.lineno,
              event: :call
            )
            @calls << call
            @call_stack << call
          when :return
            record_return(trace_point)
          end
        end

        def record_return(trace_point)
          call = @call_stack.pop
          return unless call

          @returns_by_object_id[trace_point.return_value.__id__] << call.label
        end
      end
    end
  end
end
