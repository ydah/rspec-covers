# frozen_string_literal: true

module RSpec
  module Covers
    MethodEntry = Struct.new(:label, :file, :line, :region, keyword_init: true) do
      def include?(location)
        region.include?(location)
      end

      def to_h
        {
          label: label,
          file: file,
          line: line
        }
      end
    end
  end
end
