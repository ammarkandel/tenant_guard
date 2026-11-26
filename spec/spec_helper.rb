# frozen_string_literal: true

require "tenant_guard"
require "tenant_guard/rspec"

RSpec.configure do |config|
  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end

  config.disable_monkey_patching!
  config.order = :random
  Kernel.srand config.seed

  config.before do
    TenantGuard.reset_configuration!
    TenantGuard.configure do |tenant_guard|
      tenant_guard.tenant_tables = %w[contacts messages]
      tenant_guard.logger = nil
    end
  end
end
