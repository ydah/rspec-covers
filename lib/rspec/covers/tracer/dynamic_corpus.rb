# frozen_string_literal: true

module RSpec
  module Covers
    module Tracer
      class DynamicCorpus
        def initialize
          @documents = {}
        end

        def record(example_id, labels)
          @documents[example_id] = labels.tally
        end

        def score(example_id, label)
          counts = @documents.fetch(example_id, {})
          max_count = counts.values.max.to_f
          return 0.0 unless max_count.positive?

          term_frequency = counts.fetch(label, 0) / max_count
          term_frequency * inverse_document_frequency(label)
        end

        def normalize(example_id, labels)
          raw_scores = labels.to_h { |label| [label, score(example_id, label)] }
          max_score = raw_scores.values.max.to_f
          return raw_scores.transform_values { 0.0 } unless max_score.positive?

          raw_scores.transform_values { |value| value / max_score }
        end

        private

        def inverse_document_frequency(label)
          total = @documents.length
          document_frequency = @documents.values.count { |counts| counts.key?(label) }

          Math.log((1.0 + total) / (1.0 + document_frequency)) + 1.0
        end
      end
    end
  end
end
