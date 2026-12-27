# frozen_string_literal: true

module TenantLeaks
  # Decides which tables of one SELECT, UPDATE or DELETE are limited to a
  # tenant. A table is, when it has:
  #
  # * its own tenant filter, or a filter on a trusted column
  # * a tenant column equal to that of a table that is limited
  # * a foreign key join to a table that is limited (unless strict_joins)
  class BlockScope
    def initialize(block, inspector)
      @block     = block
      @inspector = inspector
      @config    = inspector.configuration
    end

    def leaking
      guarded = references.select { |reference| guarded?(reference) }
      return [] if guarded.empty?

      guarded - scoped_references
    end

    def guards_any?
      references.any? { |reference| guarded?(reference) }
    end

    # Tokens that the tenant column of a guarded table is compared with.
    def tenant_values
      references.select { |reference| guarded?(reference) }.to_h do |reference|
        facts = facts_for(reference).select { |fact| fact.kind == :value && tenant_column?(reference, fact.column) }
        [reference, facts.map(&:other)]
      end
    end

    private

    def references
      @block.references
    end

    def guarded?(reference)
      reference.table && @inspector.guarded_table?(reference.table)
    end

    def facts_for(reference)
      @block.facts + reference.facts
    end

    # Repeats until nothing changes, as one scoped table can vouch for the next.
    def scoped_references
      scoped = []
      loop do
        found = (references - scoped).select do |reference|
          facts_for(reference).any? { |fact| scopes?(reference, fact, scoped) }
        end
        return scoped if found.empty?

        scoped += found
      end
    end

    def scopes?(reference, fact, scoped)
      case fact.kind
      when :value then guarded?(reference) && trusted_filter?(reference, fact.column)
      when :query then subquery_scopes?(reference, fact)
      when :link
        link_scopes?(reference, fact.column, fact.other, scoped) || link_scopes?(reference, fact.other, fact.column, scoped)
      end
    end

    def trusted_filter?(reference, column)
      tenant_column?(reference, column) || (owner(column) == reference && @config.trusted_columns.include?(base(column)))
    end

    def subquery_scopes?(reference, fact)
      return false unless owner(fact.column) == reference
      return true if tenant_column?(reference, fact.column)

      foreign_key?(base(fact.column), @inspector.selected_column(fact.other)) && @inspector.scoped_query?(fact.other)
    end

    def link_scopes?(reference, column, other, scoped)
      return false unless owner(column) == reference
      return tenant_link?(other, scoped) if guarded?(reference) && tenant_column?(reference, column)

      key_link?(reference, column, other, scoped)
    end

    # contacts.tenant_id = messages.tenant_id, or = tenants.id
    def tenant_link?(other, scoped)
      target = owner(other)
      return outer_column?(other) if target.nil?
      return scoped.include?(target) && tenant_column?(target, other) if guarded?(target)

      target.table.nil? || facts_for(target).any? { |fact| fact.kind == :value && owner(fact.column) == target }
    end

    # messages.contact_id = contacts.id. Two foreign keys pointing at a third
    # table prove nothing: one user can belong to several tenants. For the
    # same reason a shared table is only followed from its own foreign key.
    def key_link?(reference, column, other, scoped)
      return false unless foreign_key?(base(column), base(other))
      return false if !guarded?(reference) && base(column) == "id"

      target = owner(other)
      target ? scoped.include?(target) : outer_column?(other) && @inspector.guarded_table?(other.split(".")[-2])
    end

    def foreign_key?(column, other)
      return false if @config.strict_joins || other.nil?

      [column, other].include?("id") && [column, other].all? { |name| name == "id" || name.end_with?("_id") }
    end

    # A column of the query around this one, which is checked on its own.
    def outer_column?(column)
      column.include?(".")
    end

    def tenant_column?(reference, column)
      base(column) == @config.tenant_column && owner(column) == reference
    end

    def base(column)
      column.split(".").last
    end

    def owner(column)
      qualifier = column.split(".")[-2]
      return (references.first if references.size == 1) unless qualifier

      references.find { |reference| reference.named?(qualifier) }
    end
  end
end
