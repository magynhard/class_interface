# frozen_string_literal: true

require 'spec_helper'
require 'open3'

RSpec.describe 'RBS type signatures' do
  let(:sig_dir) { File.expand_path('../sig', __dir__) }
  let(:sig_file) { File.join(sig_dir, 'class_interface.rbs') }

  it 'passes rbs validate cleanly' do
    output, status = Bundler.with_unbundled_env do
      Open3.capture2e('rbs', '-I', sig_dir, 'validate')
    end

    expect(status.exitstatus).to eq(0), "rbs validate failed:\n#{output}"
  end

  it 'declares every public method, constant, and error class in sig/class_interface.rbs' do
    content = File.read(sig_file)

    %w[VERSION BOOLEAN ANY ROOT_ANCESTORS].each do |const_name|
      expect(content).to include("#{const_name}:"), "Missing RBS declaration for ClassInterface::#{const_name}"
    end

    ClassInterface.singleton_methods(false).each do |method_name|
      expect(content).to include("def self.#{method_name}:"), "Missing RBS signature for ClassInterface.#{method_name}"
    end

    module_block = content[/class Module\b.*?\nend/m]
    expect(module_block).not_to be_nil, 'Missing class Module section in sig/class_interface.rbs'
    %w[implements implemented_interfaces implements?].each do |method_name|
      expect(module_block).to include("def #{method_name}:"), "Missing RBS signature for Module##{method_name}"
    end

    expect(content).to match(/class Object\s+def implements\?:/m), 'Missing RBS signature for Object#implements?'

    %w[
      Error
      ImplementationConstantTypeError
      ImplementationIncompleteError
      ImplementationParameterCountError
      InterfaceConstantDefinitionError
      InterfaceNotDefinedError
    ].each do |error_class|
      expect(content).to include("class #{error_class}"), "Missing RBS declaration for ClassInterface::#{error_class}"
    end
  end
end
