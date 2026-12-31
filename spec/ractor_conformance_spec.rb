# frozen_string_literal: true

require "spec_helper"
require "open3"
require "rbconfig"
require "tmpdir"

# Ractor contract (metanorma-plugin-asyncapi#20): metanorma compiles
# documents in non-main Ractors, so the public API has to run there.
#
# Every example runs in a child Ruby process: once a process has spawned a
# Ractor, later examples in it can fail on lazy class-level state, so the
# suite process never creates one.
RSpec.describe "Ractor conformance" do
  # The main-Ractor load step every example runs before the worker
  # spawns: resolve the gem's autoloads there so the worker reads the
  # loaded constants instead of running require itself.
  def register_prelude
    "Metanorma::Plugin::Asyncapi::Renderer\n"
  end

  # Runs the block inside Ractor.new in a fresh process and returns its
  # printed result.
  def in_child_ractor(args, body, prelude: register_prelude)
    run_script(<<~SCRIPT, prelude: prelude)
      ractor = Ractor.new(*#{args.inspect}) { |*a| #{body} }
      # Ractor#take became Ractor#value in Ruby 4.0.
      print(RUBY_VERSION.start_with?('3.') ? ractor.take : ractor.value)
    SCRIPT
  end

  # Runs a script in a fresh child process (its main Ractor) and returns
  # the printed result.
  def run_script(body, prelude: "")
    script = +"require \"metanorma/plugin/asyncapi\"\n"
    script << prelude
    script << body

    out, err, status = Open3.capture3(RbConfig.ruby, "-Ilib", "-e", script)
    raise "#{err}#{out}" unless status.success?

    out
  end

  it "renders an AsyncAPI 3.x document in a non-main Ractor" do
    result = in_child_ractor(
      "spec/fixtures/simple-asyncapi.yml",
      "document = ::Lutaml::Asyncapi.parse(File.read(a[0])); " \
      "Metanorma::Plugin::Asyncapi::Renderer.new(document).render",
    )

    expect(result).to start_with("== Account Service")
    expect(result).to include("AsyncAPI version: 3.1.0")
    expect(result).to include("=== userSignedup", "=== sendUserSignedup")
    expect(result).to include("Action: `send`")
    expect(result).to include("== Messages")
  end

  it "renders an AsyncAPI 2.x document's publish/subscribe operations " \
     "in a non-main Ractor" do
    result = in_child_ractor(
      "spec/fixtures/asyncapi-corpus-2x.yaml",
      "document = ::Lutaml::Asyncapi.parse(File.read(a[0])); " \
      "Metanorma::Plugin::Asyncapi::Renderer.new(document).render",
    )

    expect(result).to start_with("== OGC API")
    expect(result).to include("AsyncAPI version: 2.6.0")
    expect(result).to include("=== systems/{systemId}/events publish")
    expect(result).to include("=== systems/{systemId}/events subscribe")
  end

  it "expands the directive through the model front end in a " \
     "non-main Ractor" do
    fixture = File.expand_path("fixtures/simple-asyncapi.yml", __dir__)
    Dir.mktmpdir do |dir|
      result = in_child_ractor(
        [dir, fixture],
        "source = \"[asyncapi,path=\#{a[1]}]\n--\n--\n\"; " \
        "Metanorma::Plugin::Asyncapi::Model::Source" \
        ".new(docfile: File.join(a[0], \"document.adoc\"))" \
        ".process(source)",
        prelude: "require \"metanorma/plugin/asyncapi/model/source\"\n" \
                 "Metanorma::Plugin::Asyncapi::Renderer\n",
      )

      expect(result).to include("== Account Service")
      expect(result).to include("== Channels")
      expect(result).to include("=== userSignedup")
    end
  end

  it "loads the gem without Asciidoctor" do
    result = run_script("print defined?(::Asciidoctor).inspect")

    expect(result).to eq("nil")
  end
end
