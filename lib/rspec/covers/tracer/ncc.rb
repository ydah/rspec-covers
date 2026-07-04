# frozen_string_literal: true

require "set"

require_relative "tokenizer"

module RSpec
  module Covers
    module Tracer
      class NCC
        def score(example:, candidates:, **)
          description_tokens = Tokenizer.call(example.full_description).to_set

          candidates.each_with_object({}) do |candidate, scores|
            candidate_tokens = Tokenizer.call(candidate.label).to_set
            overlap = description_tokens & candidate_tokens
            scores[candidate.label] = candidate_tokens.empty? ? 0.0 : overlap.length.to_f / candidate_tokens.length
          end
        end
      end
    end
  end
end
