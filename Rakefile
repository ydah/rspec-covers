# frozen_string_literal: true

require "bundler/gem_tasks"
require "rspec/core/rake_task"
require "rspec/covers"
require "rspec/covers/rake_task"

RSpec::Core::RakeTask.new(:spec)
RSpec::Covers::RakeTask.install

task default: :spec
