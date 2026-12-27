# frozen_string_literal: true

module TenantLeaks
  # Reads one SQL statement and reports the tenant tables it touches without
  # a tenant filter, or with the filter of another tenant.
  class QueryInspector
    STATEMENT = /\A[\s(]*(?:SELECT|UPDATE|DELETE|INSERT|WITH)\b/i
    COMMENTS  = %r{\A(?:\s*(?:/\*.*?\*/|--[^\n]*))+}m

    attr_reader :configuration

    def initialize(configuration = TenantLeaks.configuration, connection: nil)
      @configuration = configuration
      @connection    = connection
    end

    # Returns a Violation, or nil when the statement is safe or out of scope.
    def inspect_sql(sql, binds: [])
      return nil if sql.nil? || !sql.sub(COMMENTS, "").match?(STATEMENT)

      @binds = binds
      blocks = Sql::Parser.blocks(sql, backslash_escapes: backslash_escapes?)
      leak(sql, blocks) || wrong_tenant(sql, blocks)
    end

    def guarded_table?(table)
      configuration.guarded_table?(table, connection: @connection)
    end

    # True for a subquery that reads tenant tables, all of them scoped.
    def scoped_query?(token)
      blocks = Sql::Parser.new.blocks(token.value)
      blocks.any? { |block| BlockScope.new(block, self).guards_any? } && blocks.all? { |block| leaking_tables(block).empty? }
    end

    # The column in `SELECT contacts.id FROM ...`, when there is only one.
    def selected_column(token)
      selected = Sql::Parser.new.blocks(token.value).first&.selected || []
      selected = selected.reject { |item| item.word?("distinct") }
      selected.first.value.split(".").last if selected.size == 1 && selected.first.identifier?
    end

    private

    def backslash_escapes?
      @connection.respond_to?(:adapter_name) && @connection.adapter_name.match?(/mysql|trilogy/i)
    end

    def leak(sql, blocks)
      tables = blocks.flat_map { |block| leaking_tables(block) }.uniq
      return if tables.empty?

      filters = blocks.flat_map(&:facts).reject { |fact| fact.kind == :link }.map { |fact| fact.column.split(".").last }
      Violation.new(sql:, tables:, tenant_column: configuration.tenant_column, filters: filters.uniq)
    end

    def leaking_tables(block)
      return insert_without_tenant(block) if block.kind == "insert"

      BlockScope.new(block, self).leaking.map(&:table)
    end

    def insert_without_tenant(block)
      table = block.references.first.table
      return [] unless guarded_table?(table)

      position = block.columns.index(configuration.tenant_column)
      missing  = position.nil? || block.rows.any? { |row| insert_value(row, position) == [nil] }
      missing ? [table] : []
    end

    def wrong_tenant(sql, blocks)
      current = configuration.current_tenant_id
      return if current.nil?

      blocks.each do |block|
        table, used = other_tenants(block, current).first
        next unless table

        return Violation.new(sql:, tables: [table], tenant_column: configuration.tenant_column,
                             used_tenant: used, current_tenant: current)
      end
      nil
    end

    def other_tenants(block, current)
      compared_values(block).filter_map do |table, values|
        used = values.find { |value| value.to_s != current.to_s }
        [table, used] if used
      end
    end

    # Pairs of table and tenant ids. Values that cannot be read, such as
    # function calls, are left out rather than guessed.
    def compared_values(block)
      return inserted_values(block) if block.kind == "insert"

      BlockScope.new(block, self).tenant_values.map do |reference, lists|
        [reference.table, lists.flat_map { |tokens| tokens.flat_map { |token| literal(token) } }.compact]
      end
    end

    def inserted_values(block)
      table    = block.references.first.table
      position = block.columns.index(configuration.tenant_column)
      return [] unless position && guarded_table?(table)

      [[table, block.rows.flat_map { |row| insert_value(row, position) }.compact]]
    end

    # An array with the value, [nil] for NULL, or [] when it is unknown.
    def insert_value(row, position)
      cells = row.slice_when { |token, following| token.symbol?(",") || following.symbol?(",") }
      cell  = cells.reject { |tokens| tokens.first.symbol?(",") }[position]
      cell&.size == 1 ? literal(cell.first) : []
    end

    def literal(token)
      case token.type
      when :string, :number then [token.value]
      when :bind            then token.value < @binds.size ? [@binds[token.value]] : []
      else token.word?("null") ? [nil] : []
      end
    end
  end
end
