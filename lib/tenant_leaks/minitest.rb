# frozen_string_literal: true

require "tenant_leaks"

module TenantLeaks
  # Minitest integration.
  #
  #   require "tenant_leaks/minitest"
  #
  #   assert_no_tenant_leaks { ContactSearch.new(tenant, "ahmed").results.to_a }
  module MinitestAssertions
    def assert_no_tenant_leaks(message = nil, &)
      violations = TenantLeaks.capture(&)
      details    = violations.map { |violation| "  - #{violation.message}" }.join("\n")
      assert_empty violations, message || "Expected every query to be scoped by tenant:\n#{details}"
    end
  end
end

Minitest::Test.include(TenantLeaks::MinitestAssertions) if defined?(Minitest::Test)
