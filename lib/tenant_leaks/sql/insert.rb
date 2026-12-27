# frozen_string_literal: true

module TenantLeaks
  module Sql
    # Reads INSERT INTO contacts (name, tenant_id) VALUES (...), (...)
    # or INSERT INTO messages (...) SELECT ... FROM contacts.
    class Insert
      def initialize(tokens)
        into   = tokens.index { |token| token.word?("into") }
        @table = into && tokens[into + 1]
        @rest  = into ? tokens.drop(into + 2) : []
      end

      def block
        return unless @table&.identifier?

        reference = Reference.new(@table.value.split(".").last, nil, [])
        Block.new(kind: "insert", references: [reference], facts: [], columns:, rows:)
      end

      # The query that supplies the rows, without any ON CONFLICT clause.
      def source
        query  = @rest.drop_while { |token| !token.word?("select", "with") }
        finish = query.each_cons(2).find_index do |token, following|
          token.word?("on") && following.word?("conflict", "duplicate")
        end
        finish ? query.take(finish) : query
      end

      private

      def columns
        list = @rest.first
        return [] unless list&.group? && !list.query?

        list.value.select(&:identifier?).map(&:value)
      end

      def rows
        values = @rest.drop_while { |token| !token.word?("values") }.drop(1)
        values.take_while { |token| token.group? || token.symbol?(",") }.select(&:group?).map(&:value)
      end
    end
  end
end
