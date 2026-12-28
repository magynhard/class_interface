# frozen_string_literal: true

lib = File.expand_path('lib', __dir__)
$LOAD_PATH.unshift(lib) unless $LOAD_PATH.include?(lib)
require 'class_interface/version'

Gem::Specification.new do |spec|
  spec.name          = 'class_interface'
  spec.version       = ClassInterface::VERSION
  spec.authors       = ['Matthäus J. N. Beyrle']
  spec.email         = ['class_interface.gemspec@mail.magynhard.de']

  spec.summary       = 'Extends Ruby to support class interfaces'
  spec.homepage      = 'https://github.com/magynhard/class_interface'
  spec.license       = 'MIT'

  spec.required_ruby_version = '>= 3.0.0'
  spec.metadata['allowed_push_host'] = 'https://rubygems.org'
  spec.metadata['homepage_uri'] = spec.homepage
  spec.metadata['source_code_uri'] = spec.homepage
  spec.metadata['changelog_uri'] = "#{spec.homepage}/blob/master/CHANGELOG.md"

  spec.files = `git ls-files -z`.split("\x0").reject do |f|
    f.match(%r{^(test|spec|features)/}) || f == 'AGENTS.md'
  end
  spec.bindir        = 'exe'
  spec.executables   = spec.files.grep(%r{^exe/}) { |f| File.basename(f) }
  spec.require_paths = ['lib']

  spec.add_development_dependency 'bundler', '>= 2.0'
  spec.add_development_dependency 'rake', '>= 13.0'
  spec.add_development_dependency 'rspec', '~> 3.0'
end
