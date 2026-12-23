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
  # Runs the block inside Ractor.new in a fresh process and returns its
  # printed result. Ractor#take became Ractor#value in Ruby 4.0.
  #
  # The plugin is loaded once in the main Ractor before workers spawn
  # (metanorma's Ractor seal): the prelude resolves the renderer and its
  # LutaML dependency there, then the worker exercises only the plugin API.
  def in_child_ractor(args, body,
                      prelude: "Metanorma::Plugin::Asyncapi::Renderer\n")
    script = +"require \"metanorma/plugin/asyncapi\"\n"
    script << prelude
    script << "ractor = Ractor.new(#{args.inspect}) { |*a| #{body} }\n"
    script << "print(RUBY_VERSION.start_with?('3.') ? " \
              "ractor.take : ractor.value)\n"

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
end
