# frozen_string_literal: true

require 'spec_helper'

RSpec.describe ClassInterface do
  it 'has version 2.0.0' do
    expect(ClassInterface::VERSION).to eq('2.0.0')
  end

  it 'exposes only validate!, valid?, and implements? as public singleton methods on ClassInterface' do
    expect(ClassInterface.singleton_methods(false)).to contain_exactly(:validate!, :valid?, :implements?)
  end

  it 'defines BOOLEAN as [TrueClass, FalseClass] and ANY as nil' do
    expect(ClassInterface::BOOLEAN).to eq([TrueClass, FalseClass])
    expect(ClassInterface::BOOLEAN).to be_frozen
    expect(ClassInterface::ANY).to be_nil
  end

  describe 'error hierarchy' do
    it 'inherits all custom errors from ClassInterface::Error < StandardError' do
      expect(ClassInterface::Error.superclass).to eq(StandardError)
      [
        ClassInterface::ImplementationConstantTypeError,
        ClassInterface::ImplementationIncompleteError,
        ClassInterface::ImplementationParameterCountError,
        ClassInterface::InterfaceConstantDefinitionError,
        ClassInterface::InterfaceNotDefinedError
      ].each do |error_class|
        expect(error_class.superclass).to eq(ClassInterface::Error)
      end
    end
  end

  describe 'global namespace hygiene' do
    it 'does not leak implements or extract_caller_path onto top-level Object instances while providing implements?' do
      obj = Object.new
      expect(obj.respond_to?(:implements, true)).to be(false)
      expect(obj.respond_to?(:extract_caller_path, true)).to be(false)
      expect(obj.respond_to?(:implements?)).to be(true)
    end
  end
end

RSpec.describe 'Constant validation (Option A strict & union types)' do
  it 'accepts an empty interface and implementation' do
    iface = Class.new
    impl = Class.new

    expect { impl.implements(iface) }.not_to raise_error
  end

  it 'accepts ClassInterface::ANY and nil in the interface for any value type' do
    iface = Class.new do
      const_set(:ANY_VALUE, nil)
      const_set(:ANY_ALIAS, ClassInterface::ANY)
    end
    custom_obj = Object.new

    ['hello', 42, [1, 2], { a: 1 }, true, false, nil, custom_obj].each do |sample|
      impl = Class.new do
        const_set(:ANY_VALUE, sample)
        const_set(:ANY_ALIAS, sample)
      end
      expect { impl.implements(iface) }.not_to raise_error
    end
  end

  it 'matches Class types with is_a? including subclasses and Numeric subtypes' do
    base = Class.new
    child = Class.new(base)

    iface = Class.new do
      const_set(:NAME, String)
      const_set(:ITEMS, Array)
      const_set(:CONFIG, Hash)
      const_set(:NUM, Numeric)
      const_set(:INT, Integer)
      const_set(:FLOAT, Float)
      const_set(:OBJ, base)
    end

    [42, 3.14, Rational(1, 2), Complex(1, 2), 100**100].each do |num_value|
      impl = Class.new do
        const_set(:NAME, 'app')
        const_set(:ITEMS, [1, 2])
        const_set(:CONFIG, { env: 'prod' })
        const_set(:NUM, num_value)
        const_set(:INT, 100**100)
        const_set(:FLOAT, 1.5)
        const_set(:OBJ, child.new)
      end

      expect { impl.implements(iface) }.not_to raise_error
    end
  end

  it 'accepts Module types such as Enumerable and custom modules' do
    custom_mod = Module.new
    custom_class = Class.new { include custom_mod }
    iface = Class.new do
      const_set(:ITEMS, Enumerable)
      const_set(:TAGGED, custom_mod)
    end

    impl = Class.new do
      const_set(:ITEMS, { a: 1 })
      const_set(:TAGGED, custom_class.new)
    end

    expect { impl.implements(iface) }.not_to raise_error
  end

  it 'supports union types including ClassInterface::BOOLEAN and NilClass unions' do
    iface = Class.new do
      const_set(:ENABLED, ClassInterface::BOOLEAN)
      const_set(:ID, [Integer, String])
      const_set(:LABEL, [String, NilClass])
    end

    impl_a = Class.new do
      const_set(:ENABLED, true)
      const_set(:ID, 123)
      const_set(:LABEL, nil)
    end

    impl_b = Class.new do
      const_set(:ENABLED, false)
      const_set(:ID, 'abc')
      const_set(:LABEL, 'ok')
    end

    expect { impl_a.implements(iface) }.not_to raise_error
    expect { impl_b.implements(iface) }.not_to raise_error

    bad_bool = Class.new do
      const_set(:ENABLED, 'yes')
      const_set(:ID, 1)
      const_set(:LABEL, 'ok')
    end
    expect { bad_bool.implements(iface) }.to raise_error(
      ClassInterface::ImplementationConstantTypeError,
      /TrueClass \| FalseClass/
    )

    bad_id = Class.new do
      const_set(:ENABLED, true)
      const_set(:ID, 1.5)
      const_set(:LABEL, 'ok')
    end
    expect { bad_id.implements(iface) }.to raise_error(
      ClassInterface::ImplementationConstantTypeError,
      /Integer \| String/
    )
  end

  it 'raises InterfaceConstantDefinitionError for implicit example values and invalid arrays' do
    ['', 'text', 123, 1.5, [], {}, true, false, :sym, [String, 'bad'], [123]].each do |bad_def|
      iface = Class.new { const_set(:BAD_CONST, bad_def) }
      impl = Class.new { const_set(:BAD_CONST, 'anything') }

      expect { impl.implements(iface) }.to raise_error(
        ClassInterface::InterfaceConstantDefinitionError,
        /BAD_CONST/
      )
    end
  end

  it 'raises ImplementationConstantTypeError for mismatched constant types' do
    [
      [String, 1],
      [String, []],
      [Array, '1'],
      [Array, { a: 'b' }],
      [Hash, 'thing'],
      [Hash, ['thing']],
      [Numeric, '1'],
      [Numeric, [1, 2]],
      [Integer, 10.2],
      [Float, 10],
      [Enumerable, 42]
    ].each do |expected_type, actual_value|
      iface = Class.new { const_set(:VAL, expected_type) }
      impl = Class.new { const_set(:VAL, actual_value) }

      expect { impl.implements(iface) }.to raise_error(ClassInterface::ImplementationConstantTypeError)
    end
  end

  it 'raises ImplementationIncompleteError when a required constant is missing' do
    iface = Class.new { const_set(:REQUIRED_CONST, String) }
    impl = Class.new

    expect { impl.implements(iface) }.to raise_error(
      ClassInterface::ImplementationIncompleteError,
      /REQUIRED_CONST/
    )
  end

  it 'accepts constants inherited from a user superclass or included module' do
    mixin = Module.new { const_set(:FROM_MIXIN, 'ok') }
    base = Class.new { const_set(:FROM_BASE, 10) }
    iface = Class.new do
      const_set(:FROM_MIXIN, String)
      const_set(:FROM_BASE, Integer)
    end

    impl = Class.new(base) { include mixin }
    expect { impl.implements(iface) }.not_to raise_error
  end

  it 'does not let top-level Object constants satisfy missing interface constants' do
    stub_const('CI_TOP_LEVEL_SAMPLE', 'top')
    iface = Class.new { const_set(:CI_TOP_LEVEL_SAMPLE, String) }
    impl = Class.new

    expect { impl.implements(iface) }.to raise_error(
      ClassInterface::ImplementationIncompleteError,
      /CI_TOP_LEVEL_SAMPLE/
    )
  end
end

RSpec.describe 'Method completeness, signatures, inheritance, and non-instantiation' do
  it 'never calls .new on either the interface or the implementation' do
    iface = Class.new do
      def initialize(_required_arg)
        raise 'interface initialize must not run'
      end

      private_class_method :new

      def call(value); end
    end

    impl = Class.new do
      def initialize(_required_arg)
        raise 'implementation initialize must not run'
      end

      private_class_method :new

      def call(value) = value
    end

    expect { impl.implements(iface) }.not_to raise_error
  end

  it 'matches required, optional, rest, post-required, keyword, keyrest, nokey, block, and forwarding signatures' do
    iface = Class.new do
      def req(a, b); end
      def opt(a, b = 1); end
      def rest(a, *items, tail); end
      def kw(a:, b: 2); end
      def kw_rest(**opts); end
      def no_kw(**nil); end
      def with_block(a, &blk); end
      def fwd(...); end
      def self.build(id, name: 'x'); end
    end

    impl = Class.new do
      # Parameter names and keyword order intentionally differ from interface
      def req(x, y) = [x, y]
      def opt(x, y = 99) = [x, y]
      def rest(head, *body, last_item) = [head, body, last_item]
      def kw(b: 5, a:) = [a, b]
      def kw_rest(**options) = options
      def no_kw(**nil) = :ok
      def with_block(x, &block) = block ? block.call(x) : x
      def fwd(...) = :forwarded
      def self.build(identifier, name: 'y') = [identifier, name]
    end

    expect { impl.implements(iface) }.not_to raise_error
  end

  it 'detects subtle signature mismatches missed by naive arity checks' do
    cases = [
      ['req vs keyreq', proc { def m(a); end }, proc { def m(a:); end }],
      ['opt vs rest', proc { def m(a, b = 1); end }, proc { def m(a, *b); end }],
      ['missing block', proc { def m(a, &b); end }, proc { def m(a); end }],
      ['extra required param', proc { def m(a); end }, proc { def m(a, b); end }],
      ['missing keyword name', proc { def m(a:); end }, proc { def m(b:); end }],
      ['keyrest mismatch', proc { def m(**k); end }, proc { def m; end }],
      ['nokey mismatch', proc { def m(**nil); end }, proc { def m; end }]
    ]

    cases.each do |label, iface_def, impl_def|
      iface = Class.new(&iface_def)
      impl = Class.new(&impl_def)

      expect { impl.implements(iface) }.to raise_error(
        ClassInterface::ImplementationParameterCountError,
        /#m/
      ), "Expected mismatch for #{label}"
    end
  end

  it 'reports static method mismatches using dot notation' do
    iface = Class.new do
      def self.create(name, role:); end
    end

    impl = Class.new do
      def self.create(name); end
    end

    expect { impl.implements(iface) }.to raise_error(
      ClassInterface::ImplementationParameterCountError,
      /\.create/
    )
  end

  it 'distinguishes instance methods from static methods and rejects private methods' do
    iface = Class.new { def run; end }

    only_static = Class.new { def self.run; end }
    expect { only_static.implements(iface) }.to raise_error(
      ClassInterface::ImplementationIncompleteError,
      /missing instance methods/
    )

    only_private = Class.new do
      private

      def run; end
    end
    expect { only_private.implements(iface) }.to raise_error(
      ClassInterface::ImplementationIncompleteError,
      /missing instance methods/
    )
  end

  it 'supports inherited, included, prepended, and extended methods on implementation' do
    base = Class.new { def from_base; end }
    inc_mod = Module.new { def from_include; end }
    prep_mod = Module.new { def from_prepend; end }
    ext_mod = Module.new { def from_extend; end }

    iface = Class.new do
      def from_base; end
      def from_include; end
      def from_prepend; end
      def self.from_extend; end
    end

    impl = Class.new(base) do
      include inc_mod
      prepend prep_mod
      extend ext_mod
    end

    expect { impl.implements(iface) }.not_to raise_error
  end

  it 'supports module-based interfaces and interface inheritance' do
    base_iface = Module.new do
      const_set(:BASE_KEY, String)
      def base_action(id); end
    end

    sub_iface = Module.new do
      include base_iface
      const_set(:SUB_KEY, Integer)
      def sub_action; end
    end

    valid_impl = Class.new do
      const_set(:BASE_KEY, 'k')
      const_set(:SUB_KEY, 1)
      def base_action(id) = id
      def sub_action = :ok
    end

    incomplete_impl = Class.new do
      const_set(:SUB_KEY, 1)
      def sub_action = :ok
    end

    expect { valid_impl.implements(sub_iface) }.not_to raise_error
    expect { incomplete_impl.implements(sub_iface) }.to raise_error(
      ClassInterface::ImplementationIncompleteError,
      /base_action.*BASE_KEY/m
    )
  end

  it 'supports class interface inheritance including static methods' do
    parent_iface = Class.new do
      def self.build(name); end
      def run; end
    end

    child_iface = Class.new(parent_iface) do
      def self.version; end
    end

    valid_impl = Class.new do
      def self.build(name) = name
      def self.version = 1
      def run; end
    end

    expect { valid_impl.implements(child_iface) }.not_to raise_error

    missing_parent_static = Class.new do
      def self.version = 1
      def run; end
    end

    expect { missing_parent_static.implements(child_iface) }.to raise_error(
      ClassInterface::ImplementationIncompleteError,
      /build/
    )
  end
end

RSpec.describe 'Scoping, multiple interfaces, and runtime queries' do
  it 'resolves compact class namespaces, relative nested strings, symbols, and ::root names' do
    outer = Module.new
    stub_const('CINamespace', outer)

    module CINamespace
      module ILocal
        def ping; end
      end

      module Nested
        class Client
          def ping = :pong
          implements 'ILocal'
        end

        class CompactClient; end
      end

      class ::CINamespace::Nested::CompactClient
        def ping = :pong
        implements :ILocal
      end
    end

    expect(CINamespace::Nested::Client.implements?(CINamespace::ILocal)).to be(true)
    expect(CINamespace::Nested::CompactClient.implements?('::CINamespace::ILocal')).to be(true)
  end

  it 'supports implementing multiple interfaces and querying implemented_interfaces / implements?' do
    parent_i = Module.new { def a; end }
    child_i = Module.new { include parent_i; def b; end }
    other_i = Module.new { def c; end }

    base = Class.new do
      def a; end
      def b; end
      def c; end
    end

    returned = base.implements(child_i, other_i)
    expect(returned).to eq([child_i, other_i])

    sub = Class.new(base)

    expect(base.implemented_interfaces).to contain_exactly(child_i, other_i)
    expect(base.implements?(child_i)).to be(true)
    expect(base.implements?(parent_i)).to be(true)
    expect(base.implements?(other_i)).to be(true)
    expect(base.implements?('INotDefined')).to be(false)

    expect(sub.implemented_interfaces(false)).to eq([])
    expect(sub.implemented_interfaces(true)).to contain_exactly(child_i, other_i)
    expect(sub.implements?(parent_i)).to be(true)
  end

  it 'works with ClassInterface.validate! and ClassInterface.valid? on modules and anonymous classes' do
    iface = Module.new { def work(n); end }
    good = Module.new { def work(n) = n * 2 }
    bad = Class.new

    expect(ClassInterface.validate!(good, iface)).to eq([iface])
    expect(ClassInterface.valid?(good, iface)).to be(true)
    expect(ClassInterface.valid?(bad, iface)).to be(false)
    expect { ClassInterface.validate!('not_a_class', iface) }.to raise_error(ArgumentError)
    expect { ClassInterface.validate!(good) }.to raise_error(ArgumentError)
  end

  it 'raises InterfaceNotDefinedError for missing, malformed, whitespace-padded, or non-Module references' do
    stub_const('CI_NOT_A_MODULE', 'just a string')
    impl = Class.new

    ['IDoesNotExist', '', '   ', ' String ', 'A::::B', 'A::', '::', 'CI_NOT_A_MODULE', CI_NOT_A_MODULE, 123, nil].each do |ref|
      expect { impl.implements(ref) }.to raise_error(ClassInterface::InterfaceNotDefinedError)
    end
  end

  it 'rejects protected instance and static methods and ignores protected methods on interfaces' do
    iface_pub = Class.new { def run; end }
    impl_prot = Class.new { protected; def run; end }
    expect(ClassInterface.valid?(impl_prot, iface_pub)).to be(false)

    iface_static_pub = Class.new { def self.run; end }
    impl_static_prot = Class.new do
      class << self
        protected

        def run; end
      end
    end
    expect(ClassInterface.valid?(impl_static_prot, iface_static_pub)).to be(false)

    iface_prot = Class.new { protected; def secret; end }
    expect(ClassInterface.valid?(Class.new, iface_prot)).to be(true)
  end

  it 'handles BasicObject constants safely without invoking method_missing' do
    iface_bo = Class.new { const_set(:OBJ, BasicObject) }
    iface_str = Class.new { const_set(:OBJ, String) }
    impl_bo = Class.new { const_set(:OBJ, BasicObject.new) }

    expect(ClassInterface.valid?(impl_bo, iface_bo)).to be(true)
    expect(ClassInterface.valid?(impl_bo, iface_str)).to be(false)

    proxy = Class.new(BasicObject) do
      def method_missing(name, *) = "intercepted:#{name}"
    end.new
    impl_proxy = Class.new { const_set(:OBJ, proxy) }
    expect(ClassInterface.valid?(impl_proxy, iface_str)).to be(false)
    expect { ClassInterface.validate!(impl_proxy, iface_str) }.to raise_error(
      ClassInterface::ImplementationConstantTypeError,
      /String expected/
    )
  end

  it 'honors private, protected, and undef_method in sub-interfaces' do
    base_i = Class.new { def foo(a); end }
    sub_priv = Class.new(base_i) { private :foo }
    sub_undef = Class.new(base_i) { undef_method :foo }

    expect(ClassInterface.valid?(Class.new, sub_priv)).to be(true)
    expect(ClassInterface.valid?(Class.new { def foo(a); end }, sub_undef)).to be(true)

    base_s = Class.new { def self.build(a); end }
    sub_s_priv = Class.new(base_s) { private_class_method :build }
    sub_s_undef = Class.new(base_s) { class << self; undef_method :build; end }

    expect(ClassInterface.valid?(Class.new, sub_s_priv)).to be(true)
    expect(ClassInterface.valid?(Class.new { def self.build(a); end }, sub_s_undef)).to be(true)
  end

  it 'matches Ruby constant precedence with prepend and avoids triggering unrelated autoloads' do
    prep = Module.new { const_set(:VAL, 'from_prep') }
    impl_p = Class.new do
      prepend prep
      const_set(:VAL, 123)
    end
    iface_int = Class.new { const_set(:VAL, Integer) }
    expect(ClassInterface.valid?(impl_p, iface_int)).to be(true)

    base_prep = Module.new { const_set(:VAL, 456) }
    base_cls = Class.new do
      prepend base_prep
      const_set(:VAL, 'from_base')
    end
    child_cls = Class.new(base_cls)
    expect(ClassInterface.valid?(child_cls, iface_int)).to be(true)

    iface_prep = Class.new do
      prepend Module.new { const_set(:X, String) }
      const_set(:X, Integer)
    end
    expect(ClassInterface.valid?(Class.new { const_set(:X, 1) }, iface_prep)).to be(true)

    impl_auto = Class.new { autoload :NonExistentHeavyConst, '/nonexistent/path/to/file.rb' }
    expect { ClassInterface.validate!(impl_auto, Class.new) }.not_to raise_error
  end

  it 'formats anonymous *, **, &, ..., and attr_writer parameters cleanly' do
    iface_star = Class.new { def m(*); end }
    expect { Class.new { def m; end }.implements(iface_star) }.to raise_error(
      ClassInterface::ImplementationParameterCountError,
      /expected \(\*\)/
    )

    iface_dstar = Class.new { def m(**); end }
    expect { Class.new { def m; end }.implements(iface_dstar) }.to raise_error(
      ClassInterface::ImplementationParameterCountError,
      /expected \(\*\*\)/
    )

    iface_amp = Class.new { def m(&); end }
    expect { Class.new { def m; end }.implements(iface_amp) }.to raise_error(
      ClassInterface::ImplementationParameterCountError,
      /expected \(&\)/
    )

    iface_fwd = Class.new { def m(...); end }
    expect { Class.new { def m(*args, **kw); end }.implements(iface_fwd) }.to raise_error(
      ClassInterface::ImplementationParameterCountError,
      /expected \(\*, \*\*, &\)/
    )

    iface_writer = Class.new { attr_writer :value }
    expect { Class.new { def value=(a, b); end }.implements(iface_writer) }.to raise_error(
      ClassInterface::ImplementationParameterCountError,
      /expected \(_\)/
    )
  end

  it 'does not inherit static-method interfaces from included or prepended modules' do
    i_static = Module.new { def self.create; end }
    mod_impl = Module.new do
      def self.create; end
      implements i_static
    end
    cls_inc = Class.new { include mod_impl }

    expect(mod_impl.implements?(i_static)).to be(true)
    expect(cls_inc.implements?(i_static)).to be(false)
    expect(cls_inc.implemented_interfaces(true)).to eq([])
  end

  it 'preserves BasicObject subclass ancestors when Kernel is included' do
    i_k = Module.new { def y; end }
    bo_parent = Class.new(BasicObject) do
      def y; end
      implements i_k
    end
    bo_child = Class.new(bo_parent) { include Kernel }

    expect(bo_child.implements?(i_k)).to be(true)
    expect(bo_child.implemented_interfaces).to contain_exactly(i_k)

    bo_iface = Class.new(BasicObject) { def from_base; end }
    bo_iface_sub = Class.new(bo_iface) do
      include Kernel
      def from_sub; end
    end
    expect(ClassInterface.valid?(Class.new { def from_sub; end }, bo_iface_sub)).to be(false)
    expect(ClassInterface.valid?(Class.new { def from_base; end; def from_sub; end }, bo_iface_sub)).to be(true)
  end

  it 'does not report Object, Kernel, or BasicObject as implemented for Class-based interfaces' do
    ci = Class.new { def foo; end }
    cimp = Class.new do
      def foo; end
      implements ci
    end

    expect(cimp.implements?(ci)).to be(true)
    expect(cimp.implements?(Object)).to be(false)
    expect(cimp.implements?(Kernel)).to be(false)
    expect(cimp.implements?(BasicObject)).to be(false)
  end

  it 'handles single return value, duplicate deduplication, atomicity, and ArgumentError propagation' do
    i1 = Module.new { def a; end }
    i2 = Module.new { def b; end }
    cls = Class.new { def a; end }

    expect(cls.implements(i1)).to eq(i1)
    expect(cls.implements(i1, i1)).to eq(i1)
    expect(cls.implemented_interfaces).to eq([i1])

    fresh = Class.new { def a; end }
    expect { fresh.implements(i1, i2) }.to raise_error(ClassInterface::ImplementationIncompleteError)
    expect(fresh.implemented_interfaces).to eq([])

    expect { ClassInterface.valid?(fresh) }.to raise_error(ArgumentError)
    expect { ClassInterface.valid?('not_a_module', i1) }.to raise_error(ArgumentError)
  end

  it 'supports Object#implements? and ClassInterface.implements? on instances, immediates, frozen objects, and BasicObjects' do
    parent_i = Module.new { def ping; end }
    child_i = Module.new { include parent_i; def pong; end }
    klass = Class.new do
      def ping = :ping
      def pong = :pong
      implements child_i
    end
    sub_klass = Class.new(klass)

    inst = klass.new
    sub_inst = sub_klass.new
    frozen_inst = klass.new.freeze

    expect(inst.implements?(child_i)).to be(true)
    expect(inst.implements?(parent_i)).to be(true)
    expect(inst.implements?('IDoesNotExist')).to be(false)
    expect(sub_inst.implements?(child_i)).to be(true)
    expect(frozen_inst.implements?(child_i)).to be(true)
    expect(inst.singleton_class.ancestors).to include(klass) # no error; verify no eigenclass mutation needed
    expect { Object.instance_method(:implements?) }.not_to raise_error

    [42, :sym, nil, true, false].each do |immediate|
      expect(immediate.implements?(child_i)).to be(false)
      expect(ClassInterface.implements?(immediate, child_i)).to be(false)
    end

    expect(ClassInterface.implements?(klass, child_i)).to be(true)
    expect(ClassInterface.implements?(inst, child_i)).to be(true)

    bo_iface = Module.new { def ok; end }
    bo_cls = Class.new(BasicObject) do
      def ok = true
      implements bo_iface
    end
    expect(ClassInterface.implements?(bo_cls.new, bo_iface)).to be(true)
    expect(ClassInterface.implements?(BasicObject.new, bo_iface)).to be(false)

    evil_sub = Class.new { def self.implements?(_x) = :evil }
    expect(ClassInterface.implements?(evil_sub, child_i)).to be(false)
    expect(evil_sub.new.implements?(child_i)).to be(false)

    expect { ClassInterface.validate!(BasicObject.new, child_i) }.to raise_error(ArgumentError)
    expect { ClassInterface.valid?(BasicObject.new, child_i) }.to raise_error(ArgumentError)
    expect(ClassInterface.implements?(Object.new, BasicObject.new)).to be(false)
    expect { Class.new.implements(BasicObject.new) }.to raise_error(ClassInterface::InterfaceNotDefinedError)

    bad_bo_iface = Class.new { const_set(:X, BasicObject.new) }
    expect { Class.new { const_set(:X, 1) }.implements(bad_bo_iface) }.to raise_error(
      ClassInterface::InterfaceConstantDefinitionError
    )
    bad_bo_union_iface = Class.new { const_set(:X, [BasicObject.new]) }
    expect { Class.new { const_set(:X, 1) }.implements(bad_bo_union_iface) }.to raise_error(
      ClassInterface::InterfaceConstantDefinitionError
    )
  end

  it 'resolves String/Symbol references relative to obj.class rather than caller namespace' do
    ns_a = Module.new
    ns_b = Module.new
    stub_const('CIRelA', ns_a)
    stub_const('CIRelB', ns_b)

    module CIRelA
      module IFoo
        def ping; end
      end

      class Service
        def ping = :ok
        implements IFoo
      end
    end

    module CIRelB
      def self.check(obj, ref) = obj.implements?(ref)
    end

    svc = CIRelA::Service.new
    expect(CIRelB.check(svc, 'IFoo')).to be(true)
    expect(CIRelB.check(svc, '::CIRelA::IFoo')).to be(true)
    expect(CIRelB.check(svc, '::CIRelB::IFoo')).to be(false)
  end

  it 'keeps single-mismatch errors concise without the multiple-mismatch header' do
    iface = Class.new do
      const_set(:PORT, Integer)
      def start(port); end
    end

    bad_sig = Class.new do
      const_set(:PORT, 80)
      def start; end
    end
    expect { bad_sig.implements(iface) }.to raise_error(ClassInterface::ImplementationParameterCountError) do |err|
      expect(err.message).not_to include('Multiple method parameter mismatches')
      expect(err.message).to include('#start')
    end

    bad_const = Class.new do
      const_set(:PORT, '80')
      def start(port) = port
    end
    expect { bad_const.implements(iface) }.to raise_error(ClassInterface::ImplementationConstantTypeError) do |err|
      expect(err.message).not_to include('Multiple constant type mismatches')
      expect(err.message).to include('::PORT')
    end
  end

  it 'aggregates multiple method signature and constant type mismatches into one error message' do
    iface = Class.new do
      const_set(:PORT, Integer)
      const_set(:HOST, String)
      def start(port); end
      def self.build(name); end
    end

    bad_sigs = Class.new do
      const_set(:PORT, 80)
      const_set(:HOST, 'localhost')
      def start(port, extra); end
      def self.build; end
    end

    expect { bad_sigs.implements(iface) }.to raise_error(ClassInterface::ImplementationParameterCountError) do |err|
      expect(err.message).to include('Multiple method parameter mismatches')
      expect(err.message).to include('#start')
      expect(err.message).to include('.build')
    end

    bad_consts = Class.new do
      const_set(:PORT, '80')
      const_set(:HOST, 123)
      def start(port) = port
      def self.build(name) = name
    end

    expect { bad_consts.implements(iface) }.to raise_error(ClassInterface::ImplementationConstantTypeError) do |err|
      expect(err.message).to include('Multiple constant type mismatches')
      expect(err.message).to include('::PORT')
      expect(err.message).to include('::HOST')
    end
  end

  describe 'Liskov-compatible signature checking (strict: false)' do
    it 'accepts call-compatible more flexible implementations' do
      compatible_cases = [
        ['extra optional positional', proc { def m(a); end }, proc { def m(a, b = 1); end }],
        ['splat accepts positional', proc { def m(a, b); end }, proc { def m(*args); end }],
        ['required relaxed to optional', proc { def m(a, b); end }, proc { def m(a, b = 1); end }],
        ['extra optional keyword', proc { def m(msg); end }, proc { def m(msg, level: :info); end }],
        ['keyrest accepts expected keywords', proc { def m(a:, b: 1); end }, proc { def m(**opts); end }],
        ['required keyword relaxed to optional', proc { def m(a:); end }, proc { def m(a: 1); end }],
        ['omitted block', proc { def m(a, &blk); end }, proc { def m(a); end }],
        ['added block', proc { def m(a); end }, proc { def m(a, &blk); end }],
        ['forwarding accepts everything', proc { def m(a, b:, &blk); end }, proc { def m(...); end }],
        ['nokey relaxed on impl', proc { def m(a, **nil); end }, proc { def m(a); end }],
        ['nokey on impl with zero-arg interface', proc { def m; end }, proc { def m(**nil); end }],
        ['post-required opt before req', proc { def m(a = 1, b); end }, proc { def m(a, b = 1); end }],
        ['req opt req implemented by req rest req', proc { def m(a, b = 1, c); end }, proc { def m(a, *rest, b); end }],
        ['two req implemented by splat and post-req', proc { def m(a, b); end }, proc { def m(*args, b); end }],
        ['nokey on interface with opt keyword on impl', proc { def m(a, **nil); end }, proc { def m(a, b: 1); end }],
        ['ruby2_keywords accepts expected keywords', proc { def m(a, b:); end }, proc { ruby2_keywords def m(*args); end }]
      ]

      compatible_cases.each do |label, iface_def, impl_def|
        iface = Class.new(&iface_def)
        impl = Class.new(&impl_def)

        expect(ClassInterface.valid?(impl, iface, strict: true)).to be(false), "Expected strict mismatch for #{label}"
        expect(ClassInterface.valid?(impl, iface, strict: false)).to be(true), "Expected compatible match for #{label}"
        expect { impl.implements(iface, strict: false) }.not_to raise_error
      end
    end

    it 'rejects incompatible implementations even with strict: false' do
      incompatible_cases = [
        ['extra required positional', proc { def m(a); end }, proc { def m(a, b); end }],
        ['narrower max positional', proc { def m(a, b = 1); end }, proc { def m(a); end }],
        ['extra required keyword', proc { def m(a); end }, proc { def m(a, extra:); end }],
        ['missing expected required keyword', proc { def m(a:); end }, proc { def m; end }],
        ['missing expected optional keyword', proc { def m(a: 1); end }, proc { def m; end }],
        ['interface keyrest without impl keyrest', proc { def m(**opts); end }, proc { def m(a: 1); end }],
        ['nokey on impl with positional interface', proc { def m(a); end }, proc { def m(a, **nil); end }],
        ['req opt req narrower max', proc { def m(a, b = 1, c); end }, proc { def m(a, b); end }],
        ['two opt narrowed to req and opt', proc { def m(a = 1, b = 2); end }, proc { def m(a, b = 1); end }],
        ['keyword interface vs plain splat', proc { def m(a, b:); end }, proc { def m(*args); end }],
        ['req keyword with keyrest vs req keyword only', proc { def m(a:, **opts); end }, proc { def m(a:); end }]
      ]

      incompatible_cases.each do |label, iface_def, impl_def|
        iface = Class.new(&iface_def)
        impl = Class.new(&impl_def)

        expect(ClassInterface.valid?(impl, iface, strict: false)).to be(false), "Expected incompatibility for #{label}"
        expect { ClassInterface.validate!(impl, iface, strict: false) }.to raise_error(
          ClassInterface::ImplementationParameterCountError
        ), "Expected error for #{label}"
      end
    end
  end
end
