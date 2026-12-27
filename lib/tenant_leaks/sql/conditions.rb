# frozen_string_literal: true

module TenantLeaks
  module Sql
    # Something a WHERE or ON clause guarantees about every matching row:
    #
    #   :value - column equals one of the tokens in `other`
    #   :link  - column equals another column, named in `other`
    #   :query - column is IN the subquery token in `other`
    Fact = Struct.new(:kind, :column, :other)

    # Reads the facts out of a condition. Facts joined by AND all hold. With
    # OR, only a fact that every branch repeats still holds, which is why
    # `tenant_id = 1 OR id = 5` does not count as a tenant filter.
    class Conditions
      EQUALS = ["=", "<=>"].freeze

      def self.facts(tokens)
        new.facts(tokens)
      end

      def facts(tokens)
        branches = split(tokens, "or")
        return terms(tokens).flat_map { |term| term_facts(term) } if branches.size == 1

        branches.map { |branch| facts(branch) }.reduce { |left, right| common(left, right) }
      end

      private

      def terms(tokens)
        split(tokens, "and")
      end

      # The AND in `BETWEEN 1 AND 5` does not separate two conditions.
      def split(tokens, keyword)
        parts   = [[]]
        between = false
        tokens.each do |token|
          if token.word?(keyword) && !(between && keyword == "and")
            parts << []
          else
            between = token.word?("between") || (between && !token.word?("and"))
            parts.last << token
          end
        end
        parts
      end

      def term_facts(term)
        return [] if term.empty? || term.first.word?("not")
        return term.first.query? ? [] : facts(term.first.value) if term.size == 1 && term.first.group?

        [comparison(term)].compact
      end

      def comparison(term)
        left, operator, *right = strip_casts(term)
        return if operator.nil? || right.empty?
        return membership(left, right) if operator.word?("in")
        return unless operator.symbol?(*EQUALS)

        equality(left, right)
      end

      def membership(column, right)
        return unless column.identifier? && right.first.group?
        return Fact.new(:query, column.value, right.first) if right.first.query?

        Fact.new(:value, column.value, right.first.value.reject { |token| token.symbol?(",") })
      end

      def equality(left, right)
        only = right.first if right.size == 1
        return (equality(only, [left]) if only&.identifier?) unless left.identifier?
        return Fact.new(:link, left.value, only.value) if only&.identifier?
        return Fact.new(:query, left.value, only) if only&.query?

        Fact.new(:value, left.value, right)
      end

      # `tenant_id = $1::bigint` compares with $1.
      def strip_casts(term)
        kept = []
        skip = false
        term.each do |token|
          kept << token unless skip || token.symbol?("::")
          skip = token.symbol?("::")
        end
        kept
      end

      def common(left, right)
        left.filter_map do |fact|
          matches = right.select { |other| [other.kind, other.column] == [fact.kind, fact.column] }
          next if matches.empty?
          next matches.find { |other| other == fact } unless fact.kind == :value

          Fact.new(:value, fact.column, fact.other + matches.flat_map(&:other))
        end
      end
    end
  end
end
