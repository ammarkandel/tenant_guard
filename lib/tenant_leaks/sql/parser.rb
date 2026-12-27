# frozen_string_literal: true

module TenantLeaks
  module Sql
    # One SELECT, UPDATE, DELETE or INSERT, without its subqueries.
    Block = Struct.new(:kind, :references, :facts, :selected, :columns, :rows, keyword_init: true)

    # Splits a statement into blocks, one for every SELECT it contains, so
    # that a tenant filter in one query never vouches for another.
    class Parser
      CLAUSES = %w[
        select from where group having order limit offset fetch window for returning set using update delete insert
      ].freeze
      SET_OPERATIONS = %w[union intersect except].freeze

      def self.blocks(sql, **options)
        new.blocks(Lexer.new(sql, **options).tokens)
      end

      def blocks(tokens, ctes = [])
        return blocks(tokens.first.value, ctes) if tokens.size == 1 && tokens.first.group?
        return with_blocks(tokens, ctes) if tokens.first&.word?("with")

        split_branches(tokens).flat_map do |branch|
          next blocks(branch, ctes) if branch.first&.group?

          [block(branch, ctes)].compact + nested_blocks(branch, ctes) + insert_source(branch, ctes)
        end
      end

      private

      # WITH recent AS (SELECT ...), other AS (...) SELECT ... FROM recent
      def with_blocks(tokens, ctes)
        main  = tokens.index { |token| token.word?("select", "insert", "update", "delete") } || tokens.size
        head  = tokens[0...main]
        names = head.each_cons(2).filter_map { |token, following| token.value if cte_name?(token, following) }
        ctes += names
        nested_blocks(head, ctes) + blocks(tokens[main..], ctes)
      end

      def cte_name?(token, following)
        token.identifier? && !token.word?("with", "recursive", "as", "materialized", "not") &&
          (following.word?("as") || following.group?)
      end

      def split_branches(tokens)
        branches = [[]]
        tokens.each do |token|
          if token.word?(*SET_OPERATIONS)
            branches << []
          elsif !(branches.size > 1 && branches.last.empty? && token.word?("all", "distinct"))
            branches.last << token
          end
        end
        branches.reject(&:empty?)
      end

      def nested_blocks(tokens, ctes)
        tokens.select(&:group?).flat_map do |token|
          token.query? || write?(token) ? blocks(token.value, ctes) : nested_blocks(token.value, ctes)
        end
      end

      # PostgreSQL allows WITH removed AS (DELETE FROM ... RETURNING *).
      def write?(token)
        token.value.first&.word?("insert", "update", "delete")
      end

      def block(tokens, ctes)
        kind = tokens.first
        return Insert.new(tokens).block if kind&.word?("insert")
        return unless kind&.word?("select", "update", "delete")

        query_block(kind.value, clauses(tokens, kind.value), ctes)
      end

      def query_block(kind, clauses, ctes)
        lists = table_clauses(kind, clauses).map { |tokens| TableList.new(tokens) }
        references = lists.flat_map(&:references)
        references.each { |reference| hide_cte(reference, ctes) }
        Block.new(kind:, references:, selected: clauses["select"],
                  facts: lists.flat_map(&:facts) + Conditions.facts(clauses.fetch("where", [])))
      end

      # A CTE is not a table. Its own query is checked separately.
      def hide_cte(reference, ctes)
        return unless ctes.include?(reference.table)

        reference.alias_name ||= reference.table
        reference.table = nil
      end

      def table_clauses(kind, clauses)
        names = { "update" => %w[update from], "delete" => %w[from using] }.fetch(kind, %w[from])
        clauses.values_at(*names).compact
      end

      def clauses(tokens, kind)
        found = {}
        name  = nil
        tokens.each_with_index do |token, index|
          if clause?(token, tokens[index - 1], tokens[index + 1], kind, name)
            name = token.value
            found[name] ||= []
          elsif name
            found[name] << token
          end
        end
        found
      end

      def clause?(token, previous, following, kind, current)
        return false unless token.word?(*CLAUSES)

        case token.value
        when "from"             then !previous.word?("distinct")
        when "using"            then kind == "delete" && !following&.group?
        when "set"              then kind == "update"
        when "update", "delete" then current.nil?
        else true
        end
      end

      # INSERT INTO messages (...) SELECT ... FROM contacts
      def insert_source(tokens, ctes)
        return [] unless tokens.first&.word?("insert")

        source = Insert.new(tokens).source
        source.empty? ? [] : blocks(source, ctes)
      end
    end
  end
end
