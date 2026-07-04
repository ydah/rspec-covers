# frozen_string_literal: true

module RSpec
  module Covers
    module Tracer
      Suggestion = Struct.new(:label, :score, :reasons, keyword_init: true) do
        def to_h
          {
            label: label,
            score: score.round(4),
            reasons: reasons
          }
        end
      end
    end
  end
end
