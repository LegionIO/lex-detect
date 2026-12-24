# frozen_string_literal: true

source 'https://rubygems.org'
gemspec

data = File.expand_path('../../legion-data', __dir__)
gem 'legion-data', path: data if File.directory?(data) && File.file?(File.join(data, 'legion-data.gemspec'))

group :test do
  memory = ['.ci-dependencies', '../../extensions-agentic'].map { |dir| File.expand_path("#{dir}/lex-agentic-memory", __dir__) }
                                                           .find { |dir| File.directory?(dir) && File.file?(File.join(dir, 'lex-agentic-memory.gemspec')) }
  if memory
    gem 'lex-agentic-memory', '>= 0.2.5', path: memory, require: false
  else
    gem 'lex-agentic-memory', '>= 0.2.5', require: false
  end

  gem 'rake'
  gem 'rspec'
  gem 'rspec_junit_formatter'
  gem 'rubocop'
  gem 'rubocop-legion', '~> 0.1.11', require: false
  gem 'simplecov'
end
