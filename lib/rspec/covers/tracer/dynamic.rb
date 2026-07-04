# frozen_string_literal: true

module RSpec
  module Covers
    module Tracer
      class Dynamic
        def score(example:, call_log:, candidates:, corpus: nil, **)
          return corpus_score(example, candidates, corpus) if corpus

          counts = call_log&.labels&.tally || {}
          max_count = counts.values.max.to_f

          candidates.each_with_object({}) do |candidate, scores|
            scores[candidate.label] = max_count.positive? ? counts.fetch(candidate.label, 0) / max_count : 0.0
          end
        end

        private

        def corpus_score(example, candidates, corpus)
          labels = candidates.map(&:label)
          corpus.normalize(example.id, labels)
        end
      end
    end
  end
end
