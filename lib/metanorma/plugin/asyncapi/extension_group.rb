# frozen_string_literal: true

require "asciidoctor/extensions"

module Metanorma
  module Plugin
    module Asyncapi
      # The Asciidoctor extension group behind the +[asyncapi]+ macro.
      #
      # A Group subclass rather than an +Asciidoctor::Extensions.register+
      # block: metanorma compiles documents in non-main Ractors, and
      # Metanorma::Compile::RactorSeal.seal! shares the registered groups
      # with the workers by making each of them shareable. A Proc written
      # in a method body or at the top level carries an unshareable +self+,
      # so sealing it aborts the compile with a SealError; a class has a
      # shareable +self+ and passes through the seal untouched
      # (+Registry#activate+ runs +group.new.activate(registry)+ for it).
      #
      # +Preprocessor+ is an autoload, so it must already be resolved when
      # a worker activates this group: {.Asyncapi.register_extension!}
      # resolves it in the main Ractor at the same time as it registers the
      # group.
      class ExtensionGroup < ::Asciidoctor::Extensions::Group
        def activate(registry)
          registry.preprocessor Preprocessor
        end
      end
    end
  end
end
