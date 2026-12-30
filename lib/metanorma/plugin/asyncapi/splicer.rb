# frozen_string_literal: true

module Metanorma
  module Plugin
    module Asyncapi
      # Splices rendered AsciiDoc in place of an
      #
      #   [asyncapi,path=/to/document.yaml]
      #   --
      #   --
      #
      # envelope. The directive grammar is the plugin's own: an attribute
      # line carrying the `asyncapi` style and the `--` envelope that follows.
      # Both front ends drive this class — the Asciidoctor preprocessor and
      # the model front end's Ceradoc before_parse hook — so the two resolve
      # files and render sections identically.
      class Splicer
        STYLE = "asyncapi"
        ATTR_PREFIX = "[#{STYLE}".freeze

        def initialize(base_dir)
          @base_dir = base_dir
        end

        # Replaces each `[asyncapi,...]` envelope in +lines+ with the
        # rendered sections and returns the resulting lines.
        def splice(lines)
          remaining = lines.dup
          out = []
          while (line = remaining.shift)
            if attrs_line?(line)
              out.concat(consume_and_render(line, remaining))
            else
              out << line
            end
          end
          out
        end

        private

        def attrs_line?(line)
          text = line.to_s.rstrip
          return false unless text.start_with?(ATTR_PREFIX) &&
            text.end_with?("]")
          return true if text.length == ATTR_PREFIX.length + 1

          inner = text[ATTR_PREFIX.length...-1]
          inner.start_with?(",", "]")
        end

        def dashed?(line)
          line&.strip == "--"
        end

        def consume_and_render(attr_line, lines)
          envelope(lines) or
            raise ::ArgumentError,
                  "asyncapi block needs a -- -- envelope: #{attr_line}"
          source = envelope_path(attr_line)
          content = Renderer.new(load_document(source)).render
          content.split("\n")
        end

        # The closing -- is optional; a missing opening envelope raises
        # from consume_and_render
        def envelope(lines)
          lines.shift while lines.first && lines.first.strip.empty?
          return nil unless dashed?(lines.shift)

          body = []
          while (line = lines.shift) && !dashed?(line)
            body << line
          end
          body
        end

        def envelope_path(attr_line)
          path = path_attribute(attr_line.to_s)
          raise ::ArgumentError, "asyncapi block needs a path" unless path

          path
        end

        # Extracts the value of a `path=` attribute from an attribute list.
        # Quoted values may contain spaces; an unquoted value ends at the
        # closing bracket or whitespace.
        def path_attribute(attr_line)
          marker = "path="
          at = attr_line.index(marker)
          return nil unless at

          value = attr_line[(at + marker.length)..].to_s
          return nil if value.empty?

          if value.start_with?('"')
            close = value.index('"', 1)
            return value[1...close] if close && close > 1
          end

          stop = value.length
          value.each_char.with_index do |char, index|
            if char == "]" || char.strip.empty?
              stop = index
              break
            end
          end
          return nil if stop.zero?

          value[0...stop]
        end

        # ::Lutaml — metanorma-plugin-lutaml defines
        # Metanorma::Plugin::Lutaml, which would capture a lexically
        # scoped Lutaml::Asyncapi lookup
        def load_document(source)
          ::Lutaml::Asyncapi.parse(
            ::File.read(::File.expand_path(source, @base_dir)),
          )
        end
      end
    end
  end
end
