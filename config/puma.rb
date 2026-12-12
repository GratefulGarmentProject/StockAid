# This file is copied from Heroku's recommendations at
# https://devcenter.heroku.com/articles/deploying-rails-applications-with-the-puma-web-server
# with some small changes

workers Integer(ENV["WEB_CONCURRENCY"] || 2)
threads_count = Integer(ENV["RAILS_MAX_THREADS"] || 5)
threads threads_count, threads_count

preload_app!

rackup      DefaultRackup if defined?(DefaultRackup)
# Puma 8 binds to "::" by default when IPv6 is available; keep IPv4.
port        ENV["PORT"] || 3000, "0.0.0.0"
environment ENV["RACK_ENV"] || "development"

before_worker_boot do
  ActiveRecord::Base.establish_connection
end

# Allow puma to be restarted by `rails restart` command.
plugin :tmp_restart

# Run Solid Queue inside Puma instead of the Procfile's separate worker process:
# - In development, always, so `bin/rails server` also runs background jobs.
# - Elsewhere, only when SOLID_QUEUE_IN_PUMA is set. Only set it if the worker
#   is scaled to 0, and only if the web dyno has memory to spare.
development = (ENV["RAILS_ENV"] || ENV["RACK_ENV"] || "development") == "development"
plugin :solid_queue if development || ENV["SOLID_QUEUE_IN_PUMA"]
