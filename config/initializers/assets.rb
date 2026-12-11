# Be sure to restart your server when you modify this file.

# Version of your assets, change this if you want to expire all your assets.
Rails.application.config.assets.version = "1.0"

# Add additional assets to the asset load path.
# Rails.application.config.assets.paths << Emoji.images_path
# Add node_modules folder to the asset load path.
Rails.application.config.assets.paths << Rails.root.join("node_modules")

# Precompile additional assets.
# application.js, application.css, and all non-JS/CSS in the app/assets
# folder are already added.
# Rails.application.config.assets.precompile += %w( admin.js admin.css )

# Bootstrap 5.3's Sass still uses @import and older Sass functions, which
# Dart Sass reports as deprecated. Don't report deprecations from packages,
# and allow @import, which Bootstrap 5.3 requires for customizing it.
# Sass is only loaded where stylesheets are compiled (see config/application.rb).
if defined?(SassC::Rails)
  Rails.application.config.sass.quiet_deps = true
  Rails.application.config.sass.silence_deprecations = ["import"]
end
