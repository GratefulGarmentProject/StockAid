require_relative "boot"

require "rails"
# Pick the frameworks you want:
require "active_model/railtie"
require "active_job/railtie"
require "active_record/railtie"
# require "active_storage/engine"
require "action_controller/railtie"
require "action_mailer/railtie"
# require "action_mailbox/engine"
# require "action_text/engine"
require "action_view/railtie"
# require "action_cable/engine"
require "sprockets/railtie"
# require "rails/test_unit/railtie"

# Require the gems listed in Gemfile, including any gems
# you've limited to :test, :development, or :production.
Bundler.require(*Rails.groups)

# dartsass-sprockets (with the Dart Sass compiler it loads, about 20 MB per
# process) only compiles stylesheets. Production, staging and review serve
# precompiled assets, so there it's only loaded while running assets:* tasks.
compiling_assets = defined?(Rake) && Rake.application.top_level_tasks.any? { |task| task.start_with?("assets:") }
require "dartsass-sprockets" if Rails.env.local? || compiling_assets

if !Rails.env.production? && !Rails.env.staging? && !Rails.env.review? && File.exist?("./.ruby-env")
  File.readlines("./.ruby-env").each do |line|
    line = line.strip
    next if line.empty?
    key, value = line.split("=", 2)
    ENV[key] = value
  end
end

module StockAid
  class Application < Rails::Application
    # Initialize configuration defaults for originally generated Rails version.
    config.load_defaults 5.0
    config.autoloader = :zeitwerk
    config.active_support.cache_format_version = 7.1

    # Sessions, remember me cookies, and Devise tokens all derive from this, so
    # changing it signs everyone out. See lib/environment_setup.rb.
    config.secret_key_base = ENV["STOCKAID_SECRET_KEY_BASE"] if ENV["STOCKAID_SECRET_KEY_BASE"].present?

    # PaperTrail stores item versions as YAML and reads them with
    # YAML.safe_load, so every class that appears in stored versions must be
    # permitted here or reading that version will raise.
    config.active_record.yaml_column_permitted_classes = [
      ActiveSupport::HashWithIndifferentAccess,
      ActiveSupport::TimeWithZone,
      ActiveSupport::TimeZone,
      BigDecimal,
      Date,
      Symbol,
      Time
    ]

    require "percentage_display"
    require "down_for_maintenance"
    config.middleware.unshift DownForMaintenance

    # Mission Control Jobs, the Rails dashboard for background jobs, is mounted
    # at /jobs (see config/routes.rb).
    # - It always shows Solid Queue, even where jobs run another way (development
    #   and tests use the async adapter), so it works the same everywhere.
    # - It runs through MissionControlBaseController, which needs a signed-in
    #   super admin, instead of its own HTTP basic auth.
    # - "Back to main app" returns to the Setup & Testing page that links to it.
    config.mission_control.jobs.adapters = Set[:solid_queue]
    config.mission_control.jobs.base_controller_class = "MissionControlBaseController"
    config.mission_control.jobs.http_basic_auth_enabled = false
    config.mission_control.jobs.back_to_main_app_path = "/setup"

    # Configuration for the application, engines, and railties goes here.
    #
    # These settings can be overridden in specific environments using the files
    # in config/environments, which are processed later.
    #
    # config.time_zone = "Central Time (US & Canada)"
    # config.eager_load_paths << Rails.root.join("extras")

    config.before_initialize do
      require "environment_setup"
      EnvironmentSetup.check_setup
    end

    overrides = Rails.root.join("app/overrides")
    Rails.autoloaders.main.ignore(overrides)

    config.to_prepare do
      Dir.glob(overrides.join("**/*_override.rb")).each do |override|
        load override
      end
    end
  end
end
