# frozen_string_literal: true

module RSpec
  module Covers
    module Tracer
      module Tokenizer
        module_function

        def call(value)
          value.to_s
               .gsub(/([a-z\d])([A-Z])/, '\1 \2')
               .downcase
               .scan(/[a-z0-9]+/)
        end
      end
    end
  end
end
