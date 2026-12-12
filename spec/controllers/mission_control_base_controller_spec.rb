require "rails_helper"

# The /jobs route already blocks anyone but super admins. This checks the
# second layer: every Mission Control controller inherits this permission
# check, so the dashboard stays closed even if the route constraint changes.
describe MissionControlBaseController, type: :controller do
  controller do
    def index
      head :ok
    end
  end

  it "is the base of Mission Control's controllers" do
    expect(MissionControl::Jobs::ApplicationController.superclass).to eq(described_class)
  end

  it "doesn't use Mission Control's own HTTP basic auth" do
    expect(MissionControl::Jobs.http_basic_auth_enabled).to be(false)
  end

  it "allows super admins" do
    signed_in_user :super_user
    get :index
    expect(response).to have_http_status(:ok)
  end

  it "blocks organization admins" do
    signed_in_user :acme_root
    expect { get :index }.to raise_error(PermissionError)
  end

  it "blocks organization members" do
    signed_in_user :acme_normal
    expect { get :index }.to raise_error(PermissionError)
  end
end
