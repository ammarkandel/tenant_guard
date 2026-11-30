# frozen_string_literal: true

require "set"

module TenantGuard
  # Reads one SQL statement and reports the tenant tables it touches
  # without a tenant filter.
  #
  # This is a heuristic scanner, not a full SQL parser. It is tuned for the
  # SQL that ActiveRecord generates, where tenant scoping shows up as
  # `"table"."tenant_id" = $1` or `"table"."tenant_id" IN (...)`.
  class QueryInspector
    GUARDED_STATEMENTS = /\A[\s(]*(SELECT|UPDATE|DELETE|INSERT|WITH)\b/i
    TABLE_NAME         = /([a-z_][\w.]*)(?:\s+(?:AS\s+)?([a-z_]\w*))?/i
    TABLE_REFERENCE    = /\b(FROM|JOIN|UPDATE|INTO)\s+#{TABLE_NAME.source}/i
    LISTED_TABLE       = /\G\s*,\s*#{TABLE_NAME.source}/i
    INSERT_COLUMNS     = /\AINSERT\s+INTO\s+[a-z_][\w.]*\s*\(([^)]*)\)/i
    OR_KEYWORD         = /\bOR\b/i

    # Comments, string literals and PostgreSQL dollar-quoted strings, matched
    # in one pass so that `--` inside a string is not taken for a comment.
    NOISE = %r{/\*.*?\*/|--[^\n]*|'(?:[^']|'')*'|\$([a-z_]\w*|)\$.*?\$\1\$}mi

    RESERVED_WORDS = %w[
      where inner left right full outer cross join on using set values order group
      having limit offset returning union except intersect window for as select
      lateral only natural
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

      single_table = references.uniq { |reference| reference[:table] }.size == 1
      unscoped     = guarded.reject { |reference| scoped_reference?(statement, reference, single_table) }
      unscoped.map { |reference| reference[:table] }.uniq
    end

    # The target of an INSERT is scoped by its column list. Every other
    # reference, including the source tables of INSERT ... SELECT, needs a filter.
    def scoped_reference?(statement, reference, single_table)
      if reference[:keyword] == "into"
        insert_includes_tenant_column?(statement)
      else
        scoped?(statement, reference, single_table)
      end
    end

    def table_references(statement)
      references = []

      statement.to_enum(:scan, TABLE_REFERENCE).map { Regexp.last_match }.each do |match|
        keyword = match[1].downcase
        add_reference(references, keyword, match[2], match[3])
        add_listed_tables(references, statement, match.end(0)) if keyword == "from"
      end

      references
    end

    # FROM a, b, c
    def add_listed_tables(references, statement, position)
      while (listed = LISTED_TABLE.match(statement, position))
        add_reference(references, "from", listed[1], listed[2])
        position = listed.end(0)
      end
    end

    def add_reference(references, keyword, table_name, alias_name)
      table = table_name.split(".").last.downcase
      return if RESERVED_WORDS.include?(table)

      alias_name = nil if alias_name.nil? || RESERVED_WORDS.include?(alias_name.downcase)
      references << { keyword: keyword, table: table, alias: alias_name&.downcase }
    end

    def scoped?(statement, reference, single_table)
      qualifiers = [reference[:table], reference[:alias]].compact.map { |name| Regexp.escape(name) }
      qualified  = /\b(?:#{qualifiers.join('|')})\.#{Regexp.escape(tenant_column)}#{filter_operator}/i
      return true if filter_applies?(statement, qualified)

      single_table && filter_applies?(statement, /(?<![\w.])#{Regexp.escape(tenant_column)}#{filter_operator}/i)
    end

    # Only equality and IN count as scoping. `tenant_id != 1` or
    # `tenant_id > 0` still read across tenants.
    def filter_operator
      /\s*(?:=(?!=)|\bIN\s*\()/.source
    end

    # A filter only scopes the query when no OR sits beside it.
    # `tenant_id = 1 OR id = 5` reads every tenant's row 5, while
    # `tenant_id = 1 AND (id = 5 OR id = 6)` is still scoped.
    def filter_applies?(statement, pattern)
      or_groups = groups_with_or(statement)

      statement.to_enum(:scan, pattern).map { Regexp.last_match }.any? do |match|
        enclosing = enclosing_groups(statement, match.begin(0))
        (enclosing + [nil]).none? { |group| or_groups.include?(group) }
      end
    end

    # Returns the opening positions of the parentheses that contain an OR
    # directly (not inside a nested pair). nil stands for the top level.
    def groups_with_or(statement)
      statement.to_enum(:scan, OR_KEYWORD).map { Regexp.last_match.begin(0) }.to_set do |position|
        enclosing_groups(statement, position).last
      end
    end

    def enclosing_groups(statement, position)
      stack = []
      statement[0, position].each_char.with_index do |char, index|
        if char == "("
          stack.push(index)
        elsif char == ")"
          stack.pop
        end
      end
      stack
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
        .gsub(NOISE) { |token| token.start_with?("/*", "--") ? " " : "?" }
        .delete("\"`")
        .gsub(/\s+/, " ")
        .strip
    end
  end
end
