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
    TABLE              = /[a-z_][\w.]*/i
    TABLE_ALIAS        = /(?:\s+(?:AS\s+)?([a-z_]\w*))?/i
    # `FOR UPDATE`, `FOR NO KEY UPDATE` and `ON CONFLICT ... DO UPDATE` are
    # locking and upsert clauses, not tables being updated.
    TABLE_REFERENCE    = /\b(?:FROM|JOIN|(?<!FOR\s)(?<!KEY\s)(?<!DO\s)UPDATE|INTO)\s+(#{TABLE})#{TABLE_ALIAS}/i
    # Tables listed after the first one in `FROM a, b, c`.
    COMMA_TABLES       = /\bFROM\s+#{TABLE}#{TABLE_ALIAS}((?:\s*,\s*#{TABLE}#{TABLE_ALIAS})+)/i
    COMMA_TABLE        = /\A(#{TABLE})#{TABLE_ALIAS}\z/i
    INSERT_COLUMNS     = /\AINSERT\s+INTO\s+#{TABLE}\s*\(([^)]*)\)/i
    # The SET list of an UPDATE assigns values, it does not filter rows.
    SET_CLAUSE         = /(?<![\w.])SET\b.*?(?=\bWHERE\b|\bRETURNING\b|\z)/i
    # Comments and string literals, matched together so that `--` inside a
    # string or a quote inside a comment is read correctly.
    COMMENTS_AND_STRINGS = %r{'(?:[^']|'')*'|--[^\n]*|/\*.*?\*/}m
    RESERVED_WORDS = %w[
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
      unscoped = statement.match?(/\AINSERT\b/i) ? unscoped_insert(statement) : unscoped_filters(statement)
      unscoped.map { |reference| reference[:table] }.uniq
    end

    # The target table needs the tenant column in its column list. The
    # source of `INSERT ... SELECT` is checked like any other SELECT.
    def unscoped_insert(statement)
      target, source = statement.split(/(?=\bSELECT\b)/i, 2)
      unscoped = insert_includes_tenant_column?(target) ? [] : guarded_references(target)
      source ? unscoped + unscoped_filters(source) : unscoped
    end

    def unscoped_filters(statement)
      references = table_references(statement)
      guarded    = references.select { |reference| configuration.guarded_table?(reference[:table]) }
      return [] if guarded.empty?

      filters      = statement.gsub(SET_CLAUSE, " ")
      single_table = references.uniq { |reference| reference[:table] }.size == 1
      guarded.reject { |reference| scoped?(filters, reference, single_table) }
    end

    def guarded_references(statement)
      table_references(statement).select { |reference| configuration.guarded_table?(reference[:table]) }
    end

    def table_references(statement)
      references = statement.scan(TABLE_REFERENCE).map { |table_name, alias_name| reference(table_name, alias_name) }
      statement.scan(COMMA_TABLES) do |_first_alias, rest, _last_alias|
        rest.split(",").each do |item|
          match = item.strip.match(COMMA_TABLE)
          references << reference(match[1], match[2]) if match
        end
      end
      references
    end

    def reference(table_name, alias_name)
      alias_name = nil if alias_name.nil? || RESERVED_WORDS.include?(alias_name.downcase)
      { table: table_name.split(".").last.downcase, alias: alias_name&.downcase }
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
        .gsub(COMMENTS_AND_STRINGS) { |match| match.start_with?("'") ? "?" : " " }
        .delete("\"`")
        .gsub(/\s+/, " ")
        .strip
    end
  end
end
