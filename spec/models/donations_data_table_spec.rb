require "rails_helper"

RSpec.describe DonationsDataTable do
  let(:user) { users(:root) }
  let(:long_name) { "Starfleet Academy Alumni Association of San Francisco Bay" }
  let(:academy) { Donor.create!(name: long_name, county: counties(:alameda)) }

  let!(:picard_january) do
    closed_donation(donors(:picard), "2026-01-05", details: [[3, "10.00"]], notes: "Earl Grey", external_ids: [101, nil])
  end
  let!(:academy_march) do
    closed_donation(academy, "2026-03-15", details: [[1, "1250.50"]], external_ids: [-3, -4])
  end
  let!(:troi_december) do
    closed_donation(donors(:troi), "2025-12-31", details: [[2, "5.00"], [5, "1.00"]], notes: "50%_off sale")
  end
  let!(:picard_february) do
    closed_donation(donors(:picard), "2026-02-01", details: [], notes: nil, external_ids: [-1, 7777])
  end

  def closed_donation(donor, date, details:, notes: "", external_ids: [nil, nil])
    donation = Donation.create!(donor: donor, user: user, revenue_stream: revenue_streams(:active_revenue_stream),
                                donation_date: Time.zone.parse(date), notes: notes)
    details.each do |quantity, value|
      donation.donation_details.create!(item: items(:small_flip_flops), quantity: quantity, value: value)
    end
    donation.update_columns(closed_at: Time.zone.now, external_id: external_ids[0], journal_external_id: external_ids[1])
    donation
  end

  def table(params = {}, show_external_ids: true)
    donations = Donation.closed.where(id: [picard_january, academy_march, troi_december, picard_february].map(&:id))
    described_class.new(donations, ActionController::Parameters.new(params), show_external_ids: show_external_ids)
  end

  def sorted_by(column, dir, **)
    table({ order: { "0" => { column: column.to_s, dir: dir } } }, **).page
  end

  def searching(value, **)
    table({ search: { value: value } }, **).page
  end

  describe "columns" do
    it "includes the Ext Id columns only when they're shown" do
      expect(table.columns).to eq(%i[id county donor item_count value external_id journal_external_id donation_date notes])
      expect(table(show_external_ids: false).columns).to eq(%i[id county donor item_count value donation_date notes])
    end
  end

  describe "defaults" do
    it "returns every donation, newest donation number first" do
      expect(table.page).to eq([picard_february, troi_december, academy_march, picard_january])
      expect(table.records_total).to eq(4)
      expect(table.records_filtered).to eq(4)
    end

    it "loads what the table shows" do
      page = table.page
      expect(page.map { |donation| donation.county&.name }).to eq(["Santa Clara", nil, "Alameda", "Santa Clara"])
      expect(page.all? { |donation| donation.association(:donor).loaded? }).to be(true)
      expect(page.all? { |donation| donation.association(:donation_details).loaded? }).to be(true)
    end

    it "shares the page lengths and cookie with the other server-side tables" do
      expect(described_class::PAGE_LENGTHS).to eq([10, 25, 50, 100])
      expect(described_class::PAGE_LENGTH_COOKIE).to eq(OrdersDataTable::PAGE_LENGTH_COOKIE)
      expect(table({ length: "-1" }).length).to eq(50)
    end
  end

  describe "sorting" do
    it "sorts by donation number" do
      expect(sorted_by(0, "asc")).to eq([picard_january, academy_march, troi_december, picard_february])
    end

    it "sorts by county, with no county first, then by newest donation number" do
      expect(sorted_by(1, "asc")).to eq([troi_december, academy_march, picard_february, picard_january])
    end

    it "sorts by donor name, ignoring case" do
      academy.update_columns(name: "aardvark Academy")
      expect(sorted_by(2, "asc")).to eq([academy_march, troi_december, picard_february, picard_january])
    end

    it "sorts by item count and by value as numbers" do
      expect(sorted_by(3, "desc")).to eq([troi_december, picard_january, academy_march, picard_february])
      expect(sorted_by(4, "asc")).to eq([picard_february, troi_december, picard_january, academy_march])
    end

    it "sorts Ext Ids numerically, with empty ones as the smallest" do
      expect(sorted_by(5, "asc")).to eq([troi_december, academy_march, picard_february, picard_january])
      expect(sorted_by(6, "desc")).to eq([picard_february, academy_march, troi_december, picard_january])
    end

    it "sorts by donation date" do
      expect(sorted_by(7, "asc")).to eq([troi_december, picard_january, picard_february, academy_march])
    end

    it "uses the shown columns' positions when Ext Ids are hidden" do
      expect(sorted_by(5, "asc", show_external_ids: false)).to eq([troi_december, picard_january, picard_february, academy_march])
    end

    it "falls back to newest donation number for unknown columns" do
      expect(sorted_by(99, "asc")).to eq([picard_february, troi_december, academy_march, picard_january])
    end
  end

  describe "searching" do
    it "matches any column, ignoring case" do
      expect(searching("earl grey")).to eq([picard_january])
      expect(searching("alameda")).to eq([academy_march])
      expect(searching("1/5/2026")).to eq([picard_january])
    end

    it "matches the item count and the value as shown" do
      expect(searching("$1,250.50")).to eq([academy_march])
      expect(searching("$0.00")).to eq([picard_february])
    end

    it "matches the full donor name and notes, even where the table truncates them" do
      expect(searching("Bay")).to eq([academy_march])
    end

    it "matches \"Fix\", which the table shows for a donation without a county" do
      expect(searching("fix")).to eq([troi_december])
    end

    it "matches the Ext Id text, only when those columns are shown" do
      expect(searching("\"Export failed!\"")).to eq([academy_march])
      expect(searching("7777")).to eq([picard_february])
      expect(searching("7777", show_external_ids: false)).to be_empty
    end

    it "requires every word, and treats % and _ as plain characters" do
      expect(searching("troi 50%_off")).to eq([troi_december])
      expect(searching("troi 50%off")).to be_empty
    end

    it "counts the matches separately from the total" do
      search = table({ search: { value: "picard" } })
      expect(search.records_filtered).to eq(2)
      expect(search.records_total).to eq(4)
    end
  end

  describe "untrusted parameters" do
    it "ignores parameters with the wrong shape instead of raising" do
      malformed = table({ search: "picard", draw: { x: "1" }, start: { x: "1" }, length: { x: "1" }, order: "abc" })

      expect(malformed.draw).to eq(0)
      expect(malformed.page).to eq([picard_february, troi_december, academy_march, picard_january])
    end

    it "treats SQL in the search as a plain value" do
      expect(searching("'); DROP TABLE donations; --")).to be_empty
      expect(Donation.count).to be >= 4
    end
  end

  describe "paging" do
    it "returns the requested slice" do
      expect(table({ start: "1", length: "10" }).page).to eq([troi_december, academy_march, picard_january])
      expect(table({ start: "4" }).page).to eq([])
    end
  end
end
