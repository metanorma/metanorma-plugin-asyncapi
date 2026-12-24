# metanorma-plugin-asyncapi

Renders [AsyncAPI](https://www.asyncapi.com) documents as normative
Metanorma sections — the `[asyncapi,path=...]` preprocessor and
renderer over [lutaml-asyncapi](https://github.com/lutaml/lutaml-asyncapi).

```adoc
[asyncapi,path=asyncapi.yaml]
--
--
```

See PLAN.md at lutaml-asyncapi for the program.

## Registration

metanorma compiles documents in non-main Ractors, so the plugin is
registered in the main Ractor before any worker spawns:

```ruby
require "metanorma/plugin/asyncapi"
Metanorma::Plugin::Asyncapi.register_extension!
```

That call registers the Asciidoctor extension group and resolves the
gem's autoloads in one place. Calling it from a non-main Ractor raises
`Ractor::IsolationError`.
