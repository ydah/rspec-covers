# frozen_string_literal: true

require "coverage"

require_relative "../code_location"

module RSpec
  module Covers
    module Probe
      class CoverageProbe
        def initialize(config)
          @config = config
          @started = false
        end

        def start
          return if @started

          Coverage.start(lines: true) unless Coverage.running?
          @started = true
        end

        def snapshot
          start
          normalize(Coverage.peek_result)
        end

        def difference(before_snapshot, after_snapshot)
          after_snapshot.each_with_object(Set.new) do |(file, lines), executed|
            next unless @config.production_file?(file)

            previous = before_snapshot.fetch(file, [])
            lines.each_with_index do |count, index|
              next unless count && count > previous.fetch(index, 0).to_i

              executed << CodeLocation.new(file: file, line: index + 1)
            end
          end
        end

        private

        def normalize(raw_result)
          raw_result.each_with_object({}) do |(file, payload), normalized|
            normalized[File.expand_path(file)] = lines_for(payload)
          end
        end

        def lines_for(payload)
          return payload if payload.is_a?(Array)

          payload[:lines] || payload["lines"] || []
        end
      end
    end
  end
end
