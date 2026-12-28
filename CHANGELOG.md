# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [2.0.0] - 2026-12-28

### Added

- Explicit validation API `ClassInterface.validate!` and non-raising `ClassInterface.valid?`.
- Multiple interface declarations (`implements IOne, ITwo`), `strict: false` Liskov-compatible signature checking, and runtime queries `Module#implemented_interfaces(include_super = true)`, `Module#implements?`, `Object#implements?`, and `ClassInterface.implements?` (also supporting `BasicObject` instances).
- Aggregated error reporting for multiple method signature mismatches (`ImplementationParameterCountError`) and multiple constant type mismatches (`ImplementationConstantTypeError`).
- Project logo in `doc/_assets/` (`logo.png` and `logo.svg`) centered in `README.md`.
- Common base error class `ClassInterface::Error < StandardError`.
- Union constant types (`[Integer, String]`, `[String, NilClass]`) and convenience constants `ClassInterface::BOOLEAN` (`[TrueClass, FalseClass]`) and `ClassInterface::ANY` (`nil` alias).
- Full support for `Module`-based interfaces, interface inheritance, anonymous `Class.new`/`Module.new`, compact namespace definitions (`class Foo::Bar`), and relative nested constant lookup.
- Optional RBS type signatures in `sig/class_interface.rbs`, validated via `spec/rbs_spec.rb` and `bundle exec rake rbs`.
- Complete YARD documentation with runnable `@example` blocks across `ClassInterface`, `ClassInterface::VERSION`, `Object#implements?`, `Module` extensions, and all 6 error classes.
- Expanded RSpec test suite covering strict & union constants, method signatures, inheritance/mixins, non-instantiation, namespacing, runtime queries, error hierarchy, and RBS validation.

### Changed

- **Breaking:** Enforced strict interface constant definitions (Option A): constants on interfaces must be a `Class`, a `Module`, `nil`, or a non-empty `Array` of `Class`/`Module` objects. Implicit example values like `""`, `[]`, `{}`, `0`, or `false` now raise `ClassInterface::InterfaceConstantDefinitionError`.
- **Breaking:** Moved the declaration DSL `implements` from global top-level `Object` onto `Module` (and therefore `Class`), removing `extract_caller_path`. Only the query method `Object#implements?` is defined on `Object`.
- **Breaking:** Raised `required_ruby_version` to `>= 3.0.0`.
- Replaced exact class comparison with `is_a?`, enabling subclass and `Module` matching (e.g. `Numeric` matching `Integer`/`Float`/`Rational`/`Complex`, `Enumerable` matching `Array`/`Hash`).
- Replaced raw `.arity` checks with normalized `Method#parameters` signature matching (positional kinds, keyword names, `**kwargs`, `**nil`, `&block`, and `...` forwarding).
- Included inherited and mixin (`include`/`prepend`/`extend`) methods and user-ancestor constants while excluding top-level `Object` constants from satisfying missing interface constants.
- Rewrote `README.md` with comprehensive examples and a `1.x -> 2.0.0` migration guide.

### Fixed

- **Critical:** Stopped calling `.new` on both interface and implementing classes during validation (fixing crashes on `initialize` with required arguments, `private_class_method :new`, side effects, and `Module` interfaces).
- Fixed dead `ClassInterface::InterfaceConstantDefinitionError` check that could previously never trigger.
- Fixed compact namespace (`class Foo::Bar`), anonymous class, and relative nested string resolution bugs caused by `caller_locations` parsing.
- Fixed static method error messages using `#method` instead of `.method` and misleading `arity.abs` output.
- Fixed invalid or non-`Module` interface references raising raw `NameError`/`NoMethodError` instead of `ClassInterface::InterfaceNotDefinedError`.
- Removed obsolete Ruby < 2.4 `Fixnum`/`Bignum` branches, `ostruct`, and noisy `puts` from specs; modernized `class_interface.gemspec`, `Rakefile`, and `bin/console`.

## [1.0.1] - 2020-12-23

### Changed

- Updated license copyright and bumped version.

## [1.0.0] - 2020-12-22

### Changed

- Extended README and released `1.0.0`.

## [0.1.3] - 2020-08-19

### Fixed

- Ensured explicit string conversion for static method checks.

## [0.1.0] - 2019-03-14

### Added

- Initial release.

[2.0.0]: https://github.com/magynhard/class_interface/compare/v1.0.1...v2.0.0
