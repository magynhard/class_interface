# frozen_string_literal: true

module ClassInterface
  # Raised when the given interface reference cannot be resolved to a defined
  # `Class` or `Module`.
  #
  # @example
  #   class Example
  #     implements 'IDoesNotExist'
  #   end
  #   # raises ClassInterface::InterfaceNotDefinedError
  class InterfaceNotDefinedError < Error; end
end
