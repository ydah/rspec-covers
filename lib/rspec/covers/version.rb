# frozen_string_literal: true

module RSpec
  module Covers
    VERSION = "0.1.0"
  end
end

module Rspec
  Covers = ::RSpec::Covers unless const_defined?(:Covers, false)
end
