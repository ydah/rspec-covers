# frozen_string_literal: true

require_relative "../production_inventory"
require_relative "dynamic"
require_relative "dynamic_corpus"
require_relative "lcba"
require_relative "nc"
require_relative "ncc"
require_relative "suggestion"

module RSpec
  module Covers
    module Tracer
      class Composite
        STRATEGIES = {
          nc: NC,
          ncc: NCC,
          lcba: LCBA,
          dynamic: Dynamic
        }.freeze

        def initialize(config, corpus: nil)
          @config = config
          @inventory = ProductionInventory.new(config)
          @corpus = corpus
        end

        def suggest(example:, call_log:, executed_locations:, corpus: @corpus, limit: @config.suggestion_limit)
          candidates = candidates_for(call_log, executed_locations)
          return [] if candidates.empty?

          weighted_scores = Hash.new(0.0)
          reasons = Hash.new { |hash, key| hash[key] = [] }

          STRATEGIES.each do |name, strategy_class|
            weight = @config.suggestion_weights.fetch(name, 1.0).to_f
            next if weight.zero?

            strategy_scores = strategy_class.new.score(
              example: example,
              call_log: call_log,
              candidates: candidates,
              corpus: corpus
            )

            strategy_scores.each do |label, score|
              next unless score.positive?

              weighted_scores[label] += score * weight
              reasons[label] << name
            end
          end

          ranked = weighted_scores.sort_by { |_, score| -score }
          ranked = ranked.first(limit) if limit

          ranked.map do |label, score|
            Suggestion.new(label: label, score: score, reasons: reasons[label])
          end
        end

        private

        def candidates_for(call_log, executed_locations)
          labels = call_log&.labels || []
          candidates = @inventory.methods_by_label(labels)
          candidates += @inventory.methods_for_locations(executed_locations)
          candidates.uniq(&:label)
        end
      end
    end
  end
end
