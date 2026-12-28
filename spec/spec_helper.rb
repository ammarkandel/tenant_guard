# frozen_string_literal: true

require "tenant_leaks"
require "tenant_leaks/rspec"

RSpec.configure do |config|
  config.expect_with :rspec do |expectations|
    expectations.include_chain_clauses_in_custom_matcher_descriptions = true
  end

  config.disable_monkey_patching!
  config.order = :random
  Kernel.srand config.seed

  config.before do
    TenantLeaks.reset_configuration!
    TenantLeaks.configure do |tenant_leaks|
      tenant_leaks.tenant_tables = %w[contacts messages]
      tenant_leaks.logger = nil
    end
  end
end
