# frozen_string_literal: true

require "logger"

module TenantGuard
  class Configuration
    MODES = %i[raise log off].freeze

    attr_reader :tenant_column, :tenant_tables, :ignored_tables, :mode
    attr_accessor :logger

    def initialize
      @tenant_column  = "tenant_id"
      @tenant_tables  = []
      @ignored_tables = []
      @mode           = :raise
      @logger         = Logger.new($stderr)
    end

    def tenant_column=(column)
      @tenant_column = column.to_s
    end

    def tenant_tables=(tables)
      @tenant_tables = normalize_tables(tables)
    end

    def ignored_tables=(tables)
      @ignored_tables = normalize_tables(tables)
    end

    def mode=(value)
      value = value.to_sym
      raise ConfigurationError, "Unknown mode #{value.inspect}, expected one of #{MODES.inspect}" unless MODES.include?(value)

      @mode = value
    end

    def guarded_table?(table)
      tenant_tables.include?(table) && !ignored_tables.include?(table)
    end

    private

    def normalize_tables(tables)
      Array(tables).map { |table| table.to_s.downcase }.uniq
    end
  end
end
