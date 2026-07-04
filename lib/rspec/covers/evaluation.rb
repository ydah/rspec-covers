# frozen_string_literal: true

require "json"
require "set"

module RSpec
  module Covers
    class Evaluation
      def self.evaluate(ground_truth_path:, predictions_path:)
        new(
          ground_truth: JSON.parse(File.read(ground_truth_path)),
          predictions: JSON.parse(File.read(predictions_path))
        ).evaluate
      end

      def initialize(ground_truth:, predictions:)
        @targets = ground_truth.fetch("targets", {})
        @ground_truth = normalize_ground_truth(ground_truth)
        @predictions = normalize_predictions(predictions)
      end

      def evaluate
        result = {
          traceability: traceability_metrics,
          examples: @ground_truth.length
        }
        strict = strict_metrics
        seeded = seeded_strict_metrics
        checked = checked_metrics
        result[:strict] = strict if strict
        result[:seeded_strict] = seeded if seeded
        result[:checked] = checked if checked
        result[:targets] = target_metrics(result) if @targets.any?
        result
      end

      private

      def traceability_metrics
        totals = @ground_truth.each_with_object({ tp: 0, predicted: 0, actual: 0, applicable: 0 }) do |(id, labels), memo|
          predicted = @predictions.fetch(id, Set.new)
          memo[:tp] += (labels & predicted).length
          memo[:predicted] += predicted.length
          memo[:actual] += labels.length
          memo[:applicable] += 1 if predicted.any?
        end

        precision = ratio(totals[:tp], totals[:predicted])
        recall = ratio(totals[:tp], totals[:actual])

        {
          precision: precision,
          recall: recall,
          f1: precision + recall > 0 ? (2 * precision * recall / (precision + recall)) : 0.0,
          applicability: ratio(totals[:applicable], @ground_truth.length)
        }
      end

      def normalize_ground_truth(raw)
        @ground_truth_raw = raw.fetch("examples", raw)

        if @ground_truth_raw.is_a?(Array)
          @ground_truth_raw.each_with_object({}) do |example, normalized|
            normalized[example.fetch("id")] = Set.new(Array(example["covers"] || example["labels"]))
          end
        else
          @ground_truth_raw.each_with_object({}) do |(id, labels), normalized|
            normalized[id] = Set.new(Array(labels))
          end
        end
      end

      def normalize_predictions(raw)
        @prediction_examples = raw.fetch("examples", [])

        @prediction_examples.each_with_object({}) do |example, normalized|
          id = example.fetch("id")
          labels = example.fetch("suggestions", []).map { |suggestion| suggestion.fetch("label") }
          normalized[id] = Set.new(labels)
        end
      end

      def strict_metrics
        pairs = comparable_examples("risky") do |truth, prediction|
          [truth.fetch("risky"), prediction.fetch("verdict").fetch("risky")]
        end
        return if pairs.empty?

        binary_metrics(pairs)
      end

      def seeded_strict_metrics
        pairs = comparable_examples("risky") do |truth, prediction|
          next unless truth["seeded"]

          [truth.fetch("risky"), prediction.fetch("verdict").fetch("risky")]
        end
        return if pairs.empty?

        binary_metrics(pairs)
      end

      def checked_metrics
        pairs = comparable_examples("checked_locations") do |truth, prediction|
          [
            Set.new(Array(truth.fetch("checked_locations")).map { |location| location_key(location) }),
            Set.new(Array(prediction.fetch("measured_locations", [])).map { |location| location_key(location) })
          ]
        end
        return if pairs.empty?

        totals = pairs.each_with_object({ tp: 0, predicted: 0, actual: 0 }) do |(actual, predicted), memo|
          memo[:tp] += (actual & predicted).length
          memo[:predicted] += predicted.length
          memo[:actual] += actual.length
        end
        precision = ratio(totals[:tp], totals[:predicted])
        recall = ratio(totals[:tp], totals[:actual])

        {
          precision: precision,
          recall: recall,
          f1: precision + recall > 0 ? (2 * precision * recall / (precision + recall)) : 0.0,
          examples: pairs.length
        }
      end

      def comparable_examples(key)
        return [] unless @ground_truth_raw.is_a?(Array)

        predictions_by_id = @prediction_examples.to_h { |example| [example.fetch("id"), example] }

        @ground_truth_raw.filter_map do |truth|
          next unless truth.key?(key)

          prediction = predictions_by_id[truth.fetch("id")]
          next unless prediction

          yield truth, prediction
        end
      end

      def binary_metrics(pairs)
        totals = pairs.each_with_object({ tp: 0, fp: 0, fn: 0, tn: 0 }) do |(actual, predicted), memo|
          case [actual, predicted]
          when [true, true]
            memo[:tp] += 1
          when [false, true]
            memo[:fp] += 1
          when [true, false]
            memo[:fn] += 1
          when [false, false]
            memo[:tn] += 1
          end
        end

        precision = ratio(totals[:tp], totals[:tp] + totals[:fp])
        recall = ratio(totals[:tp], totals[:tp] + totals[:fn])

        {
          precision: precision,
          recall: recall,
          false_positive_rate: ratio(totals[:fp], totals[:fp] + totals[:tn]),
          examples: pairs.length
        }
      end

      def location_key(location)
        return location if location.is_a?(String)

        "#{location.fetch("file")}:#{location.fetch("line")}"
      end

      def target_metrics(result)
        @targets.each_with_object({}) do |(key, target), metrics|
          value = metric_value(result, key)
          metrics[key] = {
            target: target,
            actual: value,
            passed: !value.nil? && value >= target.to_f
          }
        end
      end

      def metric_value(result, key)
        section, metric = key.split(".", 2)
        return unless section && metric

        result.dig(section.to_sym, metric.to_sym)
      end

      def ratio(numerator, denominator)
        denominator.positive? ? numerator.to_f / denominator : 0.0
      end
    end
  end
end
