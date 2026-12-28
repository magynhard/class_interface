# frozen_string_literal: true

module ClassInterface
  # Raised when an implementing class or module is missing required instance
  # methods, static methods, or constants declared by an interface.
  #
  # @example
  #   class IGreeter
  #     def greet(name); end
  #   end
  #
  #   class EmptyGreeter
  #     implements IGreeter
  #   end
  #   # raises ClassInterface::ImplementationIncompleteError
  class ImplementationIncompleteError < Error; end
end
