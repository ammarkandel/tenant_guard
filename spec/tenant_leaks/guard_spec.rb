# frozen_string_literal: true

RSpec.describe TenantLeaks::Guard do
  let(:unscoped_sql) { 'SELECT "contacts".* FROM "contacts"' }
  let(:scoped_sql)   { 'SELECT "contacts".* FROM "contacts" WHERE "contacts"."tenant_id" = 1' }

  describe "modes" do
    it "raises in :raise mode" do
      expect { TenantLeaks.check(unscoped_sql) }
        .to raise_error(TenantLeaks::LeakError, /contacts is not scoped by tenant_id/)
    end

    it "logs a warning in :log mode" do
      logger = instance_double(Logger, warn: nil)
      TenantLeaks.configure do |config|
        config.mode = :log
        config.logger = logger
      end

      TenantLeaks.check(unscoped_sql)

      expect(logger).to have_received(:warn).with(/\[TenantLeaks\] Query on contacts/)
    end

    it "does nothing in :off mode" do
      TenantLeaks.configuration.mode = :off

      expect(TenantLeaks.check(unscoped_sql)).to be_nil
    end

    it "rejects an unknown mode" do
      expect { TenantLeaks.configuration.mode = :explode }.to raise_error(TenantLeaks::ConfigurationError)
    end
  end

  it "passes every violation to on_leak" do
    received = []
    TenantLeaks.configure do |config|
      config.mode = :log
      config.on_leak = ->(violation) { received << violation.tables }
    end
    TenantLeaks.check(unscoped_sql)

    expect(received).to eq([["contacts"]])
  end

  it "says which line ran the query" do
    line = __LINE__ + 1
    violations = TenantLeaks.capture { TenantLeaks.check(unscoped_sql) }

    expect(violations.first.location).to end_with("guard_spec.rb:#{line}")
  end

  it "skips code in ignored_paths" do
    TenantLeaks.configuration.ignored_paths = ["spec/tenant_leaks/guard_spec.rb"]

    expect(TenantLeaks.check(unscoped_sql)).to be_nil
  end

  it "returns nil for a scoped query" do
    expect(TenantLeaks.check(scoped_sql)).to be_nil
  end

  it "skips ActiveRecord schema queries" do
    expect(TenantLeaks.check(unscoped_sql, name: "SCHEMA")).to be_nil
  end

  describe ".allow_cross_tenant" do
    it "allows unscoped queries inside the block" do
      expect { TenantLeaks.allow_cross_tenant { TenantLeaks.check(unscoped_sql) } }.not_to raise_error
    end

    it "guards again after the block, even when the block raises" do
      expect { TenantLeaks.allow_cross_tenant { raise ArgumentError } }.to raise_error(ArgumentError)
      expect { TenantLeaks.check(unscoped_sql) }.to raise_error(TenantLeaks::LeakError)
    end

    it "only affects the current thread" do
      TenantLeaks.allow_cross_tenant do
        other_thread = Thread.new do
          TenantLeaks.check(unscoped_sql)
        rescue TenantLeaks::LeakError => error
          error
        end

        expect(other_thread.value).to be_a(TenantLeaks::LeakError)
      end
    end
  end

  describe ".capture" do
    it "collects violations instead of raising" do
      violations = TenantLeaks.capture do
        TenantLeaks.check(unscoped_sql)
        TenantLeaks.check(scoped_sql)
      end

      expect(violations.map(&:tables)).to eq([["contacts"]])
    end
  end

  describe ".install!" do
    it "explains that ActiveSupport is required when it is missing" do
      hide_const("ActiveSupport::Notifications")

      expect { TenantLeaks.install! }.to raise_error(TenantLeaks::Error, /ActiveSupport::Notifications/)
    end
  end
end
