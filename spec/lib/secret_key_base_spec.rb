require "rails_helper"

# Sessions, remember me cookies, and Devise reset/unlock tokens are all derived
# from secret_key_base, so it must keep coming from STOCKAID_SECRET_KEY_BASE
# across Rails upgrades, or every user gets signed out and outstanding emailed
# links stop working.
RSpec.describe "secret_key_base" do
  it "comes from STOCKAID_SECRET_KEY_BASE" do
    expect(ENV.fetch("STOCKAID_SECRET_KEY_BASE")).to be_present
    expect(Rails.application.secret_key_base).to eq(ENV.fetch("STOCKAID_SECRET_KEY_BASE"))
  end

  it "is used for Devise tokens" do
    expect(Devise.secret_key).to eq(ENV.fetch("STOCKAID_SECRET_KEY_BASE"))
  end
end
