# frozen_string_literal: true

module TenantGuard
  # Runtime side of TenantGuard: decides what happens to each query,
  # keeps per-thread state, and hooks into ActiveRecord.
  module Guard
    IGNORED_QUERY_NAMES = %w[SCHEMA EXPLAIN].freeze
    DISABLED_KEY        = :tenant_guard_disabled
    CAPTURE_KEY         = :tenant_guard_captured

    class << self
      def check(sql, name: nil)
        return nil if skip?(name)

        violation = QueryInspector.new(TenantGuard.configuration).inspect_sql(sql)
        return nil unless violation

        handle(violation)
        violation
      end

      def without_guard
        previous = Thread.current[DISABLED_KEY]
        Thread.current[DISABLED_KEY] = true
        yield
      ensure
        Thread.current[DISABLED_KEY] = previous
      end

      def capture
        previous = Thread.current[CAPTURE_KEY]
        Thread.current[CAPTURE_KEY] = []
        yield
        Thread.current[CAPTURE_KEY]
      ensure
        Thread.current[CAPTURE_KEY] = previous
      end

      def install!
        unless defined?(ActiveSupport::Notifications)
          raise Error, "TenantGuard.install! needs ActiveSupport::Notifications (load Rails or ActiveRecord first)"
        end

        return @subscriber if @subscriber

        @subscriber = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
          check(payload[:sql], name: payload[:name])
        end
      end

      def uninstall!
        return unless @subscriber

        ActiveSupport::Notifications.unsubscribe(@subscriber)
        @subscriber = nil
      end

      private

      # :off switches off raising and logging, but not capture, so the
      # RSpec matcher keeps working whatever mode the app is in.
      def skip?(name)
        return true if Thread.current[DISABLED_KEY] || IGNORED_QUERY_NAMES.include?(name.to_s)

        TenantGuard.configuration.mode == :off && !Thread.current[CAPTURE_KEY]
      end

      def handle(violation)
        captured = Thread.current[CAPTURE_KEY]
        return captured << violation if captured

        case TenantGuard.configuration.mode
        when :raise then raise UnscopedQueryError, violation
        when :log   then TenantGuard.configuration.logger&.warn("[TenantGuard] #{violation.message}")
        end
      end
    end
  end
end
