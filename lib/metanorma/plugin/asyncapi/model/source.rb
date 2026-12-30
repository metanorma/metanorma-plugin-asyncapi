# frozen_string_literal: true

require_relative "../splicer"

module Metanorma
  module Plugin
    module Asyncapi
      module Model
        # Source-text preprocessing for the model front end: the
        # `[asyncapi,path=...]` directive replaced by the renderer's
        # sections before Ceradoc parses the document. Relative paths
        # resolve against the document's docfile directory, as in the
        # legacy preprocessor.
        class Source
          def initialize(docfile: nil)
            @docfile = docfile
          end

          def process(text)
            lines = text.lines(chomp: true)
            join(splicer.splice(lines), text)
          end

          private

          def splicer
            @splicer ||= Splicer.new(::File.dirname(@docfile || "."))
          end

          # Reassemble the spliced lines, preserving whether the source
          # ended in a newline.
          def join(lines, text)
            result = lines.join("\n")
            text.end_with?("\n") ? "#{result}\n" : result
          end
        end
      end
    end
  end
end
