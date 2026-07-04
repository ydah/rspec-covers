# frozen_string_literal: true

require "set"

module RSpec
  module Covers
    CodeLocation = Struct.new(:file, :line, keyword_init: true) do
      def initialize(file:, line:)
        super(file: File.expand_path(file), line: line.to_i)
      end

      def to_h
        { file: file, line: line }
      end
    end

    class CodeRegion
      attr_reader :file, :lines, :label

      def initialize(file:, lines:, label:)
        @file = File.expand_path(file)
        @lines = Set.new(lines.map(&:to_i))
        @label = label
      end

      def include?(location)
        file == File.expand_path(location.file) && lines.include?(location.line)
      end

      def locations
        lines.map { |line| CodeLocation.new(file: file, line: line) }.to_set
      end

      def to_h
        {
          file: file,
          lines: lines.to_a.sort,
          label: label
        }
      end

      def self.file(file, label: file)
        line_count = File.exist?(file) ? File.readlines(file).length : 0

        new(file: file, lines: 1..line_count, label: label)
      end
    end
  end
end
