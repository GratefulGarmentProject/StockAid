require "rails_helper"

RSpec.describe DonationsController, type: :request do
  let!(:user) { users(:root) }

  before do
    sign_in user
  end

  describe "#index" do
    it "renders ok" do
      get donations_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "#closed" do
    let(:closed_ids) { Donation.closed.order(id: :desc).pluck(:id) }

    def closed_json(params = {})
      get closed_donations_path(format: :json), params: params
      expect(response).to have_http_status(:ok)
      response.parsed_body
    end

    def closed_table
      Nokogiri::HTML(response.body).at_css("table.data-table")
    end

    # Parsed the same way as the page, so only the content is compared.
    def normalized_html(html)
      Nokogiri::HTML.fragment(html.strip).to_html
    end

    it "renders ok" do
      get closed_donations_path
      expect(response).to have_http_status(:ok)
    end

    it "renders the first page, matching the JSON, with what DataTables needs for later pages" do
      get closed_donations_path
      table = closed_table

      expect(table["data-server-side-url"]).to eq(closed_donations_path(format: :json))
      expect(JSON.parse(table["data-deferred-counts"])).to eq([closed_ids.size, closed_ids.size])
      expect(table["data-page-length"]).to eq("50")
      expect(JSON.parse(table["data-page-lengths"])).to eq([10, 25, 50, 100])
      expect(table["data-page-length-cookie"]).to eq("datatable-server-side-length")
      expect(table.css("thead th").map(&:text)).to include("Ext Id", "Journal Ext Id")

      rows = table.css("tbody tr")
      expect(rows.map { |row| row["data-href"] }).to eq(closed_ids.first(50).map { |id| donation_path(id) })

      json_rows = closed_json(length: "50")["data"]
      expect(rows.size).to eq(json_rows.size)
      rows.zip(json_rows).each do |row, json_row|
        expect(row["data-href"]).to eq(json_row["DT_RowAttr"]["data-href"])
        expect(row.css("td").map { |cell| normalized_html(cell.inner_html) })
          .to eq(json_row.except("DT_RowAttr").values.map { |cell| normalized_html(cell) })
      end
    end

    it "renders the first page at the saved page length, ignoring lengths the table doesn't offer" do
      cookies[DonationsDataTable::PAGE_LENGTH_COOKIE] = "10"
      get closed_donations_path
      expect(closed_table["data-page-length"]).to eq("10")
      expect(closed_table.css("tbody tr").size).to eq([closed_ids.size, 10].min)

      cookies[DonationsDataTable::PAGE_LENGTH_COOKIE] = "-1"
      get closed_donations_path
      expect(closed_table["data-page-length"]).to eq("50")
    end

    it "returns a page of closed donations in DataTables' format, newest first" do
      json = closed_json(draw: "3", start: "1", length: "10")

      expect(json["draw"]).to eq(3)
      expect(json["recordsTotal"]).to eq(closed_ids.size)
      expect(json["recordsFiltered"]).to eq(closed_ids.size)
      expect(json["data"].map { |row| row["DT_RowAttr"]["data-href"] }).to eq(closed_ids.drop(1).first(10).map { |id| donation_path(id) })
    end

    it "builds each row like the rendered table, including the Ext Id columns" do
      donation = donations(:fully_synced_donation)
      donation.update_columns(county_id: counties(:alameda).id)
      row = closed_json(search: { value: "\"already been synced\"" })["data"].sole

      expect(row["DT_RowAttr"]).to eq("data-href" => donation_path(donation))
      expect(row.except("DT_RowAttr").keys).to eq(%w[0 1 2 3 4 5 6 7 8])
      expect(row.values_at("0", "1", "2", "3", "4"))
        .to eq([donation.id.to_s, "Alameda", "Deanna Troi", donation.item_count.to_s, "$#{format('%.2f', donation.value)}"])
      expect(row["5"]).to include("4200001")
      expect(row["6"]).to include("4200002")
      expect(row["7"]).to eq(donation.formatted_donation_date)
      expect(row["8"]).to eq("This has already been synced to NetSuite")
    end

    it "shows the Fix button for a donation without a county, which a search for \"fix\" finds" do
      without_county = Donation.closed.where(county_id: nil).order(id: :desc).to_a
      donations(:fully_synced_donation).update_columns(county_id: counties(:alameda).id)
      rows = closed_json(search: { value: "fix" })["data"]

      expect(without_county).not_to be_empty
      expect(rows.map { |row| row["DT_RowAttr"]["data-href"] }).to eq((without_county - [donations(:fully_synced_donation)]).map { |d| donation_path(d) })
      expect(rows.first["1"]).to include(fix_county_donation_path(rows.first["0"]), 'value="Fix"')
    end

    it "responds normally to malformed DataTables parameters" do
      json = closed_json(search: "foo", draw: { x: "1" }, start: "99999999999999999999999", order: "abc")
      expect(json["draw"]).to eq(0)
      expect(json["data"]).to eq([])
    end

    it "never returns every donation, even when asked for all of them" do
      json = closed_json(length: "-1")
      expect(json["data"].size).to eq([closed_ids.size, DonationsDataTable::DEFAULT_PAGE_LENGTH].min)
    end

    context "as an org admin" do
      before { sign_in users(:acme_root) }

      it "is not allowed, for the page or the JSON" do
        expect { get closed_donations_path }.to raise_error(PermissionError)

        sign_in users(:acme_root)
        expect { get closed_donations_path(format: :json) }.to raise_error(PermissionError)
      end
    end
  end

  describe "#deleted" do
    it "renders ok" do
      get deleted_donations_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "#new" do
    it "renders ok" do
      get new_donation_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "#create" do
    let(:create_params) do
      {
        selected_donor: donors(:picard).id.to_s,
        donation: {
          date: Date.today.to_s,
          revenue_stream_id: revenue_streams(:active_revenue_stream).id,
          notes: "Test donation",
          donation_details: {
            item_id: [items(:small_flip_flops).id.to_s],
            quantity: ["2"]
          }
        }
      }
    end

    context "with save_and_continue" do
      it "redirects to edit page" do
        post donations_path, params: create_params.merge(button: "save_and_continue")
        expect(response).to have_http_status(:found)
        donation = Donation.order(:id).last
        expect(response).to redirect_to(edit_donation_path(donation))
      end
    end

    context "with default button" do
      it "redirects to donations index" do
        post donations_path, params: create_params
        expect(response).to have_http_status(:found)
        expect(response).to redirect_to(donations_path)
      end
    end
  end

  describe "#show" do
    it "renders ok" do
      get donation_path(donations(:picards_donation))
      expect(response).to have_http_status(:ok)
    end

    it "renders ok with allow_deleted param (soft deleted donation)" do
      donation = donations(:picards_donation)
      donation.soft_delete
      get donation_path(donation), params: { allow_deleted: "true" }
      expect(response).to have_http_status(:ok)
    end
  end

  describe "#edit" do
    it "renders ok" do
      get edit_donation_path(donations(:picards_donation))
      expect(response).to have_http_status(:ok)
    end
  end

  describe "#update" do
    let(:donation) { donations(:picards_donation) }
    let(:update_params) do
      {
        donation: { notes: "Updated note", date: donation.donation_date.to_s }
      }
    end

    context "with save_and_continue" do
      it "redirects to edit page" do
        patch donation_path(donation), params: update_params.merge(button: "save_and_continue")
        expect(response).to redirect_to(edit_donation_path(donation))
      end
    end

    context "with default button" do
      it "redirects to show page" do
        patch donation_path(donation), params: update_params
        expect(response).to redirect_to(donation_path(donation))
      end
    end
  end

  describe "#close" do
    let(:donation) { donations(:open_donation) }

    it "closes the donation and redirects" do
      post close_donation_path(donation)
      expect(response).to redirect_to(donations_path)
      expect(flash[:success]).to be_present
    end
  end

  describe "#destroy" do
    it "soft deletes the donation and redirects" do
      donation = donations(:picards_donation)
      delete donation_path(donation)
      expect(response).to redirect_to(donations_path)
    end
  end

  describe "#destroy_closed" do
    let(:donation) { donations(:unsynced_donation) }

    it "deletes a closed donation and redirects" do
      delete destroy_closed_donation_path(donation)
      expect(response).to redirect_to(closed_donations_path)
      expect(flash[:success]).to be_present
    end
  end

  describe "#restore" do
    let(:donation) { donations(:picards_donation) }

    before { donation.soft_delete }

    it "restores the donation and redirects" do
      patch restore_donation_path(donation)
      expect(response).to have_http_status(:found)
    end

    it "redirects to deleted donations when donation not found" do
      patch restore_donation_path(id: 999999)
      expect(response).to redirect_to(deleted_donations_path)
    end
  end

  describe "#sync" do
    let(:donation) { donations(:unsynced_donation) }

    before { donation.update_column(:donor_id, donors(:riker).id) }

    it "enqueues the export job and redirects" do
      expect do
        post sync_donation_path(donation)
      end.to have_enqueued_job(ExportDonationJob).with(donation.id)
      expect(response).to redirect_to(donation_path(donation))
    end
  end

  describe "#fix_county" do
    context "when the donation already has a county (even though different from donor)" do
      let(:donation) { donations(:donation_with_donor_with_different_county) }

      before do
        donation.update_column(:closed_at, Time.zone.now)
      end

      it "throws an error" do
        expect(donation.county).not_to eq(donation.donor.county)
        post "/donations/#{donation.id}/fix_county"
        expect(flash[:error]).to be_present

        donation.reload
        expect(donation.county).not_to eq(donation.donor.county)
      end
    end

    context "when the donation doesn't have a county but the donor does" do
      let(:donation) { donations(:donation_with_donor_with_county) }

      before do
        donation.update_column(:closed_at, Time.zone.now)
      end

      it "updates the county" do
        expect(donation.county).to be_blank
        post "/donations/#{donation.id}/fix_county"
        expect(flash[:error]).to be_blank

        donation.reload
        expect(donation.county).to eq(donation.donor.county)
      end
    end

    context "when the donation doesn't have a county but neither does the donor" do
      let(:donation) { donations(:trois_donation) }

      before do
        donation.update_column(:closed_at, Time.zone.now)
      end

      it "throws an error" do
        expect(donation.county).to be_blank
        expect(donation.donor.county).to be_blank
        post "/donations/#{donation.id}/fix_county"
        expect(flash[:error]).to be_present

        donation.reload
        expect(donation.county).to be_blank
      end
    end
  end

  describe "permission check" do
    before { sign_in users(:acme_normal) }

    it "raises PermissionError for non-admin users" do
      expect { get donations_path }.to raise_error(PermissionError)
    end
  end
end
