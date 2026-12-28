# frozen_string_literal: true

require "minitest"
require "tenant_leaks/minitest"

RSpec.describe TenantLeaks::MinitestAssertions do
  let(:test) { Minitest::Test.new("example") }

  it "passes when every query is scoped" do
    expect { test.assert_no_tenant_leaks { TenantLeaks.check("SELECT * FROM contacts WHERE tenant_id = 1") } }.not_to raise_error
  end

  it "fails with the queries that are not" do
    expect { test.assert_no_tenant_leaks { TenantLeaks.check("SELECT * FROM contacts") } }
      .to raise_error(Minitest::Assertion, /Query on contacts is not scoped by tenant_id/)
  end
end
