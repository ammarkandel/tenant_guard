# frozen_string_literal: true

require "tenant_leaks"

module TenantLeaks
  # RSpec integration.
  #
  #   require "tenant_leaks/rspec"
  #
  #   it "only reads the current tenant's contacts" do
  #     expect { ContactsQuery.new(account).call.to_a }.not_to leak_across_tenants
  #   end
  module RSpecMatchers
    class LeakAcrossTenants
      def matches?(block)
        @violations = TenantLeaks.capture(&block)
        @violations.any?
      end

      def does_not_match?(block) # rubocop:disable Naming/PredicatePrefix -- RSpec matcher API
        !matches?(block)
      end

      def supports_block_expectations?
        true
      end

      def failure_message
        "expected the block to run a query that is not scoped by tenant, but every query was scoped"
      end

      def failure_message_when_negated
        lines = @violations.map { |violation| "  - #{violation.message}" }
        count = @violations.size == 1 ? "1 query was" : "#{@violations.size} queries were"
        "expected every query to be scoped by tenant, but #{count} not:\n#{lines.join("\n")}"
      end

      def description
        "leak data across tenants"
      end
    end

    def leak_across_tenants
      LeakAcrossTenants.new
    end
  end
end

RSpec.configure { |config| config.include TenantLeaks::RSpecMatchers } if defined?(RSpec) && RSpec.respond_to?(:configure)
