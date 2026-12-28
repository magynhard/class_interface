# frozen_string_literal: true

require 'bundler/gem_tasks'
require 'rspec/core/rake_task'

#
# Run default task to list available rake tasks.
#
task :default do
  system 'rake --tasks'
end

RSpec::Core::RakeTask.new(:spec)

desc 'Run the RSpec test suite'
task test: :spec

desc 'Validate RBS type signatures'
task :rbs do
  if defined?(Bundler)
    Bundler.with_unbundled_env { sh 'rbs', '-I', 'sig', 'validate' }
  else
    sh 'rbs', '-I', 'sig', 'validate'
  end
end
