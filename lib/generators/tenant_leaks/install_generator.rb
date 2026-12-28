# frozen_string_literal: true

require "rails/generators/base"

module TenantLeaks
  module Generators
    # rails generate tenant_leaks:install
    class InstallGenerator < Rails::Generators::Base
      source_root File.expand_path("templates", __dir__)
      desc "Creates config/initializers/tenant_leaks.rb"

      def create_initializer
        copy_file "initializer.rb", "config/initializers/tenant_leaks.rb"
      end
    end
  end
end
