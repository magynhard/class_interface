# frozen_string_literal: true

module ClassInterface
  # Raised when a constant in an implementing class or module does not match
  # the type (or union of types) declared by the interface.
  #
  # @example
  #   class IConfig
  #     PORT = Integer
  #   end
  #
  #   class BadConfig
  #     PORT = '8080'
  #     implements IConfig
  #   end
  #   # raises ClassInterface::ImplementationConstantTypeError
  class ImplementationConstantTypeError < Error; end
end
