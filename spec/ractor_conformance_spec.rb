# frozen_string_literal: true

require "spec_helper"
require "open3"
require "rbconfig"

# Ractor contract (metanorma-plugin-asyncapi#20): metanorma compiles
# documents in non-main Ractors, so the public API has to run there.
#
# Every example runs in a child Ruby process: once a process has spawned a
# Ractor, later examples in it can fail on lazy class-level state, so the
# suite process never creates one.
RSpec.describe "Ractor conformance" do
  # The main-Ractor load step every example runs before the worker
  # spawns: register_extension! registers the extension group and
  # resolves the gem's autoloads there.
  def register_prelude
    "Metanorma::Plugin::Asyncapi.register_extension!\n"
  end

  # Runs the block inside Ractor.new in a fresh process and returns its
  # printed result.
  def in_child_ractor(args, body, prelude: register_prelude)
    run_script(<<~SCRIPT, prelude: prelude)
      ractor = Ractor.new(#{args.inspect}) { |*a| #{body} }
      # Ractor#take became Ractor#value in Ruby 4.0.
      print(RUBY_VERSION.start_with?('3.') ? ractor.take : ractor.value)
    SCRIPT
  end

  # Runs a script in a fresh child process (its main Ractor) and returns
  # the printed result.
  def run_script(body, prelude: register_prelude)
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

  # A worker that meets an unresolved autoload runs require under the
  # global VM lock and defines this gem's load-time constants (the
  # Renderer's MONOREPO flag) from outside the main Ractor. Registration
  # resolves them in main, so the worker finds none left.
  it "leaves no autoload for a worker to require" do
    result = in_child_ractor(
      [],
      "mod = Metanorma::Plugin::Asyncapi; " \
      "[mod.autoload?(:Renderer), mod.autoload?(:Preprocessor), " \
      "mod.autoload?(:ExtensionGroup), mod.autoload?(:VERSION)].inspect",
    )

    expect(result).to eq("[nil, nil, nil, nil]")
  end

  # Metanorma::Compile::RactorSeal.seal! shares Asciidoctor's registered
  # groups with the workers by making each one shareable; an
  # +Extensions.register+ block carries the self of whatever wrote it and
  # so cannot be shared. The class-based group passes that same check,
  # which runs in the main Ractor.
  it "registers an extension group the Ractor seal can share" do
    result = run_script(
      <<~SCRIPT,
        Asciidoctor::Extensions.groups.each_value { |g| Ractor.make_shareable(g) }
        print Asciidoctor::Extensions.groups.keys.inspect
      SCRIPT
    )

    expect(result).to include("metanorma-plugin-asyncapi")
  end

  # The control for the example above: the register-block form this gem
  # used to leave to its consumers cannot be sealed.
  it "cannot seal a register block, the reason for the group class" do
    result = run_script(
      <<~SCRIPT,
        Asciidoctor::Extensions.register do
          preprocessor Metanorma::Plugin::Asyncapi::Preprocessor
        end
        begin
          Ractor.make_shareable(Asciidoctor::Extensions.groups.values.first)
          print('sealed')
        rescue Ractor::IsolationError
          print('unshareable')
        end
      SCRIPT
      prelude: "Metanorma::Plugin::Asyncapi::Preprocessor\n",
    )

    expect(result).to eq("unshareable")
  end

  it "refuses to register from a non-main Ractor" do
    result = in_child_ractor(
      [],
      "begin; Metanorma::Plugin::Asyncapi.register_extension!; 'registered'; " \
      "rescue Ractor::IsolationError => e; e.message; end",
      prelude: "",
    )

    expect(result).to include("cannot run outside the main Ractor")
  end
end
