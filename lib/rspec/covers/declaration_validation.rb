# frozen_string_literal: true

require "set"

module RSpec
  module Covers
    DeclarationValidation = Struct.new(
      :valid,
      :declared_labels,
      :supported_labels,
      :unsupported_labels,
      :suggestions,
      keyword_init: true
    ) do
      def valid?
        valid
      end

      def to_h
        {
          valid: valid?,
          declared_labels: declared_labels,
          supported_labels: supported_labels,
          unsupported_labels: unsupported_labels,
          suggestions: suggestions.map(&:to_h)
        }
      end
    end

    class DeclarationValidator
      def initialize(config)
        @config = config
      end

      def call(declaration:, suggestions:)
        declared_labels = declaration.covers.map(&:label).uniq
        return empty_validation if declared_labels.empty?

        scores = suggestions.to_h { |suggestion| [suggestion.label, suggestion.score] }
        supported = declared_labels.select { |label| scores.fetch(label, 0.0) >= @config.validation_threshold }
        unsupported = declared_labels - supported

        DeclarationValidation.new(
          valid: unsupported.empty?,
          declared_labels: declared_labels,
          supported_labels: supported,
          unsupported_labels: unsupported,
          suggestions: suggestions
        )
      end

      private

      def empty_validation
        DeclarationValidation.new(
          valid: true,
          declared_labels: [],
          supported_labels: [],
          unsupported_labels: [],
          suggestions: []
        )
      end
    end
  end
end
