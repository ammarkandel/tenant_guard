# frozen_string_literal: true

require "open3"
require "rbconfig"
require "tmpdir"

RSpec.describe "TenantLeaks in a Rails app" do
  def boot(env, code)
    script = <<~RUBY
      require "logger"
      require "rails"
      require "active_record"
      require "tenant_leaks"
      class ExampleApp < Rails::Application
        config.eager_load = false
        config.root = Dir.pwd
        config.logger = Logger.new(nil)
      end
      ExampleApp.initialize!
      #{code}
    RUBY
    output, = Open3.capture2e({ "RAILS_ENV" => env }, RbConfig.ruby, "-I", File.expand_path("../../lib", __dir__), "-e", script,
                              chdir: Dir.mktmpdir)
    output.strip.lines.last.to_s
  end

  it "raises in test, logs in development and stays off in production" do
    modes = %w[test development production].map { |env| boot(env, "puts TenantLeaks.configuration.mode") }

    expect(modes).to eq(%w[raise log off])
  end

  it "generates an initializer" do
    code = <<~RUBY
      require "rails/generators"
      require "generators/tenant_leaks/install_generator"
      TenantLeaks::Generators::InstallGenerator.start(["--quiet"], destination_root: Dir.pwd)
      puts File.read("config/initializers/tenant_leaks.rb").include?("TenantLeaks.configure")
    RUBY

    expect(boot("test", code)).to eq("true")
  end
end
