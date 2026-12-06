require "rails_helper"

RSpec.describe "Turbolinks redirects", type: :request do
  let(:turbolinks_headers) { { "Turbolinks-Referrer" => "http://www.example.com/orders" } }

  it "tells the Turbolinks client where a redirected visit ended up" do
    sign_in users(:acme_root)

    get edit_order_path(orders(:open_order)), headers: turbolinks_headers
    expect(response).to redirect_to(orders_path)

    get orders_path, headers: turbolinks_headers
    expect(response).to have_http_status(:ok)
    expect(URI(response.headers["Turbolinks-Location"]).path).to eq(orders_path)
  end

  it "does not add the header to regular visits" do
    sign_in users(:root)
    get orders_path
    expect(response.headers["Turbolinks-Location"]).to be_nil
  end
end
