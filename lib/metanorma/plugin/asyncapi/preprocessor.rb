# frozen_string_literal: true

require "asciidoctor"
require_relative "splicer"

module Metanorma
  module Plugin
    module Asyncapi
      # Splices rendered AsciiDoc in place of an
      #
      #   [asyncapi,path=/to/document.yaml]
      #   --
      #   --
      #
      # envelope before the document parses. A preprocessor, not a
      # block processor: Parser.parse_blocks (the only parse path a
      # block processor gets) cannot create sections.
      #
      # The directive splicing itself lives in {Splicer}; the model front
      # end reaches the same splice through the Ceradoc before_parse hook
      # ({ModelHook}).
      class Preprocessor < ::Asciidoctor::Extensions::Preprocessor
        ASYNCAPI_ATTRS = Splicer::ASYNCAPI_ATTRS

        def process(document, reader)
          base = ::File.dirname(document.attributes["docfile"] || ".")
          ::Asciidoctor::Reader.new(
            Splicer.new(base).splice(reader.readlines), reader.cursor
          )
        end
      end
    end
  end
end
