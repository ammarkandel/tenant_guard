# frozen_string_literal: true

require_relative "lib/tenant_leaks/version"

Gem::Specification.new do |spec|
  spec.name    = "tenant_leaks"
  spec.version = TenantLeaks::VERSION
  spec.authors = ["Ammar Kandel"]
  spec.email   = ["merom8703@gmail.com"]

  spec.summary     = "Catch cross-tenant data leaks in multi-tenant Rails apps."
  spec.description = "TenantLeaks checks the SQL your Rails app runs and stops queries that read or change " \
                     "another tenant's rows, in development and in your tests."
  spec.homepage = "https://github.com/ammarkandel/tenant_leaks"
  spec.license  = "MIT"
  spec.required_ruby_version = ">= 3.1"

  spec.metadata["source_code_uri"]       = spec.homepage
  spec.metadata["changelog_uri"]         = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata["bug_tracker_uri"]       = "#{spec.homepage}/issues"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files         = Dir["lib/**/*.rb", "README.md", "LICENSE.txt", "CHANGELOG.md"]
  spec.require_paths = ["lib"]

  spec.add_dependency "activerecord", ">= 6.1"
end
