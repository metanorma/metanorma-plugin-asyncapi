# frozen_string_literal: true

require "spec_helper"
require "fileutils"
require "tmpdir"
require "metanorma/plugin/asyncapi/model/source"

# The model front-end specs run the plugin without Asciidoctor: the
# directive splice is driven by the Ceradoc before_parse hook. The
# integration examples need metanorma's source front end, so they are
# skipped in this gem's own bundle (which does not depend on metanorma)
# and run in the mxg plugin runner bundle.
ASYNCAPI_MODEL_FRONTEND = begin
  in_bundle = defined?(Bundler) &&
    Bundler.definition.dependencies.any? { |dep| dep.name == "metanorma" }
  in_bundle && begin
    require "metanorma"
    require "metanorma-utils"
    require "metanorma/document/builder"
    true
  rescue LoadError
    false
  end
end

ASYNCAPI_STALE_SPOKE =
  $LOAD_PATH.any? { |path| path.include?("ceradoc-markdown-") }

RSpec.describe Metanorma::Plugin::Asyncapi::Model::Source do
  fixtures = File.expand_path("fixtures", __dir__)
  simple = File.join(fixtures, "simple-asyncapi.yml")
  corpus_2x = File.join(fixtures, "asyncapi-corpus-2x.yaml")
  docfile = File.join(fixtures, "document.adoc")

  def process(text, docfile:)
    described_class.new(docfile: docfile).process(text)
  end

  it "replaces the directive envelope with the rendered sections" do
    adoc = process(<<~ADOC, docfile: docfile)
      = Service

      == Scope

      [asyncapi,path=simple-asyncapi.yml]
      --
      --

      == After

      Closing.
    ADOC

    expect(adoc).to start_with("= Service\n\n== Scope\n\n== Account Service")
    expect(adoc).to include("AsyncAPI version: 3.1.0")
    expect(adoc).to include("== Channels")
    expect(adoc).to include("=== userSignedup")
    expect(adoc).to include("Address: `user/signedup`")
    expect(adoc).to include("== Operations")
    expect(adoc).to include("=== sendUserSignedup")
    expect(adoc).to include("Action: `send`")
    expect(adoc).to include("== Messages")
    expect(adoc).to end_with("== After\n\nClosing.\n")
    expect(adoc).not_to include("[asyncapi")
  end

  it "renders 2.x publish/subscribe operations as operations" do
    adoc = process("[asyncapi,path=asyncapi-corpus-2x.yaml]\n--\n--\n",
                   docfile: docfile)
    expect(adoc).to include("== Operations")
    expect(adoc).to include("=== systems/{systemId}/events publish")
    expect(adoc).to include("=== systems/{systemId}/events subscribe")
  end

  it "accepts a quoted path and attribute lists around the path" do
    quoted = process(
      "[asyncapi,path=\"simple-asyncapi.yml\"]\n--\n--\n",
      docfile: docfile,
    )
    expect(quoted).to include("== Channels")

    with_attrs = process(
      "[asyncapi,role=api,path=simple-asyncapi.yml]\n--\n--\n",
      docfile: docfile,
    )
    expect(with_attrs).to include("== Channels")
  end

  it "resolves a quoted path containing spaces" do
    Dir.mktmpdir do |dir|
      FileUtils.cp(simple, File.join(dir, "api spec.yml"))
      adoc = process("[asyncapi,path=\"api spec.yml\"]\n--\n--\n",
                     docfile: File.join(dir, "document.adoc"))
      expect(adoc).to include("== Channels")
    end
  end

  it "skips blank lines before the opening -- envelope" do
    adoc = process("[asyncapi,path=simple-asyncapi.yml]\n\n\n--\n--\n",
                   docfile: docfile)
    expect(adoc).to include("== Channels")
  end

  it "treats the closing -- as optional" do
    adoc = process("[asyncapi,path=simple-asyncapi.yml]\n--\n",
                   docfile: docfile)
    expect(adoc).to include("== Channels")
  end

  it "raises when the opening -- envelope is missing" do
    expect do
      process("[asyncapi,path=simple-asyncapi.yml]\n", docfile: docfile)
    end.to raise_error(ArgumentError, /asyncapi block needs a -- -- envelope/)
  end

  it "raises when the directive has no path attribute" do
    expect do
      process("[asyncapi]\n--\n--\n", docfile: docfile)
    end.to raise_error(ArgumentError, /asyncapi block needs a path/)
  end

  it "splices every directive in a document" do
    adoc = process(<<~ADOC, docfile: docfile)
      [asyncapi,path=simple-asyncapi.yml]
      --
      --

      Between.

      [asyncapi,path=simple-asyncapi.yml]
      --
      --
    ADOC

    expect(adoc.scan("== Channels").length).to eq(2)
    expect(adoc).to include("Between.")
  end

  it "leaves text without the directive unchanged" do
    source = "= Plain\n\n== Scope\n\nNo API here.\n"
    expect(process(source, docfile: docfile)).to eq(source)

    bare = "= Plain\n\nNo trailing newline"
    expect(process(bare, docfile: docfile)).to eq(bare)

    other = "[graphviz,path=x.yml]\n--\n--\n"
    expect(process(other, docfile: docfile)).to eq(other)
  end

  it "anchors relative paths at the docfile directory" do
    Dir.mktmpdir do |dir|
      sub = File.join(dir, "apis")
      Dir.mkdir(sub)
      FileUtils.cp(corpus_2x, File.join(sub, "api.yaml"))
      adoc = process("[asyncapi,path=api.yaml]\n--\n--\n",
                     docfile: File.join(sub, "document.adoc"))
      expect(adoc).to include("== Operations")
    end
  end
end

RSpec.describe Metanorma::Plugin::Asyncapi::ModelHook do
  it "registers a Ceradoc before_parse hook when no retired spoke shadows it" do
    if ASYNCAPI_STALE_SPOKE
      skip "ceradoc-markdown shadows Ceradoc in this bundle"
    end
    skip "Ceradoc is not loaded" unless defined?(Ceradoc::Hooks)

    ids = Ceradoc::Hooks.list(:before_parse).map { |hook| hook[:id] }
    expect(ids).to include("metanorma-plugin-asyncapi-model")
  end

  it "leaves text unchanged outside an AsciiDoc source context" do
    source = "[asyncapi,path=nowhere.yml]\n--\n--\n"
    expect(described_class.call(source, :asciidoc)).to eq(source)
    expect(described_class.call(source, :markdown)).to eq(source)
  end

  it "ignores non-AsciiDoc formats inside an AsciiDoc source context" do
    skip "metanorma is not in this bundle" unless ASYNCAPI_MODEL_FRONTEND

    Dir.mktmpdir do |dir|
      source = "[asyncapi,path=nowhere.yml]\n--\n--\n"
      result = Metanorma::Document::Builder::Source
        .with_document_context(base_dir: dir,
                               docfile: File.join(dir, "document.adoc")) do
          described_class.call(source, :markdown)
        end
      expect(result).to eq(source)
    end
  end
end

RSpec.describe "AsyncAPI directive through the model front end" do
  fixtures = File.expand_path("fixtures", __dir__)
  simple = File.join(fixtures, "simple-asyncapi.yml")
  docfile = File.join(fixtures, "document.adoc")

  before do
    skip "metanorma is not in this bundle" unless ASYNCAPI_MODEL_FRONTEND
  end

  it "expands the directive through Source.parse into Ceradoc sections" do
    source = <<~ADOC
      = Service

      == Scope

      [asyncapi,path=simple-asyncapi.yml]
      --
      --

      == After
    ADOC

    core = Metanorma::Document::Builder::Source.parse(
      source, format: :asciidoc, base_dir: fixtures, docfile: docfile
    )
    titles = Ceradoc::Query.query(core, "section").to_a.map(&:title)
    expect(titles).to include(
      "Account Service", "Channels", "userSignedup", "Operations",
      "sendUserSignedup", "Messages", "After"
    )
  end

  it "expands a directive inside an included file with the shared context" do
    Dir.mktmpdir do |dir|
      File.write(File.join(dir, "part.adoc"), <<~ADOC)
        == Included API

        [asyncapi,path=#{simple}]
        --
        --
      ADOC

      core = Metanorma::Document::Builder::Source.parse(
        "= Main\n\ninclude::part.adoc[]\n",
        format: :asciidoc, base_dir: dir,
        docfile: File.join(dir, "main.adoc"), resolve_includes: true
      )
      titles = Ceradoc::Query.query(core, "section").to_a.map(&:title)
      expect(titles).to include("Included API", "Channels")
    end
  end

  it "compiles through Metanorma::Compile with frontend: :model" do
    skip "Metanorma::Compile unavailable" unless defined?(Metanorma::Compile)

    Dir.mktmpdir do |dir|
      FileUtils.cp(simple, File.join(dir, "api.yml"))
      doc = File.join(dir, "document.adoc")
      File.write(doc, <<~ADOC)
        = AsyncAPI Test

        == Scope

        [asyncapi,path=api.yml]
        --
        --

        == After

        Closing.
      ADOC

      compile = Metanorma::Compile.new
      compile.compile(doc, type: :standoc, frontend: :model,
                           extension_keys: [:xml], agree_to_terms: true,
                           install_fonts: false)
      expect(compile.errors).to be_empty

      xml = File.read(File.join(dir, "document.xml"))
      expect(xml).to include("Account Service")
      expect(xml).to include("userSignedup")
      expect(xml).to include("After")
      expect(xml).to include("Closing.")
    end
  end
end
