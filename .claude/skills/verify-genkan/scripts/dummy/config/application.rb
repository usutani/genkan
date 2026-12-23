require_relative "boot"
require "rails"
require "active_record/railtie"
require "action_controller/railtie"
require "propshaft"

module Dummy
  class Application < Rails::Application
    config.load_defaults 8.1
    config.eager_load = Rails.env.production?
    config.secret_key_base = ENV["SECRET_KEY_BASE"] || "dummy" * 16
    config.active_record.dump_schema_after_migration = false
    config.logger = Logger.new($stdout, level: :info)
    config.colorize_logging = false
  end
end
