# frozen_string_literal: true

require "set"

module TenantGuard
  # Low-level helpers that QueryInspector uses to read SQL text.
  module SqlText
    OR_KEYWORD = /\bOR\b/i

    # Comments, string literals and PostgreSQL dollar-quoted strings, matched
    # in one pass so that `--` inside a string is not taken for a comment.
    NOISE = %r{/\*.*?\*/|--[^\n]*|'(?:[^']|'')*'|\$([a-z_]\w*|)\$.*?\$\1\$}mi

    module_function

    # Removes comments, string literals and identifier quotes so that the
    # inspector's patterns only see SQL structure.
    def normalize(sql)
      sql
        .gsub(NOISE) { |token| token.start_with?("/*", "--") ? " " : "?" }
        .delete("\"`")
        .gsub(/\s+/, " ")
        .strip
    end

    # True when an OR sits in the same parentheses as the position, or in
    # any parentheses around it.
    def inside_or?(statement, position)
      or_groups = groups_with_or(statement)
      (enclosing_groups(statement, position) + [nil]).any? { |group| or_groups.include?(group) }
    end

    # Opening positions of the parentheses that contain an OR directly
    # (not inside a nested pair). nil stands for the top level.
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
  end
end
