# frozen_string_literal: true

RSpec.describe TenantGuard::Guard do
  let(:unscoped_sql) { 'SELECT "contacts".* FROM "contacts"' }
  let(:scoped_sql)   { 'SELECT "contacts".* FROM "contacts" WHERE "contacts"."tenant_id" = 1' }

  describe "modes" do
    it "raises in :raise mode" do
      expect { TenantGuard.check(unscoped_sql) }
        .to raise_error(TenantGuard::UnscopedQueryError, /contacts is not scoped by tenant_id/)
    end

    it "logs a warning in :log mode" do
      logger = instance_double(Logger, warn: nil)
      TenantGuard.configure do |config|
        config.mode = :log
        config.logger = logger
      end

      TenantGuard.check(unscoped_sql)

      expect(logger).to have_received(:warn).with(/\[TenantGuard\] Query on contacts/)
    end

    it "does nothing in :off mode" do
      TenantGuard.configuration.mode = :off

      expect(TenantGuard.check(unscoped_sql)).to be_nil
    end

    it "rejects an unknown mode" do
      expect { TenantGuard.configuration.mode = :explode }.to raise_error(TenantGuard::ConfigurationError)
    end
  end

  it "returns nil for a scoped query" do
    expect(TenantGuard.check(scoped_sql)).to be_nil
  end

  it "skips ActiveRecord schema queries" do
    expect(TenantGuard.check(unscoped_sql, name: "SCHEMA")).to be_nil
  end

  describe ".without_guard" do
    it "allows unscoped queries inside the block" do
      expect { TenantGuard.without_guard { TenantGuard.check(unscoped_sql) } }.not_to raise_error
    end

    it "guards again after the block, even when the block raises" do
      expect { TenantGuard.without_guard { raise ArgumentError } }.to raise_error(ArgumentError)
      expect { TenantGuard.check(unscoped_sql) }.to raise_error(TenantGuard::UnscopedQueryError)
    end

    it "only affects the current thread" do
      TenantGuard.without_guard do
        other_thread = Thread.new do
          TenantGuard.check(unscoped_sql)
        rescue TenantGuard::UnscopedQueryError => error
          error
        end

        expect(other_thread.value).to be_a(TenantGuard::UnscopedQueryError)
      end
    end
  end

  describe ".capture" do
    it "collects violations instead of raising" do
      violations = TenantGuard.capture do
        TenantGuard.check(unscoped_sql)
        TenantGuard.check(scoped_sql)
      end

      expect(violations.map(&:tables)).to eq([["contacts"]])
    end
  end

  describe ".install!" do
    it "explains that ActiveSupport is required when it is missing" do
      hide_const("ActiveSupport::Notifications")

      expect { TenantGuard.install! }.to raise_error(TenantGuard::Error, /ActiveSupport::Notifications/)
    end

    it "checks every sql.active_record notification" do
      subscribers = []
      notifications = Module.new do
        define_singleton_method(:subscribe) do |event, &block|
          subscribers << [event, block]
          :subscription
        end
        define_singleton_method(:unsubscribe) { |_subscription| subscribers.clear }
      end
      stub_const("ActiveSupport::Notifications", notifications)

      TenantGuard.install!
      event, handler = subscribers.first

      expect(event).to eq("sql.active_record")
      expect { handler.call("sql.active_record", nil, nil, nil, { sql: unscoped_sql, name: "Contact Load" }) }
        .to raise_error(TenantGuard::UnscopedQueryError)
    ensure
      described_class.uninstall!
    end
  end
end
