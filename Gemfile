ruby "4.0.10"
source "https://rubygems.org"

gem "bootstrap-datepicker-rails"
gem "chartkick"
gem "csv"
gem "devise", "~> 5.0"
gem "google-api-client", "~> 0.9"
gem "local_time", "~> 3.0"
gem "mission_control-jobs", "~> 1.3"
gem "pg", "~> 1.1"
gem "rails", "~> 8.1.0"
gem "solid_queue", "~> 1.7"
gem "sprockets-rails"

# Only needed to compile stylesheets; config/application.rb loads it when that
# can happen, so deployed web and worker processes don't carry it in memory.
gem "dartsass-sprockets", require: false
gem "uglifier", ">= 1.3.0"

gem "bootsnap"
gem "jbuilder", "~> 2.0"
gem "turbolinks", "~> 5.2"
# bundle exec rake doc:rails generates the API under doc/api.
gem "active_model_serializers"
gem "awesome_print"
gem "netsuite", "~> 0.9"
gem "newrelic_rpm"
gem "paper_trail", "~> 17.0"
gem "rack-timeout"
gem "shakapacker", "10.3.2"
gem "spreadsheet", "~> 1.1", ">= 1.1.2"
gem "stateful_enum"

group :development, :test do
  gem "brakeman", require: false
  gem "bundler-audit", require: false
  gem "capybara"
  gem "dotenv"
  gem "pry-byebug"
  gem "pry-rails"
  gem "rails-controller-testing"
  gem "rspec-rails", "~> 8.0"
  gem "rubocop", require: false
  gem "sdoc", group: :doc
end

group :test do
  gem "climate_control", "~> 1.2"
  gem "fakefs", "~> 3.2", require: "fakefs/safe"
  gem "simplecov", require: false
end

group :development do
  # Call "byebug" anywhere in the code to stop execution and get a debugger console
  gem "byebug"

  # Access an IRB console on exception pages or by using <%= console %> in views
  gem "web-console"

  # Spring speeds up development by keeping your application running in the background. Read more: https://github.com/rails/spring
  gem "spring"

  gem "listen"
end

group :development, :staging, :review do
  gem "letter_opener_web"
end

group :production do
  gem "mailgun_rails"
end

group :production, :staging, :review do
  gem "puma"
  gem "rails_12factor"
end

# This gem needs to be last to ensure it can detect other gems in use
gem "rack-mini-profiler"
