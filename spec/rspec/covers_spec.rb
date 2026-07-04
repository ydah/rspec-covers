# frozen_string_literal: true

require "fileutils"
require "minitest/covers"
require "tmpdir"

class RspecCoversDeclarationSubject
  def self.build
    new
  end

  def call
    :ok
  end
end

RSpec.describe RSpec::Covers do
  before do
    described_class.reset!
  end

  it "has a version number" do
    expect(RSpec::Covers::VERSION).not_to be_nil
    expect(Rspec::Covers::VERSION).to eq(RSpec::Covers::VERSION)
  end

  it "validates configuration values" do
    config = RSpec::Covers::Configuration.new

    config.mode = :checked
    config.undeclared = :risky
    config.risky = :report

    expect(config.mode).to eq(:checked)
    expect(config.undeclared).to eq(:risky)
    expect(config.risky).to eq(:report)
    expect { config.mode = :unknown }.to raise_error(ArgumentError)
    expect { config.undeclared = :unknown }.to raise_error(ArgumentError)
    expect { config.risky = :unknown }.to raise_error(ArgumentError)
  end

  it "resolves method and class declarations to source regions" do
    resolver = RSpec::Covers::Declaration::Resolver.new(RSpec::Covers::Configuration.new)

    method_regions = resolver.resolve("RspecCoversDeclarationSubject#call")
    class_regions = resolver.resolve(RspecCoversDeclarationSubject)

    expect(method_regions.map(&:label)).to contain_exactly("RspecCoversDeclarationSubject#call")
    expect(class_regions.map(&:label)).to include(
      "RspecCoversDeclarationSubject#call",
      "RspecCoversDeclarationSubject.build"
    )
    expect(method_regions.first.lines).to include(RspecCoversDeclarationSubject.instance_method(:call).source_location.last)
  end

  it "detects strict coverage misses" do
    config = RSpec::Covers::Configuration.new
    config.strict = true
    declaration = RSpec::Covers::Declaration.new(
      covers: [RSpec::Covers::CodeRegion.new(file: __FILE__, lines: [10], label: "Example#call")],
      uses: []
    )

    verdict = RSpec::Covers::StrictVerdict.call(
      executed_locations: [
        RSpec::Covers::CodeLocation.new(file: __FILE__, line: 10),
        RSpec::Covers::CodeLocation.new(file: __FILE__, line: 11)
      ],
      declaration: declaration,
      config: config
    )

    expect(verdict).to be_risky
    expect(verdict.reason).to eq(:strict_miss)
    expect(verdict.undeclared_locations.map(&:line)).to contain_exactly(11)
  end

  it "can report risky examples without failing them" do
    config = RSpec::Covers::Configuration.new
    config.strict = true
    config.risky = :report
    config.validate_declarations = false
    RSpec::Covers.configuration = config
    example = ExampleDouble.new(
      {
        id: "spec[1:1]",
        file_path: __FILE__,
        line_number: 1,
        covers: "RspecCoversDeclarationSubject#call"
      },
      "risky report"
    )
    call_log = RSpec::Covers::Probe::CallLog.new(calls: [], returns_by_object_id: {})

    expect do
      RSpec::Covers.process_example(
        example,
        [RSpec::Covers::CodeLocation.new(file: __FILE__, line: 1)],
        call_log
      )
    end.not_to raise_error

    expect(RSpec::Covers.reporter.risky_results.length).to eq(1)
    expect(example.metadata[:rspec_covers_risky]).to eq(true)
  end

  it "captures per-example coverage deltas for production files" do
    Dir.mktmpdir do |dir|
      file = write_ruby_file(dir, "app/probe_subject.rb", <<~RUBY)
        class ProbeSubject
          def add(left, right)
            left + right
          end
        end
      RUBY

      config = RSpec::Covers::Configuration.new
      config.root = dir
      config.production_paths = ["app"]
      probe = RSpec::Covers::Probe::CoverageProbe.new(config)

      before = probe.snapshot
      load file
      ProbeSubject.new.add(1, 2)
      executed = probe.difference(before, probe.snapshot)

      expect(executed.map(&:file)).to include(File.expand_path(file))
      expect(executed.map(&:line)).to include(2, 3)
    ensure
      Object.send(:remove_const, :ProbeSubject) if Object.const_defined?(:ProbeSubject, false)
    end
  end

  it "uses peek_result deltas when Coverage is already running" do
    Coverage.start(lines: true) unless Coverage.running?
    config = RSpec::Covers::Configuration.new
    probe = RSpec::Covers::Probe::CoverageProbe.new(config)

    expect(Coverage).not_to receive(:start)

    probe.snapshot
  end

  it "suggests covers metadata from naming and dynamic call evidence" do
    Dir.mktmpdir do |dir|
      file = write_ruby_file(dir, "app/suggest_subject.rb", <<~RUBY)
        class SuggestSubject
          def call
            :ok
          end
        end
      RUBY

      config = RSpec::Covers::Configuration.new
      config.root = dir
      config.production_paths = ["app"]
      load file

      example = ExampleDouble.new(
        {
          described_class: SuggestSubject,
          file_path: File.join(dir, "spec/suggest_subject_spec.rb")
        },
        "SuggestSubject calls"
      )
      call = RSpec::Covers::Probe::Call.new(
        label: "SuggestSubject#call",
        file: file,
        line: 2,
        event: :call
      )
      call_log = RSpec::Covers::Probe::CallLog.new(
        calls: [call],
        returns_by_object_id: {},
        expectations: [RSpec::Covers::Probe::Expectation.new(actual_object_id: :ok.__id__, call_index: 1)]
      )

      suggestions = RSpec::Covers::Tracer::Composite.new(config).suggest(
        example: example,
        call_log: call_log,
        executed_locations: [RSpec::Covers::CodeLocation.new(file: file, line: 2)]
      )

      expect(suggestions.first.label).to eq("SuggestSubject#call")
      expect(suggestions.first.reasons).to include(:nc, :lcba, :dynamic)
    ensure
      Object.send(:remove_const, :SuggestSubject) if Object.const_defined?(:SuggestSubject, false)
    end
  end

  it "scores LCBA only for calls immediately before expectations" do
    calls = %w[Subject#setup Subject#call Subject#cleanup].map.with_index do |label, index|
      RSpec::Covers::Probe::Call.new(label: label, file: __FILE__, line: index + 1, event: :call)
    end
    call_log = RSpec::Covers::Probe::CallLog.new(
      calls: calls,
      returns_by_object_id: {},
      expectations: [RSpec::Covers::Probe::Expectation.new(actual_object_id: 1, call_index: 2)]
    )
    candidates = calls.map do |call|
      RSpec::Covers::MethodEntry.new(
        label: call.label,
        file: __FILE__,
        line: call.line,
        region: RSpec::Covers::CodeRegion.new(file: __FILE__, lines: [call.line], label: call.label)
      )
    end

    scores = RSpec::Covers::Tracer::LCBA.new.score(call_log: call_log, candidates: candidates)

    expect(scores).to include("Subject#call" => 1.0)
    expect(scores).to include("Subject#cleanup" => 0.0)
  end

  it "uses suite-wide tf-idf for dynamic scoring" do
    corpus = RSpec::Covers::Tracer::DynamicCorpus.new
    corpus.record("rare-example", ["Subject#rare", "Subject#common"])
    corpus.record("common-example", ["Subject#common"])
    candidates = %w[Subject#rare Subject#common].map do |label|
      RSpec::Covers::MethodEntry.new(
        label: label,
        file: __FILE__,
        line: 1,
        region: RSpec::Covers::CodeRegion.new(file: __FILE__, lines: [1], label: label)
      )
    end
    example = ExampleDouble.new({ id: "rare-example" }, "rare")

    scores = RSpec::Covers::Tracer::Dynamic.new.score(
      example: example,
      call_log: nil,
      candidates: candidates,
      corpus: corpus
    )

    expect(scores.fetch("Subject#rare")).to be > scores.fetch("Subject#common")
  end

  it "keeps checked coverage for methods that contribute to expectations" do
    Dir.mktmpdir do |dir|
      file = write_ruby_file(dir, "app/checked_subject.rb", <<~RUBY)
        class CheckedSubject
          def actual
            :actual
          end

          def noise
            :noise
          end
        end
      RUBY

      config = RSpec::Covers::Configuration.new
      config.root = dir
      config.production_paths = ["app"]
      load file
      calls = [
        RSpec::Covers::Probe::Call.new(label: "CheckedSubject#noise", file: file, line: 6, event: :call),
        RSpec::Covers::Probe::Call.new(label: "CheckedSubject#actual", file: file, line: 2, event: :call)
      ]
      call_log = RSpec::Covers::Probe::CallLog.new(
        calls: calls,
        returns_by_object_id: { :actual.__id__ => ["CheckedSubject#actual"] },
        expectations: [RSpec::Covers::Probe::Expectation.new(actual_object_id: :actual.__id__, call_index: 2)]
      )

      checked = RSpec::Covers::CheckedCoverage.new(config).filter(
        executed_locations: [
          RSpec::Covers::CodeLocation.new(file: file, line: 2),
          RSpec::Covers::CodeLocation.new(file: file, line: 6)
        ],
        call_log: call_log,
        expectation_object_ids: []
      )

      expect(checked.map(&:line)).to include(2)
      expect(checked.map(&:line)).not_to include(6)
    ensure
      Object.send(:remove_const, :CheckedSubject) if Object.const_defined?(:CheckedSubject, false)
    end
  end

  it "records unchecked locations in checked mode results" do
    config = RSpec::Covers::Configuration.new
    config.mode = :checked
    config.strict = false
    config.risky = :report
    RSpec::Covers.configuration = config
    example = ExampleDouble.new({ id: "spec[1:1]", file_path: __FILE__, line_number: 1 }, "checked")
    call = RSpec::Covers::Probe::Call.new(label: "RspecCoversDeclarationSubject#call", file: __FILE__, line: 11, event: :call)
    call_log = RSpec::Covers::Probe::CallLog.new(
      calls: [call],
      returns_by_object_id: {},
      expectations: [RSpec::Covers::Probe::Expectation.new(actual_object_id: :ok.__id__, call_index: 1)]
    )

    RSpec::Covers.process_example(
      example,
      [
        RSpec::Covers::CodeLocation.new(file: __FILE__, line: 11),
        RSpec::Covers::CodeLocation.new(file: __FILE__, line: 12)
      ],
      call_log
    )

    expect(RSpec::Covers.reporter.results.last.unchecked_locations.map(&:line)).to include(12)
  end

  it "reports loaded production methods without covers ownership" do
    Dir.mktmpdir do |dir|
      file = write_ruby_file(dir, "app/orphan_subject.rb", <<~RUBY)
        class OrphanSubject
          def covered
            :covered
          end

          def orphan
            :orphan
          end
        end
      RUBY

      config = RSpec::Covers::Configuration.new
      config.root = dir
      config.production_paths = ["app"]
      RSpec::Covers.configuration = config
      load file

      declaration = RSpec::Covers::Declaration.new(
        covers: RSpec::Covers::Declaration::Resolver.new(config).resolve("OrphanSubject#covered"),
        uses: []
      )
      reporter = RSpec::Covers::Reporter.new
      reporter.record(
        RSpec::Covers::ExampleResult.new(
          id: "spec[1:1]",
          file: "spec/orphan_subject_spec.rb",
          line: 1,
          description: "covers one method",
          verdict: RSpec::Covers::StrictVerdict.new(
            risky: false,
            reason: :clean,
            undeclared_locations: [],
            declaration: declaration
          ),
          suggestions: [],
          declaration: declaration
        )
      )

      labels = reporter.orphan_methods.map(&:label)

      expect(labels).to include("OrphanSubject#orphan")
      expect(labels).not_to include("OrphanSubject#covered")
    ensure
      Object.send(:remove_const, :OrphanSubject) if Object.const_defined?(:OrphanSubject, false)
    end
  end

  it "reports unloaded production methods without covers ownership" do
    Dir.mktmpdir do |dir|
      file = write_ruby_file(dir, "app/static_orphan_subject.rb", <<~RUBY)
        class StaticOrphanSubject
          def orphan
            :orphan
          end
        end
      RUBY

      config = RSpec::Covers::Configuration.new
      config.root = dir
      config.production_paths = ["app"]

      labels = RSpec::Covers::ProductionInventory.new(config).orphan_methods([]).map(&:label)

      expect(labels).to include("StaticOrphanSubject#orphan")
      expect(File.exist?(file)).to be(true)
    end
  end

  it "uses method body ranges for statically scanned methods" do
    Dir.mktmpdir do |dir|
      file = write_ruby_file(dir, "app/static_range_subject.rb", <<~RUBY)
        class StaticRangeSubject
          def target
            value = 1
            value + 1
          end
        end
      RUBY

      config = RSpec::Covers::Configuration.new
      config.root = dir
      config.production_paths = ["app"]

      entry = RSpec::Covers::StaticMethodScanner.new(config).scan.find { |item| item.label == "StaticRangeSubject#target" }

      expect(entry.region.lines.to_a).to include(2, 3, 4, 5)
      expect(File.exist?(file)).to be(true)
    end
  end

  it "statically scans class singleton methods and define_method methods" do
    Dir.mktmpdir do |dir|
      write_ruby_file(dir, "app/static_edge_subject.rb", <<~RUBY)
        class StaticEdgeSubject
          class << self
            def build
              new
            end
          end

          define_method(:dynamic) do
            :dynamic
          end

          define_method("string_dynamic") do
            :string_dynamic
          end

          def endless = :endless
        end
      RUBY

      config = RSpec::Covers::Configuration.new
      config.root = dir
      config.production_paths = ["app"]

      labels = RSpec::Covers::StaticMethodScanner.new(config).scan.map(&:label)

      expect(labels).to include(
        "StaticEdgeSubject.build",
        "StaticEdgeSubject#dynamic",
        "StaticEdgeSubject#string_dynamic",
        "StaticEdgeSubject#endless"
      )
    end
  end

  it "resolves regexp declarations against static production inventory" do
    Dir.mktmpdir do |dir|
      write_ruby_file(dir, "app/regexp_subject.rb", <<~RUBY)
        class RegexpSubject
          def target
            :target
          end
        end
      RUBY

      config = RSpec::Covers::Configuration.new
      config.root = dir
      config.production_paths = ["app"]

      regions = RSpec::Covers::Declaration::Resolver.new(config).resolve(/RegexpSubject#target/)

      expect(regions.map(&:label)).to include("RegexpSubject#target")
    end
  end

  it "validates declared covers against traceability evidence" do
    declared = RSpec::Covers::Declaration.new(
      covers: [RSpec::Covers::CodeRegion.new(file: __FILE__, lines: [1], label: "Subject#declared")],
      uses: []
    )
    suggestions = [
      RSpec::Covers::Tracer::Suggestion.new(label: "Subject#actual", score: 1.0, reasons: [:lcba])
    ]

    validation = RSpec::Covers::DeclarationValidator.new(RSpec::Covers::Configuration.new).call(
      declaration: declared,
      suggestions: suggestions
    )

    expect(validation).not_to be_valid
    expect(validation.unsupported_labels).to contain_exactly("Subject#declared")
  end

  it "evaluates traceability, strict, and checked metrics" do
    evaluation = RSpec::Covers::Evaluation.new(
      ground_truth: {
        "targets" => {
          "traceability.f1" => 1.0,
          "strict.recall" => 1.0
        },
        "examples" => [
          {
            "id" => "spec[1:1]",
            "covers" => ["Subject#call"],
            "risky" => true,
            "seeded" => true,
            "checked_locations" => [{ "file" => "app/subject.rb", "line" => 2 }]
          }
        ]
      },
      predictions: {
        "examples" => [
          {
            "id" => "spec[1:1]",
            "suggestions" => [{ "label" => "Subject#call" }],
            "verdict" => { "risky" => true },
            "measured_locations" => [{ "file" => "app/subject.rb", "line" => 2 }]
          }
        ]
      }
    ).evaluate

    expect(evaluation.dig(:traceability, :f1)).to eq(1.0)
    expect(evaluation.dig(:strict, :recall)).to eq(1.0)
    expect(evaluation.dig(:seeded_strict, :recall)).to eq(1.0)
    expect(evaluation.dig(:checked, :precision)).to eq(1.0)
    expect(evaluation.dig(:targets, "traceability.f1", :passed)).to eq(true)
  end

  it "provides a Minitest metadata adapter" do
    Minitest::Covers.install!
    klass = Class.new(Minitest::Test) do
      covers "Subject#call"
      uses "Subject#dependency", target: :test_subject

      def test_subject; end
    end

    metadata = klass.rspec_covers_metadata_for(:test_subject)

    expect(metadata[:covers]).to include("Subject#call")
    expect(metadata[:uses]).to include("Subject#dependency")
  end

  it "tracks Minitest assertions as checked coverage expectations" do
    Minitest::Covers.install!
    RSpec::Covers.reset!
    config = RSpec::Covers.configuration
    config.validate_declarations = false
    config.mode = :checked
    config.risky = :report

    klass = Class.new(Minitest::Test) do
      def name
        "test_truth"
      end

      def test_truth
        assert true
      end
    end
    test = klass.new("test_truth")

    Thread.current[:rspec_covers_expectation_object_ids] = []
    RSpec::Covers.call_log_probe.start_example
    test.assert(true)
    call_log = RSpec::Covers.call_log_probe.stop_example
    Thread.current[:rspec_covers_expectation_object_ids] = nil

    expect(call_log.expectation_object_ids).to include(true.__id__)
  end

  def write_ruby_file(root, relative_path, source)
    file = File.join(root, relative_path)
    FileUtils.mkdir_p(File.dirname(file))
    File.write(file, source)
    file
  end

  ExampleDouble = Struct.new(:metadata, :full_description) do
    def id
      metadata[:id]
    end

    def exception
      nil
    end
  end
end
