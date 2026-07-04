# frozen_string_literal: true

module RSpec
  module Covers
    module MethodLabel
      module_function

      def instance(owner, method_name)
        "#{owner_name(owner)}##{method_name}"
      end

      def singleton(owner, method_name)
        "#{owner_name(owner)}.#{method_name}"
      end

      def from_trace_point(trace_point)
        owner = trace_point.defined_class

        if singleton_owner?(owner)
          singleton(trace_point.self.is_a?(Module) ? trace_point.self : trace_point.self.class, trace_point.method_id)
        else
          instance(owner, trace_point.method_id)
        end
      end

      def owner_name(owner)
        return owner.name if owner.respond_to?(:name) && owner.name

        owner.to_s
      end

      def singleton_owner?(owner)
        owner.inspect.start_with?("#<Class:")
      end
    end
  end
end
