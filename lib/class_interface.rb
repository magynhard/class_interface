# frozen_string_literal: true

require_relative 'class_interface/version'

require_relative 'custom_errors/error'
require_relative 'custom_errors/implementation_constant_type_error'
require_relative 'custom_errors/implementation_incomplete_error'
require_relative 'custom_errors/implementation_parameter_count_error'
require_relative 'custom_errors/interface_constant_definition_error'
require_relative 'custom_errors/interface_not_defined_error'

# Validates Ruby classes and modules against interface contracts without
# instantiating them.
#
# Interfaces may be classes or modules declaring:
# - required public instance methods (including parameter signature matching)
# - required public static/singleton methods (including parameter signature matching)
# - required constants whose values must be a `Class`, a `Module`, `nil` (any value),
#   or a non-empty `Array` of `Class`/`Module` objects (union type)
#
# @example Validate a class via the Module#implements DSL
#   class IGreeter
#     GREETING = String
#     def greet(name); end
#   end
#
#   class Greeter
#     GREETING = 'Hello'
#     def greet(name) = "#{GREETING}, #{name}!"
#     implements IGreeter
#   end
module ClassInterface
  # Convenience union type for boolean constants (`true` or `false`).
  #
  # @example
  #   class IFeatureFlag
  #     ENABLED = ClassInterface::BOOLEAN
  #   end
  BOOLEAN = [TrueClass, FalseClass].freeze

  # Readable alias for `nil` allowing any value type for a required constant.
  #
  # @example
  #   class IService
  #     META = ClassInterface::ANY
  #   end
  ANY = nil

  # Root ancestor modules excluded when inspecting user-defined methods and constants.
  ROOT_ANCESTORS = [Object, Kernel, BasicObject, Module, Class].freeze

  TERMINAL_ANCESTORS = [Object, BasicObject, Module, Class].freeze
  KERNEL_IS_A = Kernel.instance_method(:is_a?)
  KERNEL_CLASS = Kernel.instance_method(:class)
  KERNEL_INSPECT = Kernel.instance_method(:inspect)
  private_constant :TERMINAL_ANCESTORS, :KERNEL_IS_A, :KERNEL_CLASS, :KERNEL_INSPECT

  # Validate that `implementation` completely satisfies every interface in `interfaces`.
  #
  # Never instantiates either the interface or the implementation.
  #
  # @param implementation [Module, Class] class or module being validated
  # @param interfaces [Array<Module, Class, String, Symbol>] one or more interface references
  # @param strict [Boolean] when `true` (default), method parameter signatures must match exactly;
  #   when `false`, Liskov call-compatible signatures are accepted (note: positional and keyword
  #   parameters are checked separately, so Ruby 3 bare-keyword-to-positional-`Hash` calls on an
  #   interface method without `**nil` are not restricted)
  # @return [Array<Module>] resolved interface classes/modules
  # @raise [ArgumentError] if `implementation` is not a `Module`/`Class` or no interfaces are given
  # @raise [InterfaceNotDefinedError] if an interface reference cannot be resolved to a `Class`/`Module`
  # @raise [InterfaceConstantDefinitionError] if an interface defines an invalid constant type
  # @raise [ImplementationIncompleteError] if required methods or constants are missing
  # @raise [ImplementationParameterCountError] if one or more method parameter signatures do not match
  # @raise [ImplementationConstantTypeError] if one or more constant values do not match the declared type(s)
  #
  # @example Validate an anonymous class explicitly
  #   iface = Module.new { def call(x); end }
  #   klass = Class.new { def call(x) = x }
  #   ClassInterface.validate!(klass, iface)
  #   # => [iface]
  #
  # @example Allow Liskov-compatible flexible signatures
  #   iface = Module.new { def log(msg); end }
  #   klass = Class.new { def log(msg, level: :info) = [msg, level] }
  #   ClassInterface.validate!(klass, iface, strict: false)
  #   # => [iface]
  def self.validate!(implementation, *interfaces, strict: true)
    unless KERNEL_IS_A.bind_call(implementation, Module)
      raise ArgumentError, "implementation must be a Class or Module, got #{KERNEL_CLASS.bind_call(implementation)}"
    end
    raise ArgumentError, 'at least one interface must be provided' if interfaces.empty?

    interfaces.map do |interface_spec|
      interface = resolve_interface(interface_spec, context: implementation)
      interface_constants = collect_constants_map(interface)
      validate_interface_constants!(interface, interface_constants)

      instance_methods = collect_instance_methods(interface)
      static_methods = collect_static_methods(interface)

      validate_completeness!(implementation, interface, instance_methods, static_methods, interface_constants.keys)
      validate_method_signatures!(implementation, interface, instance_methods, static_methods, strict: strict)
      validate_constant_types!(implementation, interface, interface_constants)
      interface
    end
  end

  # Check whether `implementation` satisfies every interface in `interfaces`
  # without raising {Error}.
  #
  # @param implementation [Module, Class] class or module being checked
  # @param interfaces [Array<Module, Class, String, Symbol>] one or more interface references
  # @param strict [Boolean] when `true` (default), require exact signatures; when `false`, allow Liskov-compatible signatures
  # @return [Boolean] `true` if all interfaces are satisfied, `false` otherwise
  #
  # @example
  #   iface = Module.new { def run; end }
  #   ClassInterface.valid?(Class.new { def run; end }, iface)
  #   # => true
  #   ClassInterface.valid?(Class.new, iface)
  #   # => false
  def self.valid?(implementation, *interfaces, strict: true)
    validate!(implementation, *interfaces, strict: strict)
    true
  rescue Error
    false
  end

  # Check whether a class, module, or any object instance (including `BasicObject`
  # instances) has declared {#implements} for `interface_constant` or a sub-interface of it.
  #
  # @param target [Object, BasicObject, Module, Class] class, module, or instance to inspect
  # @param interface_constant [Module, Class, String, Symbol] interface reference to check
  # @return [Boolean] `true` if implemented, `false` otherwise (including when the reference cannot be resolved)
  #
  # @example Check an instance or a BasicObject
  #   ClassInterface.implements?(service, IService)
  #   ClassInterface.implements?(BasicObject.new, IService)
  def self.implements?(target, interface_constant)
    target_mod = KERNEL_IS_A.bind_call(target, Module) ? target : KERNEL_CLASS.bind_call(target)
    MODULE_IMPLEMENTS_P.bind_call(target_mod, interface_constant)
  end

  def self.resolve_interface(interface_spec, context:)
    return interface_spec if KERNEL_IS_A.bind_call(interface_spec, Module)

    unless KERNEL_IS_A.bind_call(interface_spec, String) || KERNEL_IS_A.bind_call(interface_spec, Symbol)
      raise InterfaceNotDefinedError, "Interface '#{safe_inspect(interface_spec)}' is not defined"
    end

    raw_name = interface_spec.to_s
    if raw_name.empty? || raw_name.match?(/\s/)
      raise InterfaceNotDefinedError, "Interface '#{interface_spec}' is not defined"
    end

    if raw_name.start_with?('::')
      relative_name = raw_name.sub(/\A::/, '')
      scopes = [Object]
    else
      relative_name = raw_name
      scopes = resolution_scopes(context)
    end

    segments = relative_name.split('::', -1)
    if segments.empty? || segments.any?(&:empty?)
      raise InterfaceNotDefinedError, "Interface '#{interface_spec}' is not defined"
    end

    scopes.each do |scope|
      candidate = lookup_constant_chain(scope, segments)
      return candidate if candidate.is_a?(Module)
    end

    raise InterfaceNotDefinedError, "Interface '#{interface_spec}' is not defined"
  end
  private_class_method :resolve_interface

  def self.resolution_scopes(context)
    scopes = []
    if context.is_a?(Module) && context.name && !context.name.empty?
      parts = context.name.split('::')
      while parts.any?
        resolved = lookup_constant_chain(Object, parts)
        scopes << resolved if resolved.is_a?(Module)
        parts.pop
      end
    end
    scopes << Object unless scopes.include?(Object)
    scopes
  end
  private_class_method :resolution_scopes

  def self.lookup_constant_chain(root, segments)
    current = root
    segments.each do |segment|
      return nil unless current.is_a?(Module) && current.const_defined?(segment, false)

      current = current.const_get(segment, false)
    end
    current
  rescue NameError
    nil
  end
  private_class_method :lookup_constant_chain

  def self.user_ancestors(mod)
    mod.ancestors
       .take_while { |ancestor| !TERMINAL_ANCESTORS.include?(ancestor) }
       .reject { |ancestor| ancestor == Kernel }
  end
  private_class_method :user_ancestors

  def self.constant_lookup_order(mod)
    [mod, *user_ancestors(mod)].uniq
  end
  private_class_method :constant_lookup_order

  def self.singleton_root?(ancestor)
    ancestor == Object.singleton_class ||
      ancestor == BasicObject.singleton_class ||
      ancestor == Module.singleton_class ||
      ancestor == Class.singleton_class ||
      ROOT_ANCESTORS.include?(ancestor)
  end
  private_class_method :singleton_root?

  def self.collect_instance_methods(interface)
    collected = user_ancestors(interface).each_with_object([]) do |ancestor, list|
      ancestor.public_instance_methods(false).each do |method_name|
        list << method_name unless list.include?(method_name)
      end
    end
    collected & interface.public_instance_methods(true)
  end
  private_class_method :collect_instance_methods

  def self.collect_static_methods(interface)
    collected = interface.singleton_class.ancestors
                         .take_while { |ancestor| !singleton_root?(ancestor) }
                         .each_with_object([]) do |ancestor, list|
      ancestor.public_instance_methods(false).each do |method_name|
        list << method_name unless list.include?(method_name)
      end
    end
    collected & interface.public_methods(true)
  end
  private_class_method :collect_static_methods

  def self.collect_constant_names(mod)
    constant_lookup_order(mod).each_with_object([]) do |ancestor, names|
      ancestor.constants(false).each do |const_name|
        names << const_name unless names.include?(const_name)
      end
    end
  end
  private_class_method :collect_constant_names

  def self.collect_constants_map(mod)
    constant_lookup_order(mod).each_with_object({}) do |ancestor, map|
      ancestor.constants(false).each do |const_name|
        map[const_name] = ancestor.const_get(const_name, false) unless map.key?(const_name)
      end
    end
  end
  private_class_method :collect_constants_map

  def self.resolve_constant_value(mod, const_name)
    constant_lookup_order(mod).each do |ancestor|
      return ancestor.const_get(const_name, false) if ancestor.constants(false).include?(const_name)
    end
    nil
  end
  private_class_method :resolve_constant_value

  def self.valid_constant_type_definition?(value)
    return true if value.equal?(nil) || KERNEL_IS_A.bind_call(value, Module)

    KERNEL_IS_A.bind_call(value, Array) && !value.empty? && value.all? { |entry| KERNEL_IS_A.bind_call(entry, Module) }
  end
  private_class_method :valid_constant_type_definition?

  def self.validate_interface_constants!(interface, interface_constants)
    invalid = interface_constants.each_with_object([]) do |(const_name, value), list|
      list << const_name unless valid_constant_type_definition?(value)
    end
    return if invalid.empty?

    raise InterfaceConstantDefinitionError,
          "Value of constant(s) '#{invalid.join(' ')}' of interface '#{display_name(interface)}' " \
          'must be a Class, Module, nil, or a non-empty Array of Class/Module objects'
  end
  private_class_method :validate_interface_constants!

  def self.validate_completeness!(implementation, interface, instance_methods, static_methods, constant_names)
    missing_instance = instance_methods - implementation.public_instance_methods(true)
    missing_static = static_methods - implementation.public_methods(true)
    missing_constants = constant_names - collect_constant_names(implementation)
    return if missing_instance.empty? && missing_static.empty? && missing_constants.empty?

    message = "\nThe interface '#{display_name(interface)}' was not completely implemented in '#{display_name(implementation)}'."
    message += "\n  - missing instance methods:\n      #{missing_instance.join(' ')}" if missing_instance.any?
    message += "\n  - missing static methods:\n      #{missing_static.join(' ')}" if missing_static.any?
    message += "\n  - missing constants:\n      #{missing_constants.join(' ')}" if missing_constants.any?
    raise ImplementationIncompleteError, message
  end
  private_class_method :validate_completeness!

  def self.validate_method_signatures!(implementation, interface, instance_methods, static_methods, strict: true)
    impl_label = display_name(implementation)
    iface_label = display_name(interface)
    mismatches = []

    instance_methods.each do |method_name|
      expected_params = interface.instance_method(method_name).parameters
      actual_params = implementation.instance_method(method_name).parameters
      next if parameters_match?(expected_params, actual_params, strict: strict)

      mismatches << "Parameters of instance method '#{impl_label}##{method_name}' do not match interface " \
                    "'#{iface_label}##{method_name}' (given (#{format_parameters(actual_params)}), " \
                    "expected (#{format_parameters(expected_params)}))"
    end

    static_methods.each do |method_name|
      expected_params = interface.method(method_name).parameters
      actual_params = implementation.method(method_name).parameters
      next if parameters_match?(expected_params, actual_params, strict: strict)

      mismatches << "Parameters of static method '#{impl_label}.#{method_name}' do not match interface " \
                    "'#{iface_label}.#{method_name}' (given (#{format_parameters(actual_params)}), " \
                    "expected (#{format_parameters(expected_params)}))"
    end

    return if mismatches.empty?
    raise ImplementationParameterCountError, mismatches.first if mismatches.length == 1

    raise ImplementationParameterCountError,
          "\nMultiple method parameter mismatches for interface '#{iface_label}' in '#{impl_label}':\n  - " \
          "#{mismatches.join("\n  - ")}"
  end
  private_class_method :validate_method_signatures!

  def self.parameters_match?(expected_params, actual_params, strict:)
    if strict
      normalize_parameters(expected_params) == normalize_parameters(actual_params)
    else
      compatible_parameters?(expected_params, actual_params)
    end
  end
  private_class_method :parameters_match?

  def self.compatible_parameters?(expected_params, actual_params)
    exp = normalize_parameters(expected_params)
    act = normalize_parameters(actual_params)

    exp_min = exp[:positional].count(:req)
    exp_max = exp[:positional].include?(:rest) ? Float::INFINITY : exp[:positional].count { |k| k == :req || k == :opt }
    act_min = act[:positional].count(:req)
    act_max = act[:positional].include?(:rest) ? Float::INFINITY : act[:positional].count { |k| k == :req || k == :opt }
    return false unless act_min <= exp_min && act_max >= exp_max

    exp_all_kw = exp[:keyreq] | exp[:keyopt]
    act_all_kw = act[:keyreq] | act[:keyopt]

    return false unless (act[:keyreq] - exp[:keyreq]).empty?
    return false if exp[:keyrest] && !act[:keyrest]
    return false unless exp_all_kw.all? { |kw| act[:keyrest] || act_all_kw.include?(kw) }

    if act[:nokey]
      return false unless exp[:nokey] || (exp_max == 0 && exp_all_kw.empty? && !exp[:keyrest])
    end

    true
  end
  private_class_method :compatible_parameters?

  def self.normalize_parameters(params)
    positional = []
    keyreq = []
    keyopt = []
    keyrest = false
    nokey = false
    block = false

    params.each do |kind, name|
      case kind
      when :req, :opt, :rest
        positional << kind
      when :keyreq
        keyreq << name
      when :key
        keyopt << name
      when :keyrest
        keyrest = true
      when :nokey
        nokey = true
      when :block
        block = true
      end
    end

    {
      positional: positional,
      keyreq: keyreq.sort,
      keyopt: keyopt.sort,
      keyrest: keyrest,
      nokey: nokey,
      block: block
    }
  end
  private_class_method :normalize_parameters

  def self.format_parameters(params)
    params.map do |kind, name|
      case kind
      when :req then name ? name.to_s : '_'
      when :opt then name ? "#{name}=" : '_='
      when :rest then name && name != :* ? "*#{name}" : '*'
      when :keyreq then "#{name}:"
      when :key then "#{name}:="
      when :keyrest then name && name != :** ? "**#{name}" : '**'
      when :nokey then '**nil'
      when :block then name && name != :& ? "&#{name}" : '&'
      else kind.to_s
      end
    end.join(', ')
  end
  private_class_method :format_parameters

  def self.validate_constant_types!(implementation, interface, interface_constants)
    impl_label = display_name(implementation)
    iface_label = display_name(interface)
    mismatches = []

    interface_constants.each do |const_name, expected|
      next if expected.nil?

      actual_value = resolve_constant_value(implementation, const_name)
      matched = if expected.is_a?(Array)
                  expected.any? { |type| KERNEL_IS_A.bind_call(actual_value, type) }
                else
                  KERNEL_IS_A.bind_call(actual_value, expected)
                end
      next if matched

      expected_label = expected.is_a?(Array) ? expected.map { |t| display_name(t) }.join(' | ') : display_name(expected)
      actual_class = KERNEL_CLASS.bind_call(actual_value)
      mismatches << "Value type of constant '#{impl_label}::#{const_name}' does not match interface " \
                    "'#{iface_label}::#{const_name}' (#{actual_class} given, #{expected_label} expected)"
    end

    return if mismatches.empty?
    raise ImplementationConstantTypeError, mismatches.first if mismatches.length == 1

    raise ImplementationConstantTypeError,
          "\nMultiple constant type mismatches for interface '#{iface_label}' in '#{impl_label}':\n  - " \
          "#{mismatches.join("\n  - ")}"
  end
  private_class_method :validate_constant_types!

  def self.safe_inspect(obj)
    return KERNEL_INSPECT.bind_call(obj) if KERNEL_IS_A.bind_call(obj, Object)

    "#<#{KERNEL_CLASS.bind_call(obj)}:0x#{obj.__id__.to_s(16)}>"
  end
  private_class_method :safe_inspect

  def self.display_name(mod)
    return mod.name if KERNEL_IS_A.bind_call(mod, Module) && mod.name && !mod.name.empty?

    safe_inspect(mod)
  end
  private_class_method :display_name
end

# Interface query extension on {Object} for instance checks.
class Object
  # Check whether this object's class has declared {#implements} for the given
  # interface or a sub-interface of it.
  #
  # For `BasicObject` instances, use {ClassInterface.implements?}.
  #
  # @param interface_constant [Module, Class, String, Symbol] interface reference to check
  # @return [Boolean] `true` if implemented, `false` otherwise
  #
  # @example
  #   service.implements?(IService)
  #   # => true
  def implements?(interface_constant)
    ClassInterface.implements?(self, interface_constant)
  end
end

# Interface declaration and query extensions on {Module} (and therefore {Class}).
class Module
  # Declare and immediately verify that this class or module implements one or
  # more interfaces.
  #
  # @param interface_constants [Array<Module, Class, String, Symbol>] interface references to validate
  # @param strict [Boolean] when `true` (default), require exact parameter signatures;
  #   when `false`, allow Liskov call-compatible signatures
  # @return [Module, Array<Module>] the resolved interface (when one is given) or deduplicated array of resolved interfaces
  # @raise [ArgumentError] if no interfaces are provided
  # @raise [ClassInterface::Error] if resolution or validation fails
  #
  # @example Implement a single interface
  #   class IExample
  #     VERSION_NUM = Integer
  #     def call(value); end
  #   end
  #
  #   class Example
  #     VERSION_NUM = 1
  #     def call(value) = value
  #     implements IExample
  #   end
  #
  # @example Implement multiple interfaces with flexible signatures
  #   class Service
  #     implements IReadable, IWritable, strict: false
  #   end
  def implements(*interface_constants, strict: true)
    resolved = ClassInterface.validate!(self, *interface_constants, strict: strict).uniq
    @__class_interface_implemented__ ||= []
    resolved.each do |iface|
      @__class_interface_implemented__ << iface unless @__class_interface_implemented__.include?(iface)
    end
    resolved.length == 1 ? resolved.first : resolved
  end

  # Return the list of interfaces declared via {#implements} on this class or module.
  #
  # Note: When `include_super` is `true`, declarations inherited from ancestors
  # reflect prior {#implements} calls without re-validating overridden methods or
  # constants. Interfaces requiring static methods are not inherited from included
  # or prepended modules, because Ruby does not mix in a module's singleton methods.
  #
  # @param include_super [Boolean] include interfaces implemented by superclasses and included/prepended modules
  # @return [Array<Module>] unique list of implemented interfaces
  #
  # @example
  #   Example.implemented_interfaces
  #   # => [IExample]
  def implemented_interfaces(include_super = true)
    unless include_super
      own = instance_variable_get(:@__class_interface_implemented__)
      return own ? own.dup : []
    end

    ClassInterface.send(:user_ancestors, self).each_with_object([]) do |ancestor, list|
      next unless ancestor.instance_variable_defined?(:@__class_interface_implemented__)

      inherit_module_only = ancestor != self && !ancestor.is_a?(Class)
      ancestor.instance_variable_get(:@__class_interface_implemented__).each do |iface|
        next if inherit_module_only && ClassInterface.send(:collect_static_methods, iface).any?

        list << iface unless list.include?(iface)
      end
    end
  end

  # Check whether this class or module (or an ancestor) has declared {#implements}
  # for the given interface or a sub-interface of it.
  #
  # @param interface_constant [Module, Class, String, Symbol] interface reference to check
  # @return [Boolean] `true` if implemented, `false` otherwise (including when the reference cannot be resolved)
  #
  # @example
  #   Example.implements?(IExample)
  #   # => true
  #   Example.implements?('IDoesNotExist')
  #   # => false
  def implements?(interface_constant)
    target = ClassInterface.send(:resolve_interface, interface_constant, context: self)
    implemented_interfaces(true).any? do |iface|
      iface == target || (!ClassInterface::ROOT_ANCESTORS.include?(target) && !!(iface <= target))
    end
  rescue ClassInterface::InterfaceNotDefinedError
    false
  end
end

module ClassInterface
  MODULE_IMPLEMENTS_P = Module.instance_method(:implements?)
  private_constant :MODULE_IMPLEMENTS_P
end
