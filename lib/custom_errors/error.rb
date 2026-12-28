# frozen_string_literal: true

module ClassInterface
  # Base error class for all errors raised by {ClassInterface}.
  #
  # @example Rescuing any ClassInterface error
  #   begin
  #     ClassInterface.validate!(Object, 'IMissing')
  #   rescue ClassInterface::Error => e
  #     e.message
  #   end
  class Error < StandardError; end
end
