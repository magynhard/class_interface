# frozen_string_literal: true

module ClassInterface
  # Raised when an interface declares a constant whose value is neither a
  # `Class`, a `Module`, `nil`, nor a non-empty `Array` of `Class`/`Module`
  # objects (union type).
  #
  # @example
  #   class IBadConfig
  #     NAME = ''
  #   end
  #
  #   class Config
  #     NAME = 'app'
  #     implements IBadConfig
  #   end
  #   # raises ClassInterface::InterfaceConstantDefinitionError
  class InterfaceConstantDefinitionError < Error; end
end
