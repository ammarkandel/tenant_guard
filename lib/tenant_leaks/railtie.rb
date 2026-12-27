# frozen_string_literal: true

module TenantLeaks
  # Starts TenantLeaks with the app: raises in test, logs in development,
  # and stays off everywhere else unless an initializer says otherwise.
  class Railtie < Rails::Railtie
    MODES = { "test" => :raise, "development" => :log }.freeze

    initializer "tenant_leaks.defaults", before: :load_config_initializers do
      TenantLeaks.configure do |config|
        config.mode   = MODES.fetch(Rails.env.to_s, :off)
        config.logger = Rails.logger
        config.current_tenant = -> { ActsAsTenant.current_tenant } if defined?(ActsAsTenant)
      end
    end

    config.after_initialize do
      TenantLeaks.install! unless TenantLeaks.configuration.mode == :off
    end
  end
end
