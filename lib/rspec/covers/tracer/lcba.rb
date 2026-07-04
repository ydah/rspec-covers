# frozen_string_literal: true

module RSpec
  module Covers
    module Tracer
      class LCBA
        def score(call_log:, candidates:, **)
          labels = call_log&.labels_before_expectations || []

          candidates.each_with_object({}) do |candidate, scores|
            scores[candidate.label] = labels.include?(candidate.label) ? 1.0 : 0.0
          end
        end
      end
    end
  end
end
