# frozen_string_literal: true

require_relative "lib/tenant_guard/version"

Gem::Specification.new do |spec|
  spec.name    = "tenant_guard"
  spec.version = TenantGuard::VERSION
  spec.authors = ["Ammar Kandel"]
  spec.email   = ["merom8703@gmail.com"]

  spec.summary     = "Catch cross-tenant data leaks in multi-tenant Rails apps."
  spec.description = "TenantGuard inspects the SQL your Rails app runs and flags queries on " \
                     "tenant-scoped tables that are missing a tenant filter, at runtime and in RSpec."
  spec.homepage = "https://github.com/ammarkandel/tenant_guard"
  spec.license  = "MIT"
  spec.required_ruby_version = ">= 3.1"

  spec.metadata["source_code_uri"]       = spec.homepage
  spec.metadata["changelog_uri"]         = "#{spec.homepage}/blob/main/CHANGELOG.md"
  spec.metadata["rubygems_mfa_required"] = "true"

  spec.files         = Dir["lib/**/*.rb", "README.md", "LICENSE.txt", "CHANGELOG.md"]
  spec.require_paths = ["lib"]
end
