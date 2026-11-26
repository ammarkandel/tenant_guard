# frozen_string_literal: true

module TenantGuard
  # Reads one SQL statement and reports the tenant tables it touches
  # without a tenant filter.
  #
  # This is a heuristic scanner, not a full SQL parser. It is tuned for the
  # SQL that ActiveRecord generates, where tenant scoping shows up as
  # `"table"."tenant_id" = $1` or `"table"."tenant_id" IN (...)`.
  class QueryInspector
    GUARDED_STATEMENTS = /\A\s*(SELECT|UPDATE|DELETE|INSERT|WITH)\b/i
    TABLE_REFERENCE    = /\b(FROM|JOIN|UPDATE|INTO)\s+([a-z_][\w.]*)(?:\s+(?:AS\s+)?([a-z_]\w*))?/i
    INSERT_COLUMNS     = /\AINSERT\s+INTO\s+[a-z_][\w.]*\s*\(([^)]*)\)/i
    RESERVED_WORDS     = %w[
      where inner left right full outer cross join on using set values order group
      having limit offset returning union except intersect window for as select
    ].freeze

    def initialize(configuration = TenantGuard.configuration)
      @configuration = configuration
    end

    # Returns a Violation, or nil when the statement is safe or out of scope.
    def inspect_sql(sql)
      return nil if sql.nil? || sql.empty?

      statement = normalize(sql)
      return nil unless statement.match?(GUARDED_STATEMENTS)

      unscoped = unscoped_tables(statement)
      return nil if unscoped.empty?

      Violation.new(sql: sql, tables: unscoped, tenant_column: tenant_column)
    end

    private

    attr_reader :configuration

    def tenant_column
      configuration.tenant_column
    end

    def unscoped_tables(statement)
      references = table_references(statement)
      guarded    = references.select { |reference| configuration.guarded_table?(reference[:table]) }
      return [] if guarded.empty?

      unscoped = if statement.match?(/\AINSERT\b/i)
                   unscoped_insert(statement, guarded)
                 else
                   unscoped_filters(statement, references, guarded)
                 end

      unscoped.map { |reference| reference[:table] }.uniq
    end

    def unscoped_insert(statement, guarded)
      insert_includes_tenant_column?(statement) ? [] : guarded
    end

    def unscoped_filters(statement, references, guarded)
      single_table = references.uniq { |reference| reference[:table] }.size == 1
      guarded.reject { |reference| scoped?(statement, reference, single_table) }
    end

    def table_references(statement)
      statement.scan(TABLE_REFERENCE).map do |_keyword, table_name, alias_name|
        table = table_name.split(".").last.downcase
        alias_name = nil if alias_name.nil? || RESERVED_WORDS.include?(alias_name.downcase)
        { table: table, alias: alias_name&.downcase }
      end
    end

    def scoped?(statement, reference, single_table)
      qualifiers = [reference[:table], reference[:alias]].compact.map { |name| Regexp.escape(name) }
      qualified  = /\b(?:#{qualifiers.join('|')})\.#{Regexp.escape(tenant_column)}#{filter_operator}/i
      return true if statement.match?(qualified)

      single_table && statement.match?(/(?<![\w.])#{Regexp.escape(tenant_column)}#{filter_operator}/i)
    end

    # Only equality and IN count as scoping. `tenant_id != 1` or
    # `tenant_id > 0` still read across tenants.
    def filter_operator
      /\s*(?:=(?!=)|\bIN\s*\()/.source
    end

    def insert_includes_tenant_column?(statement)
      columns = statement[INSERT_COLUMNS, 1]
      return false unless columns

      columns.split(",").map { |column| column.strip.downcase }.include?(tenant_column.downcase)
    end

    # Removes comments, string literals and identifier quotes so that the
    # patterns above only see SQL structure.
    def normalize(sql)
      sql
        .gsub(%r{/\*.*?\*/}m, " ")
        .gsub(/--[^\n]*/, " ")
        .gsub(/'(?:[^']|'')*'/, "?")
        .delete("\"`")
        .gsub(/\s+/, " ")
        .strip
    end
  end
end
