# frozen_string_literal: true

module TenantLeaks
  module Sql
    # One table in a FROM, JOIN or UPDATE. `table` is nil for subqueries and
    # functions. `facts` holds the ON condition of a LEFT JOIN, which limits
    # the joined table but not the tables before it.
    Reference = Struct.new(:table, :alias_name, :facts) do
      def named?(name)
        name == alias_name || name == table
      end
    end

    # Reads `contacts c INNER JOIN messages m ON ... , other_table`.
    class TableList
      JOIN_WORDS = %w[inner left right full outer cross natural join straight_join].freeze
      NOT_ALIAS  = (JOIN_WORDS + %w[on using as force use ignore tablesample partition]).freeze

      attr_reader :references, :facts

      def initialize(tokens)
        @references = []
        @facts      = []
        segments(tokens).each { |join, segment| add(join, segment) }
      end

      private

      def segments(tokens)
        list = [[[], []]]
        tokens.each_with_index do |token, index|
          if token.symbol?(",")
            list << [[], []]
          elsif join_word?(token, tokens[index + 1])
            list << [[], []] if list.last[1].any?
            list.last[0] << token.value
          else
            list.last[1] << token
          end
        end
        list.reject { |_join, segment| segment.empty? }
      end

      # LEFT(name, 2) is a function call, not a join.
      def join_word?(token, following)
        token.word?(*JOIN_WORDS) && !(token.word?("left", "right") && following&.group?)
      end

      def add(join, segment)
        segment = segment.drop_while { |token| token.word?("only", "lateral") }
        head    = segment.first
        return if head.nil?
        return add_nested(head) if head.group? && !head.query?

        reference = Reference.new(table_name(segment), alias_name(segment), [])
        attach(join, reference, join_facts(segment, reference))
        @references << reference
      end

      def add_nested(head)
        nested = TableList.new(head.value)
        @references.concat(nested.references)
        @facts.concat(nested.facts)
      end

      def table_name(segment)
        head, following = segment
        return unless head.identifier? && !following&.group?

        head.value.split(".").last
      end

      def alias_name(segment)
        rest = segment.drop(1).drop_while { |token| token.group? || token.word?("as") }
        rest.first.value if rest.first&.identifier? && !NOT_ALIAS.include?(rest.first.value)
      end

      def join_facts(segment, reference)
        on = segment.index { |token| token.word?("on") }
        return Conditions.facts(segment.drop(on + 1)) if on

        using = segment.index { |token| token.word?("using") }
        using ? using_facts(segment[using + 1], reference) : []
      end

      def using_facts(columns, reference)
        previous = @references.last
        return [] unless previous && columns&.group?

        columns.value.select(&:identifier?).map do |column|
          Fact.new(:link, qualified(reference, column), qualified(previous, column))
        end
      end

      def qualified(reference, column)
        "#{reference.alias_name || reference.table}.#{column.value}"
      end

      # A RIGHT or FULL join returns the joined table's rows even when its
      # ON condition is false, so that condition limits nothing.
      def attach(join, reference, facts)
        return if join.intersect?(%w[right full])

        (join.include?("left") ? reference.facts : @facts).concat(facts)
      end
    end
  end
end
