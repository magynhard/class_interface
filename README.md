<div align="center">
  <img src="doc/_assets/logo.png" alt="class_interface logo" width="160">
</div>

# class_interface
[![Gem](https://img.shields.io/gem/v/class_interface?color=default&style=plastic&logo=ruby&logoColor=red)](https://rubygems.org/gems/class_interface)
![downloads](https://img.shields.io/gem/dt/class_interface?color=blue&style=plastic)
[![License: MIT](https://img.shields.io/badge/License-MIT-gold.svg?style=plastic&logo=mit)](LICENSE)

> Ruby gem that brings interface contracts to Ruby classes and modules — inspired by C++, Java, and TypeScript.

Validates required instance methods, static methods, parameter signatures, and strict constant types (including union types like `ClassInterface::BOOLEAN` or `[Integer, String]`) **without ever instantiating** the interface or the implementing class.

Requires Ruby >= 3.0.

# Contents

* [Installation](#installation)
* [Quick Start](#quick-start)
* [Constant Types (Strict & Union Types)](#constant-types)
* [Method Signatures](#method-signatures)
* [Modules, Inheritance & Multiple Interfaces](#modules-inheritance--multiple-interfaces)
* [Runtime Queries & Explicit Validation](#runtime-queries--explicit-validation)
* [Error Hierarchy](#error-hierarchy)
* [Migrating from 1.x to 2.0.0](#migrating-from-1x-to-200)
* [Optional RBS Type Signatures](#optional-rbs-type-signatures)
* [Contributing](#contributing)

<a name="installation"></a>
## Installation

Add this line to your application's Gemfile:

```ruby
gem 'class_interface'
```

And then execute:

```bash
bundle install
```

Or install it yourself:

```bash
gem install class_interface
```

<a name="quick-start"></a>
## Quick Start

Prefixing interface names with `I` (e.g. `IService`, `IUserRepository`) is a common convention, though any class or module works.

```ruby
require 'class_interface'

class MyClient; end

module IService
  NAME    = String
  TIMEOUT = Numeric
  CLIENT  = MyClient               # any custom class or module works
  ENABLED = ClassInterface::BOOLEAN
  # Alternatively, specify the union array directly:
  VERBOSE = [TrueClass, FalseClass]
  META    = ClassInterface::ANY    # any value allowed
  # Alternatively, nil works as well:
  EXTRA   = nil

  def self.build(config); end
  def execute(input, dry_run: false, &block); end
end

class SyncService
  NAME    = 'sync'
  TIMEOUT = 2.5
  CLIENT  = MyClient.new
  ENABLED = true
  VERBOSE = false
  META    = { owner: 'platform' }
  EXTRA   = 'anything'

  def initialize(client)
    @client = client # never called during interface validation!
  end

  def self.build(config)
    new(config)
  end

  def execute(input, dry_run: false, &block)
    block&.call(input) unless dry_run
  end

  implements IService
end
```

<a name="constant-types"></a>
## Constant Types

Since `v2.0.0`, interface constants are **strictly typed**. Every constant declared on an interface must be one of:

| Interface value | Meaning | Valid examples in implementation |
| --- | --- | --- |
| `String`, `Integer`, `MyBase` (`Class`) | Must satisfy `value.is_a?(Class)` (subclasses allowed) | `'abc'`, `42`, `MySub.new` |
| `Enumerable`, `MyMixin` (`Module`) | Must satisfy `value.is_a?(Module)` | `[1, 2]`, `{ a: 1 }`, `Set.new` |
| `Numeric` | Any numeric subtype | `42`, `3.14`, `Rational(1, 2)`, `Complex(1, 2)` |
| `[Integer, String]` (non-empty `Array` of `Class`/`Module`) | Union type — must match at least one type | `123` or `'123'` |
| `ClassInterface::BOOLEAN` (`[TrueClass, FalseClass]`) | Boolean value | `true` or `false` |
| `[String, NilClass]` | Nullable string | `'ok'` or `nil` |
| `ClassInterface::ANY` / `nil` | Any value allowed (constant must still be defined) | anything |

Implicit example values like `NAME = ''`, `TAGS = []`, `META = {}`, or `ENABLED = false` now raise `ClassInterface::InterfaceConstantDefinitionError`.
Note that `private_constant` entries on an implementation count as missing (and are ignored on an interface), unrelated `autoload` constants are not loaded during validation, and nested `Class`/`Module` constants defined inside an interface module are treated as required constants.

```ruby
class IFeatureFlag
  ENABLED = ClassInterface::BOOLEAN
  ID      = [Integer, String]
  NOTE    = [String, NilClass]
end

class SearchFlag
  ENABLED = false
  ID      = 'search_v2'
  NOTE    = nil

  implements IFeatureFlag
end
```

<a name="method-signatures"></a>
## Method Signatures

Method signatures are inspected via `UnboundMethod#parameters` / `Method#parameters` (never `.new`):

* Public instance methods and public static/singleton methods are checked separately.
* `private` and `protected` methods do **not** satisfy public interface methods.
* Positional parameter kinds (`req`, `opt`, `*rest`) must match in order (parameter names may differ).
* Required keywords (`a:`), optional keywords (`b: 1`), `**kwargs`, `**nil`, and `&block` must match (keyword order is ignored).
* Forwarding signatures (`def execute(...)`) are supported.
* All method signature and constant type mismatches are **aggregated** and reported together rather than failing on the first error.

#### Flexible signatures (`strict: false`)

By default (`strict: true`), method signatures must match exactly. Pass `strict: false` to allow Liskov call-compatible implementations that accept every call permitted by the interface (e.g. fewer required arguments, extra optional arguments, `*args`, extra optional keywords, `**kwargs`, or omitting/adding `&block`):

```ruby
module ILogger
  def log(message); end
end

class ConsoleLogger
  def log(message, level: :info, **meta)
    puts "[#{level}] #{message} #{meta}"
  end

  implements ILogger, strict: false
end
```

`strict: false` also works on `ClassInterface.validate!(cls, ILogger, strict: false)` and `ClassInterface.valid?(cls, ILogger, strict: false)`.
Note that `strict: false` evaluates positional and keyword parameters separately: it does not restrict Ruby 3 bare-keyword-to-positional-`Hash` calls (e.g. `log(foo: :bar)`) unless the interface declares `**nil`.

```ruby
class IClient
  def fetch(url, timeout = 5, retries: 3, &block); end
end

class BadClient
  # Missing keyword name `retries:` and missing `&block`
  def fetch(url, timeout = 5); end

  implements IClient
end
# raises ClassInterface::ImplementationParameterCountError
```

<a name="modules-inheritance--multiple-interfaces"></a>
## Modules, Inheritance & Multiple Interfaces

* Interfaces can be `Class` or `Module` objects (including anonymous `Class.new` / `Module.new`). Prefer `module` for interfaces that should not be instantiated directly (`IService.new` raises `NoMethodError`).
* `implements` accepts multiple interfaces at once: `implements IReadable, IWritable`.
* String/Symbol references resolve relative to the enclosing namespace (splitting `name` on `::`) or from `Object` when prefixed with `::`. They do not search superclass constants (e.g. `Base::IFoo`).
* Inherited methods/constants and methods from `include`, `prepend`, and `extend` satisfy interface requirements.
* Interface inheritance (`class ISub < IBase` or `module ISub; include IBase; end`) combines all ancestor requirements.
* Compact namespace syntax (`class MyApp::Worker`) and anonymous classes (`Class.new { implements IFoo }`) work seamlessly.

```ruby
module IReadable
  def read; end
end

module IWritable
  def write(data); end
end

class Store
  def read = @data
  def write(data) = (@data = data)

  implements IReadable, IWritable
end
```

<a name="runtime-queries--explicit-validation"></a>
## Runtime Queries & Explicit Validation

```ruby
Store.implemented_interfaces          # => [IReadable, IWritable]
Store.implemented_interfaces(false)   # => [IReadable, IWritable] (own only)
Store.implements?(IReadable)          # => true
Store.implements?('IDoesNotExist')    # => false

store = Store.new
store.implements?(IReadable)                  # => true (via Object#implements?)
ClassInterface.implements?(store, IReadable)  # => true (also works for BasicObject)

# Validate without mutating or calling `implements` inside the class body:
ClassInterface.validate!(Store, IReadable, IWritable) # => [IReadable, IWritable]
ClassInterface.valid?(Store, IReadable)               # => true
```

`implemented_interfaces` and `implements?` track declarations made via `implements` without re-validating overridden methods or constants. Interfaces requiring static methods are not inherited from included or prepended modules, because Ruby does not mix in a module's singleton methods.

<a name="error-hierarchy"></a>
## Error Hierarchy

All exceptions inherit from `ClassInterface::Error < StandardError`:

* `ClassInterface::InterfaceNotDefinedError` — interface reference is empty, invalid, non-`Class`/`Module`, or not found.
* `ClassInterface::InterfaceConstantDefinitionError` — interface constant is not a `Class`, `Module`, `nil`, or non-empty `Array` of `Class`/`Module`.
* `ClassInterface::ImplementationIncompleteError` — missing required instance methods, static methods, or constants.
* `ClassInterface::ImplementationParameterCountError` — mismatched method parameter signature (`#method` for instance, `.method` for static).
* `ClassInterface::ImplementationConstantTypeError` — constant value does not match declared type(s).

<a name="migrating-from-1x-to-200"></a>
## Migrating from 1.x to 2.0.0

* Replace implicit example values in interfaces with explicit types:
  * `NAME = ""` → `NAME = String`
  * `TAGS = []` → `TAGS = Array`
  * `META = {}` → `META = Hash`
  * `ENABLED = false` → `ENABLED = ClassInterface::BOOLEAN`
* `implements` is now defined on `Module` instead of top-level `Object`; `extract_caller_path` has been removed.
* Parameter signatures now validate kinds, keyword names, and `&block` rather than raw `.arity`.
* `required_ruby_version` is now `>= 3.0.0`.

<a name="optional-rbs-type-signatures"></a>
## Optional RBS Type Signatures

Optional RBS signatures live in `sig/class_interface.rbs`. Validate them locally with:

```bash
bundle exec rake rbs
# or
rbs -I sig validate
```

<a name="contributing"></a>
## Contributing

Bug reports and pull requests are welcome on GitHub at https://github.com/magynhard/class_interface. This project is intended to be a safe, welcoming space for collaboration, and contributors are expected to adhere to the [Contributor Covenant](http://contributor-covenant.org) code of conduct.
