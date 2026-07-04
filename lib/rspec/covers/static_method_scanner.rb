# frozen_string_literal: true

require "ripper"

require_relative "code_location"
require_relative "method_entry"

module RSpec
  module Covers
    class StaticMethodScanner
      def initialize(config)
        @config = config
      end

      def scan
        @config.production_files.flat_map { |file| scan_file(file) }
      end

      private

      def scan_file(file)
        source = File.read(file)
        sexp = Ripper.sexp(source)
        return [] unless sexp

        entries = []
        walk(sexp, [], file, entries, source)
        entries
      rescue Errno::ENOENT
        []
      end

      def walk(node, namespace, file, entries, source, singleton: false)
        return unless node.is_a?(Array)

        case node.first
        when :module
          walk(node[2], namespace + [constant_name(node[1])].compact, file, entries, source)
        when :class
          walk(node[3], namespace + [constant_name(node[1])].compact, file, entries, source)
        when :sclass
          walk(node[2], namespace, file, entries, source, singleton: self_node?(node[1]))
        when :def
          record_method(node, namespace, file, entries, source, singleton: singleton)
          walk_children(node, namespace, file, entries, source, singleton: singleton)
        when :defs
          record_singleton_method(node, namespace, file, entries, source)
          walk_children(node, namespace, file, entries, source, singleton: singleton)
        when :method_add_block
          record_define_method(node, namespace, file, entries, source, singleton: singleton)
          walk_children(node, namespace, file, entries, source, singleton: singleton)
        else
          walk_children(node, namespace, file, entries, source, singleton: singleton)
        end
      end

      def walk_children(node, namespace, file, entries, source, singleton: false)
        node.each { |child| walk(child, namespace, file, entries, source, singleton: singleton) if child.is_a?(Array) }
      end

      def record_method(node, namespace, file, entries, source, singleton:)
        return if namespace.empty?

        name_token = node[1]
        method_name = token_value(name_token)
        line = token_line(name_token)
        return unless method_name && line

        separator = singleton ? "." : "#"
        label = "#{namespace.join("::")}#{separator}#{method_name}"
        entries << method_entry(label, file, line, source)
      end

      def record_singleton_method(node, namespace, file, entries, source)
        owner = singleton_owner(node[1], namespace)
        name_token = node[3]
        method_name = token_value(name_token)
        line = token_line(name_token)
        return unless owner && method_name && line

        entries << method_entry("#{owner}.#{method_name}", file, line, source)
      end

      def record_define_method(node, namespace, file, entries, source, singleton:)
        return if namespace.empty?
        return unless define_method_call?(node[1])

        method_name = define_method_name(node[1])
        line = define_method_line(node[1])
        return unless method_name && line

        separator = singleton ? "." : "#"
        entries << method_entry("#{namespace.join("::")}#{separator}#{method_name}", file, line, source)
      end

      def method_entry(label, file, line, source)
        region = CodeRegion.new(file: file, lines: line..method_end_line(source, line), label: label)
        MethodEntry.new(label: label, file: File.expand_path(file), line: line, region: region)
      end

      def method_end_line(source, start_line)
        tokens = Ripper.lex(source).select { |token| token[0][0] >= start_line }
        depth = 0
        seen_open = false

        tokens.each do |position, type, value, _state|
          next unless type == :on_kw

          if opening_keyword?(value)
            depth += 1
            seen_open = true
          elsif value == "end" && seen_open
            depth -= 1
            return position[0] if depth.zero?
          end
        end

        start_line
      end

      def opening_keyword?(value)
        %w[def class module if unless case begin for while until do].include?(value)
      end

      def define_method_call?(node)
        node.is_a?(Array) &&
          node[0] == :method_add_arg &&
          node[1].is_a?(Array) &&
          node[1][0] == :fcall &&
          token_value(node[1][1]) == "define_method"
      end

      def define_method_name(node)
        token = define_method_arg_token(node)
        token_value(token)
      end

      def define_method_line(node)
        token = define_method_arg_token(node)
        token_line(token)
      end

      def define_method_arg_token(node)
        args = node.dig(2, 1, 1)
        first_arg = args&.first
        return first_arg[1][1] if first_arg&.first == :symbol_literal
        return first_arg.dig(1, 1) if first_arg&.first == :string_literal

        nil
      end

      def singleton_owner(node, namespace)
        return namespace.join("::") if self_node?(node) && namespace.any?

        constant_name(node)
      end

      def self_node?(node)
        node.is_a?(Array) && node[0] == :var_ref && token_value(node[1]) == "self"
      end

      def constant_name(node)
        return unless node.is_a?(Array)

        case node.first
        when :const_ref, :var_ref
          token_value(node[1])
        when :const_path_ref
          [constant_name(node[1]), token_value(node[2])].compact.join("::")
        when :top_const_ref
          token_value(node[1])
        end
      end

      def token_value(token)
        token[1] if token.is_a?(Array) && token[0].to_s.start_with?("@")
      end

      def token_line(token)
        token[2][0] if token.is_a?(Array) && token[2].is_a?(Array)
      end
    end
  end
end
