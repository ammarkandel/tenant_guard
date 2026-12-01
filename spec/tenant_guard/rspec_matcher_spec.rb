# frozen_string_literal: true

RSpec.describe "leak_across_tenants matcher" do
  it "passes when every query in the block is scoped" do
    expect { TenantGuard.check('SELECT * FROM "contacts" WHERE "contacts"."tenant_id" = 1') }
      .not_to leak_across_tenants
  end

  it "fails with the offending queries when one is not scoped" do
    expect do
      expect { TenantGuard.check('SELECT * FROM "messages"') }.not_to leak_across_tenants
    end.to raise_error(RSpec::Expectations::ExpectationNotMetError, /1 were not:\n  - Query on messages/)
  end

  it "still catches leaks when the configured mode is :off" do
    TenantGuard.configuration.mode = :off

    expect { TenantGuard.check('SELECT * FROM "messages"') }.to leak_across_tenants
  end

  it "can assert that a block leaks, for testing the guard itself" do
    expect { TenantGuard.check('SELECT * FROM "messages"') }.to leak_across_tenants
  end
end
