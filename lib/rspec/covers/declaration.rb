# frozen_string_literal: true

require_relative "code_location"
require_relative "metadata_reader"
require_relative "method_label"
require_relative "production_inventory"
require_relative "source_range"

module RSpec
  module Covers
    class Declaration
      attr_reader :covers, :uses, :unresolved

      def initialize(covers:, uses:, unresolved: [])
        @covers = covers
        @uses = uses
        @unresolved = unresolved
      end

      def self.from_example(example, config)
        resolver = Resolver.new(config)
        covers = MetadataReader.declarations_for(example, :covers)
        uses = MetadataReader.declarations_for(example, :uses)

        new(
          covers: covers.flat_map { |item| resolver.resolve(item) },
          uses: uses.flat_map { |item| resolver.resolve(item) },
          unresolved: resolver.unresolved
        )
      end

      def declared?
        covers.any? || uses.any?
      end

      def regions
        covers + uses
      end

      def locations
        regions.each_with_object(Set.new) do |region, set|
          set.merge(region.locations)
        end
      end

      class Resolver
        METHOD_PATTERN = /\A(.+)(#|\.)([^#.]+)\z/
        GLOB_CHARS = /[*?\[\]{}]/

        attr_reader :unresolved

        def initialize(config)
          @config = config
          @unresolved = []
        end

        def resolve(value)
          case value
          when CodeRegion
            [value]
          when Module
            module_regions(value)
          when Regexp
            regexp_regions(value)
          when Symbol
            resolve(value.to_s)
          when String
            string_regions(value)
          else
            unresolved << value
            []
          end
        end

        private

        attr_reader :config

        def string_regions(value)
          return glob_regions(value) if glob?(value)

          if (match = value.match(METHOD_PATTERN))
            return method_region(match[1], match[2], match[3], value)
          end

          constant = constantize(value)
          return module_regions(constant) if constant.is_a?(Module)

          return [CodeRegion.file(expand_path(value), label: value)] if File.file?(expand_path(value))

          unresolved << value
          []
        end

        def glob_regions(pattern)
          files = Dir.glob(expand_path(pattern)).select { |path| File.file?(path) }
          unresolved << pattern if files.empty?

          files.map { |file| CodeRegion.file(file, label: pattern) }
        end

        def regexp_regions(pattern)
          ProductionInventory.new(config).methods.filter_map do |entry|
            next unless entry.label.match?(pattern) || config.relative_path(entry.file).match?(pattern)

            entry.region
          end
        end

        def module_regions(mod)
          method_regions = own_instance_methods(mod).filter_map do |method_name|
            region_for_callable(mod.instance_method(method_name), MethodLabel.instance(mod, method_name))
          end

          singleton_regions = mod.singleton_methods(false).filter_map do |method_name|
            region_for_callable(mod.method(method_name), MethodLabel.singleton(mod, method_name))
          end

          regions = method_regions + singleton_regions
          return regions if regions.any?

          constant_region(mod)
        end

        def method_region(class_name, separator, method_name, label)
          constant = constantize(class_name)
          unless constant.is_a?(Module)
            unresolved << label
            return []
          end

          callable = if separator == "#"
                       constant.instance_method(method_name)
                     else
                       constant.method(method_name)
                     end

          region = region_for_callable(callable, label)
          region ? [region] : []
        rescue NameError
          unresolved << label
          []
        end

        def constant_region(mod)
          location = const_source_location(mod)
          return [] unless location

          [CodeRegion.new(file: location[0], lines: [location[1]], label: mod.name)]
        end

        def loaded_method_regions
          ObjectSpace.each_object(Module).flat_map { |mod| module_regions(mod) }
        end

        def own_instance_methods(mod)
          mod.instance_methods(false) +
            mod.private_instance_methods(false) +
            mod.protected_instance_methods(false)
        end

        def region_for_callable(callable, label)
          source = callable.source_location
          return nil unless source

          file, start_line = source
          last_line = SourceRange.last_line(callable) || start_line
          CodeRegion.new(file: file, lines: start_line..last_line, label: label)
        rescue ArgumentError
          nil
        end

        def const_source_location(mod)
          return unless mod.name

          Object.const_source_location(mod.name)
        rescue NameError
          nil
        end

        def glob?(value)
          value.match?(GLOB_CHARS) || value.include?("/") || value.end_with?(".rb")
        end

        def expand_path(path)
          File.expand_path(path, config.root)
        end

        def constantize(name)
          name.split("::").reject(&:empty?).reduce(Object) do |scope, const_name|
            scope.const_get(const_name, false)
          end
        rescue NameError
          nil
        end
      end
    end
  end
end
