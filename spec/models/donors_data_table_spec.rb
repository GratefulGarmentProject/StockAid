require "rails_helper"

RSpec.describe DonorsDataTable do
  let!(:alameda_donor) do
    donor("Zed Alameda Supply", county: :alameda, email: "zed@example.com", phones: ["(510) 555-0001", nil],
                                address: "1 Bay St, Oakland", created: "2026-01-05", external: [-3, "Organization"])
  end
  let!(:no_county_donor) do
    donor("alpha 50%_off Thrift", county: nil, email: nil, phones: [nil, "(408) 555-0002"],
                                  address: nil, created: "2025-12-31", external: [nil, nil])
  end
  let!(:santa_clara_donor) do
    donor("Mid Valley Church", county: :santa_clara, email: "mid@example.org", phones: [nil, nil],
                               address: "9 Elm St, San Jose", created: "2026-03-15", external: [4242, "Individual"])
  end

  # attributes: county, email, phones (cell and other), address, created and
  # external (id and type).
  def donor(name, **attributes)
    county, phones, external = attributes.values_at(:county, :phones, :external)
    Donor.create!(name: name, county: county && counties(county), email: attributes[:email],
                  primary_number: phones[0], secondary_number: phones[1],
                  external_id: external[0], external_type: external[1]).tap do |donor|
      donor.addresses.create!(address: attributes[:address]) if attributes[:address]
      donor.update_columns(created_at: Time.zone.parse(attributes[:created]))
    end
  end

  def table(params = {})
    donors = Donor.active.where(id: [alameda_donor, no_county_donor, santa_clara_donor].map(&:id))
    described_class.new(donors, ActionController::Parameters.new(params))
  end

  def sorted_by(column, dir)
    table({ order: { "0" => { column: column.to_s, dir: dir } } }).page
  end

  def searching(value)
    table({ search: { value: value } }).page
  end

  it "has the columns the donors table shows" do
    expect(table.columns).to eq(%i[county name email primary_number secondary_number address created_at
                                   external_id external_type actions])
  end

  describe "defaults" do
    it "sorts like the table did in the browser: county descending, with no county last" do
      expect(table.page).to eq([santa_clara_donor, alameda_donor, no_county_donor])
      expect([table.sort_column, table.sort_direction]).to eq([:county, "desc"])
      expect(table.records_total).to eq(3)
    end

    it "loads the county and addresses" do
      page = table.page
      expect(page.map { |donor| donor.county&.name }).to eq(["Santa Clara", "Alameda", nil])
      expect(page.map(&:primary_address)).to eq(["9 Elm St, San Jose", "1 Bay St, Oakland", nil])
      expect(page.all? { |donor| donor.association(:addresses).loaded? }).to be(true)
    end

    it "leaves out deleted donors when the relation does" do
      alameda_donor.soft_delete
      expect(table.page).to eq([santa_clara_donor, no_county_donor])
    end
  end

  describe "sorting" do
    it "sorts by name, ignoring case" do
      expect(sorted_by(1, "asc")).to eq([no_county_donor, santa_clara_donor, alameda_donor])
    end

    it "sorts by phone and address, with empty ones as the smallest" do
      expect(sorted_by(3, "asc")).to eq([santa_clara_donor, no_county_donor, alameda_donor])
      expect(sorted_by(5, "desc")).to eq([santa_clara_donor, alameda_donor, no_county_donor])
    end

    it "sorts by date created" do
      expect(sorted_by(6, "asc")).to eq([no_county_donor, alameda_donor, santa_clara_donor])
    end

    it "sorts External Ids numerically, with empty ones as the smallest" do
      expect(sorted_by(7, "asc")).to eq([no_county_donor, alameda_donor, santa_clara_donor])
    end

    it "doesn't sort by the Actions column" do
      expect(sorted_by(9, "asc")).to eq([santa_clara_donor, alameda_donor, no_county_donor])
    end
  end

  describe "searching" do
    it "matches the shown text, using full values where the table shortens them" do
      expect(searching("oakland")).to eq([alameda_donor])
      expect(searching("example")).to eq([santa_clara_donor, alameda_donor])
      expect(searching("555-0002")).to eq([no_county_donor])
      expect(searching("individual 3/15/2026")).to eq([santa_clara_donor])
      expect(searching("\"Export failed!\"")).to eq([alameda_donor])
    end

    it "treats % and _ as plain characters" do
      expect(searching("50%_off")).to eq([no_county_donor])
      expect(searching("50%off")).to be_empty
    end
  end

  describe "paging" do
    it "returns the requested slice and never everything" do
      expect(table({ start: "1", length: "10" }).page).to eq([alameda_donor, no_county_donor])
      expect(table({ length: "-1" }).length).to eq(50)
    end
  end
end
