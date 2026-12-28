# frozen_string_literal: true

module ClassInterface
  # Raised when the parameter signature of an implemented instance or static
  # method does not match the signature declared by the interface.
  #
  # @example
  #   class IGreeter
  #     def greet(name); end
  #   end
  #
  #   class BadGreeter
  #     def greet(first_name, last_name); end
  #     implements IGreeter
  #   end
  #   # raises ClassInterface::ImplementationParameterCountError
  class ImplementationParameterCountError < Error; end
end
