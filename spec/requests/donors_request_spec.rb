require "rails_helper"

RSpec.describe DonorsController, type: :request do
  let(:super_admin) { users(:root) }

  before { sign_in super_admin }

  describe "#index" do
    let(:active_donors) { Donor.active }

    def donors_json(params = {})
      get donors_path(format: :json), params: params
      expect(response).to have_http_status(:ok)
      response.parsed_body
    end

    def donors_table
      Nokogiri::HTML(response.body).at_css("table.data-table")
    end

    def normalized_html(html)
      Nokogiri::HTML.fragment(html.strip).to_html
    end

    it "renders ok" do
      get donors_path
      expect(response).to have_http_status(:ok)
    end

    it "renders the first page, matching the JSON, with what DataTables needs for later pages" do
      donors(:picard).addresses.create!(address: "1 Starfleet Way, San Francisco")
      get donors_path
      table = donors_table

      expect(table["data-server-side-url"]).to eq(donors_path(format: :json))
      expect(JSON.parse(table["data-deferred-counts"])).to eq([active_donors.count, active_donors.count])
      expect(table["data-page-length"]).to eq("50")
      expect(JSON.parse(table["data-page-lengths"])).to eq([10, 25, 50, 100])
      expect(table["data-page-length-cookie"]).to eq("datatable-server-side-length")
      expect(table.css("thead th").last["data-orderable"]).to eq("false")

      rows = table.css("tbody tr")
      json_rows = donors_json(length: "50")["data"]
      expect(rows.size).to eq(active_donors.count)
      expect(rows.size).to eq(json_rows.size)
      rows.zip(json_rows).each do |row, json_row|
        expect(row["class"]).to eq(json_row["DT_RowClass"])
        expect(row["data-href"]).to eq(json_row["DT_RowAttr"]["data-href"])
        expect(row["data-donor-id"]).to eq(json_row["DT_RowAttr"]["data-donor-id"].to_s)
        expect(row.css("td").map { |cell| normalized_html(cell.inner_html) })
          .to eq(json_row.except("DT_RowClass", "DT_RowAttr").values.map { |cell| normalized_html(cell) })
      end
    end

    it "returns a page in DataTables' format, with long values shortened and in full on hover" do
      donor = donors(:picard)
      donor.update_columns(name: "Jean-Luc Picard of the USS Enterprise NCC-1701-D")
      donor.addresses.create!(address: "1 Starfleet Way, San Francisco")
      json = donors_json(draw: "4", search: { value: "\"USS Enterprise\"" })

      expect(json["draw"]).to eq(4)
      expect(json["recordsTotal"]).to eq(active_donors.count)
      expect(json["recordsFiltered"]).to eq(1)
      row = json["data"].sole
      expect(row["DT_RowAttr"]).to eq("data-donor-id" => donor.id, "data-href" => edit_donor_path(donor))
      expect(row["0"]).to eq("Santa Clara")
      expect(Nokogiri::HTML.fragment(row["1"]).at_css("span")["title"]).to eq(donor.name)
      expect(Nokogiri::HTML.fragment(row["1"]).text).to eq("Jean-Luc Picard of the...")
      expect(Nokogiri::HTML.fragment(row["5"]).at_css("span")["title"]).to eq("1 Starfleet Way, San Francisco")
      expect(row["9"]).to include(donor_path(donor), 'data-method="delete"')
    end

    it "leaves out deleted donors" do
      donors(:picard).soft_delete
      json = donors_json(search: { value: "picard" })
      expect(json["recordsFiltered"]).to eq(0)
    end

    it "responds normally to malformed DataTables parameters and never returns everything" do
      json = donors_json(search: "foo", draw: { x: "1" }, start: "99999999999999999999999", order: "abc")
      expect(json["draw"]).to eq(0)
      expect(json["data"]).to eq([])
      expect(donors_json(length: "-1")["data"].size).to eq([active_donors.count, 50].min)
    end

    context "as an org admin" do
      before { sign_in users(:acme_root) }

      it "is not allowed, for the page or the JSON" do
        expect { get donors_path }.to raise_error(PermissionError)

        sign_in users(:acme_root)
        expect { get donors_path(format: :json) }.to raise_error(PermissionError)
      end
    end
  end

  describe "#new" do
    it "renders ok" do
      get new_donor_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "#edit" do
    it "renders ok" do
      get edit_donor_path(donors(:picard))
      expect(response).to have_http_status(:ok)
    end
  end

  describe "#create" do
    it "creates a donor and redirects" do
      post donors_path, params: {
        donor: {
          name: "Test Donor",
          external_type: "Individual",
          primary_number: "(408) 555-9999",
          addresses_attributes: { "0" => { address: "" } }
        }
      }
      expect(response).to redirect_to(donors_path)
      expect(Donor.find_by(name: "Test Donor")).to be_present
    end

    it "re-renders new when name is a duplicate" do
      post donors_path, params: {
        donor: {
          name: donors(:picard).name,
          external_type: "Individual",
          primary_number: "(408) 555-1111",
          addresses_attributes: { "0" => { address: "" } }
        }
      }
      expect(response).to have_http_status(:ok)
    end
  end

  describe "#update" do
    let(:donor) { donors(:picard) }

    it "updates and redirects" do
      patch donor_path(donor), params: {
        donor: {
          name: "Captain Picard Updated",
          addresses_attributes: { "0" => { address: "" } }
        }
      }
      expect(response).to redirect_to(donors_path)
      expect(donor.reload.name).to eq("Captain Picard Updated")
    end
  end

  describe "#destroy" do
    context "a donor with donations" do
      it "raises an error (DeletionError) and redirects with flash" do
        delete donor_path(donors(:picard))
        expect(response).to redirect_to(donors_path)
      end
    end

    context "a donor with no donations" do
      let(:donor) { Donor.create!(name: "No Donations Donor", external_type: "Individual", primary_number: "(408) 555-0001") }

      it "deletes the donor and redirects" do
        delete donor_path(donor)
        expect(response).to redirect_to(donors_path)
        expect(flash[:success]).to be_present
      end
    end
  end

  describe "#deleted" do
    it "renders ok" do
      get deleted_donors_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "#restore" do
    let(:donor) { Donor.create!(name: "Restore Donor", external_type: "Individual", primary_number: "(408) 555-0002") }

    before { donor.soft_delete }

    it "restores and redirects" do
      patch restore_donor_path(donor)
      expect(response).to have_http_status(:found)
    end
  end

  describe "#export" do
    it "returns CSV" do
      get export_donors_path
      expect(response).to have_http_status(:ok)
      expect(response.content_type).to include("text/csv")
    end
  end

  describe "#netsuite_import" do
    it "imports donor and redirects to edit" do
      allow_any_instance_of(NetSuiteIntegration::DonorImporter).to receive(:import).and_return(donors(:picard))
      post netsuite_import_donors_path, params: { external_id: "456" }
      expect(response).to redirect_to(edit_donor_path(donors(:picard)))
    end

    it "renders new with error when import fails" do
      allow_any_instance_of(NetSuiteIntegration::DonorImporter).to receive(:import)
        .and_raise(ActiveRecord::RecordInvalid.new(Donor.new))
      post netsuite_import_donors_path, params: { external_id: "456" }
      expect(response).to have_http_status(:ok)
    end
  end

  describe "permission check" do
    before { sign_in users(:acme_normal) }

    it "raises PermissionError for non-admin users" do
      expect { get donors_path }.to raise_error(PermissionError)
    end
  end
end
