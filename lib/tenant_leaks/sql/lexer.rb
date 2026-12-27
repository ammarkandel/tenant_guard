# frozen_string_literal: true

module TenantLeaks
  module Sql
    # type is one of :word, :name (quoted identifier), :string, :number,
    # :bind (value is its position), :symbol, or :group (value is an array
    # of the tokens between two parentheses).
    Token = Struct.new(:type, :value) do
      def word?(*words)
        type == :word && words.include?(value)
      end

      def symbol?(*symbols)
        type == :symbol && symbols.include?(value)
      end

      def group?
        type == :group
      end

      def identifier?
        type == :name || (type == :word && !Lexer::CONSTANTS.include?(value))
      end

      # A parenthesised query, as opposed to a list or an expression.
      def query?
        return false unless group? && value.any?

        value.first.word?("select", "with") || value.first.query?
      end
    end

    # Turns SQL text into nested tokens. Comments are dropped, and string
    # contents become values, so nothing inside them looks like SQL.
    class Lexer
      CONSTANTS  = %w[null true false default].freeze
      PART       = /"(?:[^"]|"")+"|`[^`]+`|\[[a-z_]\w*\]|[a-z_][\w$]*/i
      IDENTIFIER = /#{PART}(?:\.#{PART})*/
      COMMENT    = %r{/\*.*?\*/|--[^\n]*}m
      DOLLAR     = /\$([a-z_]\w*|)\$(.*?)\$\1\$/mi
      OPERATOR   = /<=>|<>|!=|<=|>=|::|\|\||[^\s]/
      # MySQL, and E'' strings in PostgreSQL, escape quotes with a backslash.
      ESCAPED    = /'((?:[^'\\]|\\.|'')*)'/m
      STANDARD   = /'((?:[^']|'')*)'/

      def initialize(sql, backslash_escapes: false)
        @scanner = StringScanner.new(sql)
        @string  = backslash_escapes ? ESCAPED : STANDARD
        @binds   = 0
      end

      def tokens
        stack = [[]]
        until @scanner.eos?
          next if @scanner.skip(/\s+/) || @scanner.skip(COMMENT)

          nest(stack, next_token)
        end
        close(stack) while stack.size > 1
        stack.first
      end

      private

      def nest(stack, token)
        if token.symbol?("(")
          stack.push([])
        elsif token.symbol?(")")
          close(stack) if stack.size > 1
        else
          stack.last << token
        end
      end

      def close(stack)
        inner = stack.pop
        stack.last << Token.new(:group, inner)
      end

      def next_token
        string || bind || number || identifier || Token.new(:symbol, @scanner.scan(OPERATOR))
      end

      def string
        found = @scanner.scan(@string) || (@scanner.scan(/E/i) if @scanner.check(/E'/i) && @scanner.check(/E#{ESCAPED}/i))
        return dollar_string unless found

        @scanner.scan(ESCAPED) if found.casecmp?("E")
        Token.new(:string, @scanner[1].gsub("''", "'"))
      end

      def dollar_string
        Token.new(:string, @scanner[2]) if @scanner.scan(DOLLAR)
      end

      def bind
        return Token.new(:bind, @scanner[1].to_i - 1) if @scanner.scan(/\$(\d+)/)
        return unless @scanner.scan(/\?/)

        Token.new(:bind, (@binds += 1) - 1)
      end

      def number
        value = @scanner.scan(/\d+(?:\.\d+)?/)
        Token.new(:number, value) if value
      end

      def identifier
        text = @scanner.scan(IDENTIFIER)
        return unless text

        Token.new(text.match?(/["`\[]/) ? :name : :word, text.delete("\"`[]").downcase)
      end
    end
  end
end
