# frozen_string_literal: true

require_relative "lib/rspec/covers/version"

Gem::Specification.new do |spec|
  spec.name = "rspec-covers"
  spec.version = RSpec::Covers::VERSION
  spec.authors = ["Yudai Takada"]
  spec.email = ["t.yudai92@gmail.com"]

  spec.summary = "RSpec coverage intent metadata and strict coverage checks."
  spec.description = "Adds covers/uses metadata, per-example strict coverage checks, and traceability suggestions for RSpec."
  spec.homepage = "https://github.com/ydah/rspec-covers"
  spec.license = "MIT"
  spec.required_ruby_version = ">= 3.2.0"
  spec.metadata["homepage_uri"] = spec.homepage
  spec.metadata["source_code_uri"] = spec.homepage

  spec.files = Dir.glob(%w[
    LICENSE.txt
    README.md
    data/**/*.json
    lib/**/*.rb
    sig/**/*.rbs
  ])
  spec.bindir = "exe"
  spec.executables = spec.files.grep(%r{\Aexe/}) { |f| File.basename(f) }
  spec.require_paths = ["lib"]

  spec.add_dependency "rspec-core", "~> 3.0"
  spec.add_dependency "rspec-expectations", "~> 3.0"
  spec.add_dependency "method_source", "~> 1.0"
  spec.add_dependency "minitest", ">= 5.0"
end
