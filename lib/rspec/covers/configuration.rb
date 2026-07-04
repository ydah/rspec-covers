# frozen_string_literal: true

require "pathname"

module RSpec
  module Covers
    class Configuration
      VALID_MODES = %i[executed checked].freeze
      VALID_UNDECLARED_POLICIES = %i[ignore warn risky].freeze
      VALID_RISKY_POLICIES = %i[fail report].freeze

      attr_accessor :strict, :allowlist, :suggest, :root, :production_paths,
                    :suggestion_weights, :report_path, :suggestion_limit,
                    :validate_declarations, :validation_threshold,
                    :json_events

      def initialize
        @strict = false
        @mode = :executed
        @undeclared = :ignore
        @allowlist = []
        @suggest = false
        @root = Dir.pwd
        @production_paths = %w[app lib]
        @suggestion_weights = {
          nc: 1.0,
          ncc: 1.0,
          lcba: 1.0,
          dynamic: 1.0
        }
        @suggestion_limit = 3
        @report_path = nil
        @validate_declarations = true
        @validation_threshold = 0.2
        @risky = :fail
        @json_events = false
      end

      attr_reader :mode, :undeclared, :risky

      def mode=(value)
        normalized = value.to_sym
        unless VALID_MODES.include?(normalized)
          raise ArgumentError, "mode must be one of #{VALID_MODES.join(", ")}"
        end

        @mode = normalized
      end

      def undeclared=(value)
        normalized = value.to_sym
        unless VALID_UNDECLARED_POLICIES.include?(normalized)
          raise ArgumentError, "undeclared must be one of #{VALID_UNDECLARED_POLICIES.join(", ")}"
        end

        @undeclared = normalized
      end

      def risky=(value)
        normalized = value.to_sym
        unless VALID_RISKY_POLICIES.include?(normalized)
          raise ArgumentError, "risky must be one of #{VALID_RISKY_POLICIES.join(", ")}"
        end

        @risky = normalized
      end

      def production_file?(path)
        absolute = File.expand_path(path)
        return false unless absolute.start_with?("#{expanded_root}#{File::SEPARATOR}")
        return false unless File.extname(absolute) == ".rb"

        relative = relative_path(absolute)
        return false if relative.start_with?("spec/", "test/", "tmp/", ".")
        return false if allowlisted?(absolute)

        production_paths.any? { |pattern| production_path_match?(relative, pattern) }
      end

      def production_files
        production_paths.flat_map { |path| files_for_production_path(path) }
                        .map { |path| File.expand_path(path) }
                        .select { |path| production_file?(path) }
                        .uniq
      end

      def allowlisted?(path)
        absolute = File.expand_path(path)
        relative = relative_path(absolute)

        Array(allowlist).any? do |pattern|
          expanded = File.expand_path(pattern.to_s, expanded_root)

          File.fnmatch?(pattern.to_s, relative, File::FNM_PATHNAME | File::FNM_EXTGLOB) ||
            File.fnmatch?(expanded, absolute, File::FNM_PATHNAME | File::FNM_EXTGLOB)
        end
      end

      def relative_path(path)
        Pathname.new(File.expand_path(path)).relative_path_from(Pathname.new(expanded_root)).to_s
      rescue ArgumentError
        File.expand_path(path)
      end

      private

      def expanded_root
        File.expand_path(root)
      end

      def production_path_match?(relative, pattern)
        pattern = pattern.to_s.delete_suffix("/")

        relative == pattern ||
          relative.start_with?("#{pattern}/") ||
          File.fnmatch?(pattern, relative, File::FNM_PATHNAME | File::FNM_EXTGLOB)
      end

      def files_for_production_path(path)
        pattern = path.to_s
        absolute = File.expand_path(pattern, expanded_root)

        if pattern.match?(/[*?\[\]{}]/)
          Dir.glob(absolute)
        elsif File.directory?(absolute)
          Dir.glob(File.join(absolute, "**", "*.rb"))
        elsif File.file?(absolute)
          [absolute]
        else
          Dir.glob(File.join(absolute, "**", "*.rb"))
        end
      end
    end
  end
end
