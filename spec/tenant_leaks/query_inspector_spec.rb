# frozen_string_literal: true

RSpec.describe TenantLeaks::QueryInspector do
  subject(:inspector) { described_class.new(TenantLeaks.configuration) }

  def violation_for(sql, binds: [])
    inspector.inspect_sql(sql, binds:)
  end

  def leaking_tables(sql)
    violation_for(sql)&.tables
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

    it "flags only the joined table that is missing a filter when joins are strict" do
      TenantLeaks.configuration.strict_joins = true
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
      TenantLeaks.configuration.ignored_tables = %w[contacts]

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

  describe "filters that do not hold" do
    {
      "an OR that bypasses the filter" => "SELECT * FROM contacts WHERE tenant_id = 1 OR id = 5",
      "an OR inside parentheses" => "SELECT * FROM contacts WHERE (contacts.tenant_id = $1 OR contacts.id = $2)",
      "a negated filter" => "SELECT * FROM contacts WHERE NOT (tenant_id = 1)",
      "assigning the tenant column" => "UPDATE contacts SET tenant_id = 5 WHERE id = 1",
      "a NULL tenant" => "SELECT * FROM contacts WHERE tenant_id IS NULL",
      "comparing the column with itself" => "SELECT * FROM contacts WHERE contacts.tenant_id = contacts.tenant_id",
      "a filter inside a dollar-quoted string" => "SELECT * FROM contacts WHERE note = $$contacts.tenant_id = 1$$",
      "parentheses around the statement" => "(SELECT contacts.* FROM contacts)",
      "a filter that only limits a LEFT JOIN" =>
        "SELECT * FROM contacts LEFT JOIN plans ON plans.id = 1 AND contacts.tenant_id = 1",
      "a join to an unfiltered tenants table" =>
        "SELECT contacts.* FROM contacts INNER JOIN tenants ON tenants.id = contacts.tenant_id"
    }.each do |name, sql|
      it "flags #{name}" do
        expect(leaking_tables(sql)).to eq(["contacts"])
      end
    end
  end

  describe "filters that hold" do
    {
      "an OR next to the filter" => "SELECT * FROM contacts WHERE tenant_id = 1 AND (id = 5 OR id = 6)",
      "an OR that repeats the filter" => "SELECT * FROM contacts WHERE (tenant_id = 1 AND id = 5) OR (tenant_id = 1 AND id = 6)",
      "BETWEEN before the filter" => "SELECT * FROM contacts WHERE id BETWEEN 1 AND 5 AND tenant_id = 1",
      "a cast value" => "SELECT * FROM contacts WHERE tenant_id = $1::bigint",
      "a value on the left" => "SELECT * FROM contacts WHERE 1 = contacts.tenant_id",
      "a database setting" => "SELECT * FROM contacts WHERE tenant_id = current_setting('app.tenant')::bigint",
      "comment markers inside a string" => "SELECT * FROM contacts WHERE name = 'a--b' AND tenant_id = 1",
      "a locking clause" => "SELECT * FROM contacts WHERE tenant_id = 1 FOR UPDATE SKIP LOCKED",
      "a filtered tenants table" =>
        "SELECT contacts.* FROM contacts INNER JOIN tenants ON tenants.id = contacts.tenant_id WHERE tenants.slug = 'a'"
    }.each do |name, sql|
      it "allows #{name}" do
        expect(leaking_tables(sql)).to be_nil
      end
    end
  end

  describe "joins" do
    it "trusts a foreign key join to a scoped table" do
      sql = "SELECT * FROM contacts LEFT JOIN messages ON messages.contact_id = contacts.id WHERE contacts.tenant_id = 1"

      expect(leaking_tables(sql)).to be_nil
    end

    it "flags a join that is not on a foreign key" do
      sql = "SELECT * FROM contacts INNER JOIN messages ON messages.status = contacts.status WHERE contacts.tenant_id = 1"

      expect(leaking_tables(sql)).to eq(["messages"])
    end

    it "does not connect two tables through a shared one, as a user can belong to many tenants" do
      sql = <<~SQL
        SELECT * FROM contacts INNER JOIN users ON users.id = contacts.user_id
        INNER JOIN messages ON messages.user_id = users.id WHERE contacts.tenant_id = 1
      SQL

      expect(leaking_tables(sql)).to eq(["messages"])
    end

    it "checks every table in a comma-separated FROM list" do
      expect(leaking_tables("SELECT * FROM contacts c, messages m WHERE c.tenant_id = 1")).to eq(["messages"])
    end
  end

  describe "subqueries" do
    it "does not let the outer filter vouch for a subquery" do
      sql = "SELECT * FROM messages WHERE tenant_id = 1 AND contact_id IN (SELECT id FROM contacts WHERE phone = '1')"

      expect(leaking_tables(sql)).to eq(["contacts"])
    end

    it "does not let a subquery vouch for the outer query" do
      sql = "SELECT * FROM messages WHERE EXISTS (SELECT 1 FROM contacts WHERE contacts.tenant_id = 1)"

      expect(leaking_tables(sql)).to eq(["messages"])
    end

    it "trusts ids that come from a scoped subquery" do
      sql = "SELECT * FROM messages WHERE contact_id IN (SELECT contacts.id FROM contacts WHERE contacts.tenant_id = 1)"

      expect(leaking_tables(sql)).to be_nil
    end

    it "checks each side of a UNION" do
      sql = "SELECT id FROM contacts WHERE tenant_id = 1 UNION ALL SELECT id FROM messages"

      expect(leaking_tables(sql)).to eq(["messages"])
    end

    it "checks inside a CTE and does not take its name for a table" do
      scoped   = "WITH messages AS (SELECT * FROM contacts WHERE tenant_id = 1) SELECT * FROM messages"
      unscoped = "WITH recent AS (SELECT * FROM contacts) SELECT * FROM recent"

      expect(leaking_tables(scoped)).to be_nil
      expect(leaking_tables(unscoped)).to eq(["contacts"])
    end

    it "checks a derived table" do
      expect(leaking_tables("SELECT count(*) FROM (SELECT 1 FROM contacts LIMIT 5) sub")).to eq(["contacts"])
    end
  end

  describe "writes" do
    it "allows an upsert that sets the tenant column" do
      sql = "INSERT INTO contacts (name, tenant_id) VALUES ($1, $2) ON CONFLICT (id) DO UPDATE SET name = excluded.name"

      expect(leaking_tables(sql)).to be_nil
    end

    it "flags an insert with a NULL tenant" do
      expect(leaking_tables("INSERT INTO contacts (name, tenant_id) VALUES ('a', NULL)")).to eq(["contacts"])
    end

    it "checks the source of INSERT ... SELECT" do
      sql = "INSERT INTO messages (body, tenant_id) SELECT name, 1 FROM contacts"

      expect(leaking_tables(sql)).to eq(["contacts"])
    end
  end

  describe "the current tenant" do
    before { TenantLeaks.configuration.current_tenant = -> { 1 } }

    it "allows queries for that tenant" do
      expect(violation_for("SELECT * FROM contacts WHERE tenant_id = $1", binds: [1])).to be_nil
      expect(violation_for("SELECT * FROM contacts WHERE tenant_id = 1")).to be_nil
    end

    it "reports a query for another tenant" do
      violation = violation_for("SELECT * FROM contacts WHERE phone = ? AND tenant_id = ?", binds: ["0100", 2])

      expect(violation).to be_wrong_tenant
      expect(violation.message).to include("uses tenant_id 2, but the current tenant is 1")
    end

    it "reports another tenant hidden in a list or an insert" do
      expect(violation_for("SELECT * FROM contacts WHERE tenant_id IN (1, 3)")).to be_wrong_tenant
      expect(violation_for("INSERT INTO contacts (name, tenant_id) VALUES (?, ?)", binds: ["a", 2])).to be_wrong_tenant
    end

    it "does not guess when the value cannot be read" do
      expect(violation_for("SELECT * FROM contacts WHERE tenant_id = $1")).to be_nil
    end

    it "is skipped when no tenant is set" do
      TenantLeaks.configuration.current_tenant = -> {}

      expect(violation_for("SELECT * FROM contacts WHERE tenant_id = 2")).to be_nil
    end
  end

  it "accepts a filter on a trusted column" do
    TenantLeaks.configuration.trusted_columns = %i[contact_id]

    expect(leaking_tables("SELECT * FROM messages WHERE contact_id = 1")).to be_nil
  end

  it "survives SQL it cannot make sense of" do
    broken = ["SELECT", "SELECT (", "SELECT * FROM", "INSERT INTO", "UPDATE contacts SET", "WITH", "SELECT ') FROM contacts"]

    expect { broken.each { |sql| violation_for(sql) } }.not_to raise_error
  end

  context "with a custom tenant column" do
    before { TenantLeaks.configuration.tenant_column = :account_id }

    it "checks that column instead" do
      expect(violation_for('SELECT * FROM "contacts" WHERE "contacts"."account_id" = 1')).to be_nil
      expect(violation_for('SELECT * FROM "contacts" WHERE "contacts"."tenant_id" = 1')).not_to be_nil
    end
  end
end
