# frozen_string_literal: true

module Metanorma
  module Plugin
    module Asyncapi
      autoload :VERSION, "metanorma/plugin/asyncapi/version"
      autoload :Renderer, "metanorma/plugin/asyncapi/renderer"
      autoload :Splicer, "metanorma/plugin/asyncapi/splicer"
    end
  end
end

require_relative "asyncapi/model_hook"
