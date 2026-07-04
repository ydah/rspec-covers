# frozen_string_literal: true

require "set"

require_relative "production_inventory"

module RSpec
  module Covers
    class CheckedCoverage
      def initialize(config)
        @inventory = ProductionInventory.new(config)
      end

      def filter(executed_locations:, call_log:, expectation_object_ids:)
        object_ids = (expectation_object_ids + call_log.expectation_object_ids).uniq
        return Set.new if object_ids.empty? && call_log.labels_before_expectations.empty?

        checked_labels = (call_log.return_labels_for(object_ids) + call_log.labels_before_expectations).uniq
        checked_locations = @inventory.methods_by_label(checked_labels).each_with_object(Set.new) do |entry, set|
          set.merge(entry.region.locations)
        end

        Set.new(executed_locations).select { |location| checked_locations.include?(location) }.to_set
      end
    end
  end
end
