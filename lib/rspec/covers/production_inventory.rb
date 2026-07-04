# frozen_string_literal: true

require "set"

require_relative "code_location"
require_relative "method_entry"
require_relative "method_label"
require_relative "source_range"
require_relative "static_method_scanner"

module RSpec
  module Covers
    class ProductionInventory
      def initialize(config)
        @config = config
      end

      def loaded_methods
        @loaded_methods ||= ObjectSpace.each_object(Module).flat_map do |mod|
          method_entries_for(mod)
        end.uniq(&:label)
      end

      def methods
        @methods ||= (loaded_methods + StaticMethodScanner.new(@config).scan).uniq(&:label)
      end

      def methods_for_locations(locations)
        locations.flat_map do |location|
          methods.select { |entry| entry.include?(location) }
        end.uniq(&:label)
      end

      def methods_by_label(labels)
        wanted = labels.to_set
        methods.select { |entry| wanted.include?(entry.label) }
      end

      def orphan_methods(declared_regions)
        declared_labels = declared_regions.map(&:label).to_set
        methods.reject { |entry| declared_labels.include?(entry.label) }
      end

      private

      def method_entries_for(mod)
        instance_method_entries_for(mod) + singleton_method_entries_for(mod)
      end

      def instance_method_entries_for(mod)
        own_instance_methods(mod).filter_map do |method_name|
          callable = mod.instance_method(method_name)
          method_entry(callable, MethodLabel.instance(mod, method_name))
        rescue NameError
          nil
        end
      end

      def singleton_method_entries_for(mod)
        mod.singleton_methods(false).filter_map do |method_name|
          method_entry(mod.method(method_name), MethodLabel.singleton(mod, method_name))
        rescue NameError
          nil
        end
      end

      def method_entry(callable, label)
        source = callable.source_location
        return unless source

        file, line = source
        return unless @config.production_file?(file)

        last_line = SourceRange.last_line(callable) || line
        region = CodeRegion.new(file: file, lines: line..last_line, label: label)

        MethodEntry.new(label: label, file: File.expand_path(file), line: line, region: region)
      rescue ArgumentError
        nil
      end

      def own_instance_methods(mod)
        mod.instance_methods(false) +
          mod.private_instance_methods(false) +
          mod.protected_instance_methods(false)
      end

    end
  end
end
