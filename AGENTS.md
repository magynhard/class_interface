# Repository Instructions

## Setup And Checks

- Run the RSpec suite with `bundle exec rspec` (or `bundle exec rake test`).
- Validate the optional RBS type signatures with `bundle exec rake rbs` (runs `rbs -I sig validate` via `Bundler.with_unbundled_env`).
- Do not commit `Gemfile.lock` (gitignored).

## Architecture And Conventions

- `lib/class_interface.rb` defines `ClassInterface` (`validate!`, `valid?`, `implements?`, `BOOLEAN`, `ANY`, `ROOT_ANCESTORS`), adds `Object#implements?` for instance checks, and extends `Module` (`implements`, `implemented_interfaces`, `implements?`). Never define the `implements` declaration DSL on `Object` and never call `.new` during validation.
- Keep all internal helpers on `ClassInterface` private via `private_class_method`.
- All custom exceptions live in `lib/custom_errors/` and inherit from `ClassInterface::Error < StandardError`.
- Interface constants follow Option A strict validation: `Class`, `Module`, `nil`, or non-empty `Array` of `Class`/`Module` objects (union types).
- Keep `sig/class_interface.rbs` synchronized with public methods, constants, and error classes; `spec/rbs_spec.rb` enforces this.
- Keep `doc/_assets/` tracked when updating `.gitignore` (generated API docs under `/doc/*` stay ignored).

## Packaging

- `class_interface.gemspec` uses `git ls-files -z` and excludes `spec/` and `AGENTS.md`, so commit new tracked files (`lib/custom_errors/error.rb`, `sig/`, `CHANGELOG.md`, `doc/_assets/`) before running `gem build`.
