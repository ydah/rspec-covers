# frozen_string_literal: true

module RSpec
  module Covers
    module MetadataReader
      module_function

      def declarations_for(example, key)
        metadata_chain(example).flat_map do |metadata|
          metadata.key?(key) ? normalize(metadata[key]) : []
        end
      end

      def metadata_chain(example)
        groups = []
        current = example.metadata[:parent_example_group]

        while current
          groups << current
          current = current[:parent_example_group]
        end

        groups.reverse << example.metadata
      end

      def normalize(value)
        return [] if value.nil? || value == false
        return value.flat_map { |item| normalize(item) } if value.is_a?(Array)

        [value]
      end
    end
  end
end
