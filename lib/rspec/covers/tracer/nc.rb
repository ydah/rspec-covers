# frozen_string_literal: true

require_relative "tokenizer"

module RSpec
  module Covers
    module Tracer
      class NC
        def score(example:, candidates:, **)
          expected_names = names_from_example(example)

          candidates.each_with_object({}) do |candidate, scores|
            owner = candidate.label.split(/[.#]/).first
            scores[candidate.label] = expected_names.include?(owner) ? 1.0 : 0.0
          end
        end

        private

        def names_from_example(example)
          names = []
          described = example.metadata[:described_class]
          names << described.name if described.respond_to?(:name)

          file_path = example.metadata[:file_path]
          if file_path
            base = File.basename(file_path, "_spec.rb")
            names << base.split("_").map(&:capitalize).join
          end

          names.compact
        end
      end
    end
  end
end
