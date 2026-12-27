# frozen_string_literal: true

require "active_record"

RSpec.describe "TenantLeaks with ActiveRecord" do
  before(:all) do # rubocop:disable RSpec/BeforeAfterAll
    ActiveRecord::Base.establish_connection(adapter: "sqlite3", database: ":memory:")
    ActiveRecord::Schema.verbose = false
    ActiveRecord::Schema.define do
      create_table(:tenants) { |t| t.string :name }
      create_table(:users)   { |t| t.string :name }
      create_table(:plans)   { |t| t.string :name }
      create_table(:contacts) do |t|
        t.integer :tenant_id
        t.string :phone
        t.timestamps
      end
      create_table(:messages) do |t|
        t.integer :tenant_id
        t.integer :contact_id
        t.integer :user_id
      end
    end
  end

  before do
    stub_const("Tenant", Class.new(ActiveRecord::Base) { has_many :contacts })
    stub_const("User", Class.new(ActiveRecord::Base) { has_many :messages })
    stub_const("Plan", Class.new(ActiveRecord::Base))
    stub_const("Contact", Class.new(ActiveRecord::Base) { has_many :messages })
    stub_const("Message", Class.new(ActiveRecord::Base) { belongs_to :contact })
    TenantLeaks.configuration.tenant_tables = nil
    TenantLeaks.configuration.mode = :off
    TenantLeaks.install!
    Message.create!(tenant_id: tenant.id, contact:)
    TenantLeaks.configuration.mode = :raise
  end

  after do
    TenantLeaks.configuration.mode = :off
    [Message, Contact, Tenant].each(&:delete_all)
    TenantLeaks::Guard.uninstall!
  end

  let(:tenant)  { Tenant.create!(name: "a") }
  let(:contact) { Contact.create!(tenant_id: tenant.id, phone: "0100") }

  describe "everyday code that is safe" do
    {
      "tenant.contacts" => -> { tenant.contacts.to_a },
      "record.update!" => -> { contact.update!(phone: "0101") },
      "record.touch" => -> { contact.touch },
      "record.reload" => -> { contact.reload },
      "record.destroy" => -> { contact.destroy },
      "a has_many of a loaded record" => -> { contact.messages.to_a },
      "a belongs_to of a loaded record" => -> { tenant.contacts.first.messages.first.contact },
      "includes" => -> { tenant.contacts.includes(:messages).to_a },
      "eager_load" => -> { tenant.contacts.eager_load(:messages).to_a },
      "joins" => -> { tenant.contacts.joins(:messages).to_a },
      "a scoped subquery" => -> { Message.where(contact_id: tenant.contacts.select(:id)).to_a },
      "a table without the tenant column" => -> { Plan.all.to_a },
      "find_each" => -> { tenant.contacts.find_each(&:id) },
      "pluck, count and exists?" => -> { [tenant.contacts.pluck(:phone), tenant.contacts.count, tenant.contacts.exists?] }
    }.each do |name, code|
      it "allows #{name}" do
        expect { instance_exec(&code) }.not_to raise_error
      end
    end
  end

  describe "leaks" do
    {
      "where without the tenant" => -> { Contact.where(phone: "0100").to_a },
      "find by id" => -> { Contact.find(contact.id) },
      "count" => -> { Message.count },
      "eager_load without the tenant" => -> { Contact.eager_load(:messages).to_a },
      "includes without the tenant" => -> { Contact.includes(:messages).to_a },
      "an association of a record that tenants share" => -> { User.create!(name: "u").messages.to_a },
      "or" => -> { Contact.where(tenant_id: 1).or(Contact.where(phone: "0100")).to_a },
      "unscoped" => -> { Contact.unscoped.first },
      "an unscoped subquery" => -> { Message.where(tenant_id: 1, contact_id: Contact.select(:id)).to_a },
      "a create without a tenant" => -> { Contact.create!(phone: "0102") },
      "find_by_sql" => -> { Contact.find_by_sql("SELECT * FROM contacts") }
    }.each do |name, code|
      it "stops #{name}" do
        contact
        expect { instance_exec(&code) }.to raise_error(TenantLeaks::LeakError)
      end
    end

    it "stops a write before it reaches the database" do
      expect { Message.delete_all }.to raise_error(TenantLeaks::LeakError)
      expect { Contact.where(phone: "0100").update_all(phone: "x") }.to raise_error(TenantLeaks::LeakError)

      remaining = TenantLeaks.allow_cross_tenant { [Message.count, Contact.where(phone: "0100").count] }
      expect(remaining).to eq([1, 1])
    end

    it "keeps ActiveRecord usable after stopping a query" do
      expect { Contact.count }.to raise_error(TenantLeaks::LeakError)
      expect(tenant.contacts.count).to eq(1)
    end

    it "reports queries for another tenant, reading the bound value" do
      current = tenant.id
      TenantLeaks.configuration.current_tenant = -> { current }

      expect(tenant.contacts.to_a.size).to eq(1)
      expect { Contact.where(tenant_id: current + 1).to_a }
        .to raise_error(TenantLeaks::LeakError, /uses tenant_id #{current + 1}, but the current tenant is #{current}/)
    end
  end
end
