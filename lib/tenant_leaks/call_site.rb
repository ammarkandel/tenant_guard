# frozen_string_literal: true

require "rbconfig"

module TenantLeaks
  # Finds the line of app code behind a query, and whether ActiveRecord ran
  # it to load an association.
  class CallSite
    LIBRARY      = %r{/gems/|\A<internal:|\A#{Regexp.escape(RbConfig::CONFIG['rubylibdir'])}/}
    OWN_CODE     = "#{File.expand_path('..', __dir__)}/".freeze
    ASSOCIATIONS = "/active_record/associations/"
    PERSISTENCE  = "/active_record/persistence.rb"

    def self.current
      new(caller_locations(2))
    end

    def initialize(frames)
      @library, app = frames.partition.with_index { |_frame, index| index < first_app_frame(frames) }
      @app = app.first
    end

    def to_s
      return "" unless @app

      "#{@app.path.delete_prefix("#{Dir.pwd}/")}:#{@app.lineno}"
    end

    # contact.messages and includes(:messages) filter by contact_id only, and
    # that contact came from a query that was checked.
    def association?
      @library.any? { |frame| frame.path.include?(ASSOCIATIONS) }
    end

    # record.reload reads the row of a record that is already loaded.
    def reload?
      @library.any? { |frame| frame.path.end_with?(PERSISTENCE) && frame.base_label == "reload" }
    end

    private

    def first_app_frame(frames)
      @first_app_frame ||= frames.index { |frame| !library?(frame.path.to_s) } || frames.size
    end

    def library?(path)
      path.match?(LIBRARY) || path.start_with?(OWN_CODE)
    end
  end
end
