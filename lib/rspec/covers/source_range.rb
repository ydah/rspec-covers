# frozen_string_literal: true

module RSpec
  module Covers
    module SourceRange
      module_function

      def last_line(callable)
        ast_last_line(callable) || method_source_last_line(callable)
      end

      def ast_last_line(callable)
        return unless defined?(RubyVM::AbstractSyntaxTree)

        RubyVM::AbstractSyntaxTree.of(callable).last_lineno
      rescue ArgumentError, RuntimeError, TypeError
        nil
      end

      def method_source_last_line(callable)
        source_location = callable.source_location
        return unless source_location

        require "method_source"
        return unless callable.respond_to?(:source)

        source_location.last + callable.source.lines.length - 1
      rescue LoadError, ArgumentError
        nil
      rescue StandardError => error
        raise unless defined?(MethodSource::SourceNotFoundError) && error.is_a?(MethodSource::SourceNotFoundError)

        nil
      end
    end
  end
end
