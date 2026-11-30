# frozen_string_literal: true

RSpec.describe TenantGuard::QueryInspector do
  subject(:inspector) { described_class.new(TenantGuard.configuration) }

  def violation_for(sql)
    inspector.inspect_sql(sql)
  end

  describe "SELECT" do
    it "allows a query scoped by the tenant column" do
      sql = 'SELECT "contacts".* FROM "contacts" WHERE "contacts"."tenant_id" = $1 LIMIT $2'

      expect(violation_for(sql)).to be_nil
    end

    it "allows a query scoped with IN" do
      sql = 'SELECT "contacts".* FROM "contacts" WHERE "contacts"."tenant_id" IN (1, 2)'

      expect(violation_for(sql)).to be_nil
    end

    it "flags a query with no tenant filter" do
      violation = violation_for('SELECT "contacts".* FROM "contacts" WHERE "contacts"."id" = $1')

      expect(violation.tables).to eq(["contacts"])
      expect(violation.message).to include("not scoped by tenant_id")
    end

    it "flags a query that only compares the tenant column with !=" do
      sql = 'SELECT "contacts".* FROM "contacts" WHERE "contacts"."tenant_id" != 1'

      expect(violation_for(sql)).not_to be_nil
    end

    it "does not treat the tenant column in the select list as a filter" do
      sql = 'SELECT "contacts"."tenant_id", "contacts"."name" FROM "contacts"'

      expect(violation_for(sql)).not_to be_nil
    end

    it "accepts an unqualified tenant column when only one table is involved" do
      expect(violation_for("SELECT * FROM contacts WHERE tenant_id = 7")).to be_nil
    end

    it "accepts a filter written against a table alias" do
      expect(violation_for("SELECT c.* FROM contacts AS c WHERE c.tenant_id = 7")).to be_nil
    end

    it "flags only the joined table that is missing a filter" do
      sql = <<~SQL
        SELECT "contacts".* FROM "contacts"
        INNER JOIN "messages" ON "messages"."contact_id" = "contacts"."id"
        WHERE "contacts"."tenant_id" = $1
      SQL

      expect(violation_for(sql).tables).to eq(["messages"])
    end

    it "allows a join where both tables are scoped" do
      sql = <<~SQL
        SELECT "contacts".* FROM "contacts"
        INNER JOIN "messages" ON "messages"."contact_id" = "contacts"."id"
          AND "messages"."tenant_id" = "contacts"."tenant_id"
        WHERE "contacts"."tenant_id" = $1
      SQL

      expect(violation_for(sql)).to be_nil
    end

    it "ignores tables that are not tenant tables" do
      expect(violation_for('SELECT "plans".* FROM "plans"')).to be_nil
    end

    it "ignores tables listed in ignored_tables" do
      TenantGuard.configuration.ignored_tables = %w[contacts]

      expect(violation_for('SELECT "contacts".* FROM "contacts"')).to be_nil
    end

    it "is not fooled by the tenant filter inside a string literal" do
      sql = %q(SELECT "contacts".* FROM "contacts" WHERE "contacts"."note" = 'contacts.tenant_id = 1')

      expect(violation_for(sql)).not_to be_nil
    end

    it "is not fooled by the tenant filter inside a comment" do
      sql = 'SELECT "contacts".* FROM "contacts" /* contacts.tenant_id = 1 */'

      expect(violation_for(sql)).not_to be_nil
    end

    it "flags a tenant filter that an OR can bypass" do
      sql = 'SELECT "contacts".* FROM "contacts" WHERE ("contacts"."tenant_id" = $1 OR "contacts"."id" = $2)'

      expect(violation_for(sql)).not_to be_nil
    end

    it "allows an OR that sits next to the tenant filter, not around it" do
      sql = <<~SQL
        SELECT "contacts".* FROM "contacts"
        WHERE "contacts"."tenant_id" = $1 AND ("contacts"."name" = $2 OR "contacts"."phone" = $3)
      SQL

      expect(violation_for(sql)).to be_nil
    end

    it "flags every table in a comma-separated FROM list" do
      expect(violation_for("SELECT * FROM contacts, messages WHERE contacts.tenant_id = 1").tables).to eq(["messages"])
    end

    it "checks a statement wrapped in parentheses" do
      expect(violation_for('(SELECT "contacts".* FROM "contacts")')).not_to be_nil
    end

    it "does not take -- inside a string for a comment" do
      sql = "SELECT * FROM contacts WHERE contacts.note = '--' AND contacts.tenant_id = 1"

      expect(violation_for(sql)).to be_nil
    end

    it "is not fooled by the tenant filter inside a dollar-quoted string" do
      expect(violation_for("SELECT * FROM contacts WHERE note = $$contacts.tenant_id = 1$$")).not_to be_nil
    end

    it "handles schema-qualified table names" do
      expect(violation_for('SELECT * FROM "public"."contacts"')&.tables).to eq(["contacts"])
    end
  end

  describe "UPDATE and DELETE" do
    it "flags an unscoped update_all" do
      expect(violation_for('UPDATE "contacts" SET "archived" = TRUE')).not_to be_nil
    end

    it "allows a scoped update" do
      sql = 'UPDATE "contacts" SET "archived" = TRUE WHERE "contacts"."tenant_id" = $1'

      expect(violation_for(sql)).to be_nil
    end

    it "flags an unscoped delete" do
      expect(violation_for('DELETE FROM "messages" WHERE "messages"."id" = $1')).not_to be_nil
    end
  end

  describe "INSERT" do
    it "allows an insert that sets the tenant column" do
      sql = 'INSERT INTO "contacts" ("name", "tenant_id") VALUES ($1, $2) RETURNING "id"'

      expect(violation_for(sql)).to be_nil
    end

    it "flags an insert without the tenant column" do
      expect(violation_for('INSERT INTO "contacts" ("name") VALUES ($1)')).not_to be_nil
    end

    it "checks the source table of INSERT ... SELECT" do
      sql = 'INSERT INTO "messages" ("body", "tenant_id") SELECT "contacts"."name", 1 FROM "contacts"'

      expect(violation_for(sql).tables).to eq(["contacts"])
    end
  end

  describe "statements outside its scope" do
    it "ignores transactions and schema statements" do
      statements = ["BEGIN", "COMMIT", "SAVEPOINT active_record_1", 'CREATE TABLE "contacts" ("id" bigint)']

      expect(statements.map { |sql| violation_for(sql) }).to all(be_nil)
    end

    it "ignores empty input" do
      expect(violation_for(nil)).to be_nil
      expect(violation_for("")).to be_nil
    end
  end

  context "with a custom tenant column" do
    before { TenantGuard.configuration.tenant_column = :account_id }

    it "checks that column instead" do
      expect(violation_for('SELECT * FROM "contacts" WHERE "contacts"."account_id" = 1')).to be_nil
      expect(violation_for('SELECT * FROM "contacts" WHERE "contacts"."tenant_id" = 1')).not_to be_nil
    end
  end
end
