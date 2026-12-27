# frozen_string_literal: true

source "https://rubygems.org"

gemspec

gem "rake", "~> 13.0"
gem "rspec", "~> 3.13"
gem "rubocop", "~> 1.60", require: false
gem "rubocop-rspec", "~> 3.0", require: false

# CI runs the specs against several Rails versions.
rails = ENV.fetch("RAILS_VERSION", nil)

gem "activerecord", *("~> #{rails}.0" if rails)
gem "minitest"
gem "railties", *("~> #{rails}.0" if rails)
gem "sqlite3", rails && Gem::Version.new(rails) < Gem::Version.new("7.2") ? "~> 1.4" : ">= 1.4"
