# frozen_string_literal: true

require "logger"
require "active_support/inflector"

module TenantLeaks
  class Configuration
    MODES = %i[raise log off].freeze

    attr_reader :tenant_column, :tenant_tables, :ignored_tables, :trusted_columns, :mode

    # logger         - used in :log mode.
    # on_leak        - callable that receives every violation, for example to
    #                  report it to an error tracker.
    # current_tenant - callable that returns the current tenant or its id. When
    #                  set, queries for any other tenant are reported too.
    # ignored_paths  - strings or patterns; leaks from matching files are skipped.
    # strict_joins   - when true, a joined table needs its own tenant filter.
    attr_accessor :logger, :on_leak, :current_tenant, :ignored_paths, :strict_joins

    def initialize
      @tenant_column   = "tenant_id"
      @tenant_tables   = nil
      @ignored_tables  = []
      @trusted_columns = []
      @ignored_paths   = []
      @strict_joins    = false
      @mode            = :raise
      @logger          = Logger.new($stderr)
      @detected        = {}
    end

    def tenant_column=(column)
      @detected      = {}
      @tenant_column = column.to_s.downcase
    end

    # Leave unset to guard every table that has the tenant column.
    def tenant_tables=(tables)
      @tenant_tables = tables && names(tables)
    end

    def ignored_tables=(tables)
      @ignored_tables = names(tables)
    end

    # Foreign keys that are safe to filter by without the tenant column,
    # because the app only uses ids of records it already checked.
    def trusted_columns=(columns)
      @trusted_columns = names(columns)
    end

    def mode=(value)
      value = value.to_sym
      raise ConfigurationError, "Unknown mode #{value.inspect}, expected one of #{MODES.inspect}" unless MODES.include?(value)

      @mode = value
    end

    def guarded_table?(table, connection: nil)
      return false if table.nil? || ignored_tables.include?(table)
      return tenant_tables.include?(table) if tenant_tables

      tenant_column_in?(table, connection)
    end

    # True when a foreign key points at a table that tenants share, such as
    # user_id when users have no tenant column. One user's rows can then
    # belong to several tenants.
    def shared_owner?(column, connection)
      return false unless column.end_with?("_id") && connection.respond_to?(:schema_cache)

      table = ActiveSupport::Inflector.pluralize(column.delete_suffix("_id"))
      connection.schema_cache.data_source_exists?(table) && !guarded_table?(table, connection:)
    end

    def current_tenant_id
      tenant = current_tenant&.call
      tenant.respond_to?(:id) ? tenant.id : tenant
    end

    def ignored_path?(location)
      ignored_paths.any? { |path| path.is_a?(Regexp) ? path.match?(location) : location.include?(path) }
    end

    private

    def names(list)
      Array(list).map { |name| name.to_s.downcase }.uniq
    end

    def tenant_column_in?(table, connection)
      return false unless connection.respond_to?(:schema_cache)

      @detected.fetch(table) do
        cache = connection.schema_cache
        next false unless cache.data_source_exists?(table)

        @detected[table] = cache.columns_hash(table).key?(tenant_column)
      end
    end
  end
end
