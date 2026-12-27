# frozen_string_literal: true

module TenantLeaks
  # Runtime side of TenantLeaks: decides what happens to each query, keeps
  # per-thread state, and hooks into ActiveRecord.
  module Guard
    EVENT               = "sql.active_record"
    IGNORED_QUERY_NAMES = %w[SCHEMA EXPLAIN TRANSACTION].freeze
    RECORD_WRITE        = / (?:Update|Destroy)\z/
    DISABLED_KEY        = :tenant_leaks_disabled
    CAPTURE_KEY         = :tenant_leaks_captured

    # ActiveSupport calls `start` before the query runs, so in :raise mode an
    # unscoped DELETE never reaches the database.
    class Subscriber
      def start(_name, _id, payload)
        Guard.check_payload(payload)
      end

      def finish(_name, _id, _payload); end

      # load_async runs the query on another thread and reports it afterwards.
      def publish_event(event)
        Guard.check_payload(event.payload)
      end
    end

    class << self
      def check_payload(payload)
        return if skip?(payload[:name])

        binds = payload[:type_casted_binds]
        binds = binds.call if binds.respond_to?(:call)
        check(payload[:sql], name: payload[:name], binds: binds || [], connection: payload[:connection])
      end

      def check(sql, name: nil, binds: [], connection: nil)
        return nil if skip?(name)

        violation = find_violation(sql, binds, connection)
        return nil if violation.nil? || trusted?(violation, name, connection)

        handle(violation)
        violation
      end

      def allow_cross_tenant(&)
        with_thread_value(DISABLED_KEY, true, &)
      end

      def capture(&)
        install! if defined?(ActiveSupport::Notifications)
        found = []
        with_thread_value(CAPTURE_KEY, found, &)
        found
      end

      def install!
        unless defined?(ActiveSupport::Notifications)
          raise Error, "TenantLeaks.install! needs ActiveSupport::Notifications (load Rails or ActiveRecord first)"
        end

        @install ||= ActiveSupport::Notifications.subscribe(EVENT, Subscriber.new)
      end

      def uninstall!
        return unless @install

        ActiveSupport::Notifications.unsubscribe(@install)
        @install = nil
      end

      private

      # `capture` is an explicit request (the test helpers), so it still
      # collects violations when the configured mode is :off.
      def skip?(name)
        return true if Thread.current[DISABLED_KEY] || IGNORED_QUERY_NAMES.include?(name.to_s)

        TenantLeaks.configuration.mode == :off && !Thread.current[CAPTURE_KEY]
      end

      # Reading the schema or the current tenant may run queries of its own.
      def find_violation(sql, binds, connection)
        allow_cross_tenant do
          QueryInspector.new(TenantLeaks.configuration, connection:).inspect_sql(sql, binds:)
        end
      end

      def trusted?(violation, name, connection)
        site = CallSite.current
        violation.location = site.to_s unless site.to_s.empty?
        return true if TenantLeaks.configuration.ignored_path?(site.to_s)
        return false if violation.wrong_tenant?

        record_write?(violation, name) || site.reload? || (site.association? && !shared_owner?(violation, connection))
      end

      def shared_owner?(violation, connection)
        allow_cross_tenant do
          violation.filters.any? { |column| TenantLeaks.configuration.shared_owner?(column, connection) }
        end
      end

      # record.save and record.destroy write by primary key only. The record
      # itself was loaded by a query that was already checked.
      def record_write?(violation, name)
        name.to_s.match?(RECORD_WRITE) && violation.sql.match?(/WHERE\s+\S+?\.?["`]?id["`]?\s*=/i)
      end

      def handle(violation)
        captured = Thread.current[CAPTURE_KEY]
        return captured << violation if captured

        config = TenantLeaks.configuration
        config.on_leak&.call(violation)
        case config.mode
        when :raise then raise LeakError, violation
        when :log   then config.logger&.warn("[TenantLeaks] #{violation.message}")
        end
      end

      def with_thread_value(key, value)
        previous = Thread.current[key]
        Thread.current[key] = value
        yield
      ensure
        Thread.current[key] = previous
      end
    end
  end
end
