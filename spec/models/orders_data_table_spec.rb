require "rails_helper"

RSpec.describe OrdersDataTable do
  let(:user) { users(:root) }
  let(:acme) { organizations(:acme).tap { |org| org.update_columns(name: "ACME", county: "Santa Clara") } }
  let(:foo) { organizations(:foo_inc).tap { |org| org.update_columns(name: "Foo Inc", county: "Alameda") } }
  let(:deleted_org) do
    organizations(:closed_order_org).tap do |org|
      org.update_columns(name: "Zed Closed Org", county: nil, deleted_at: 1.day.ago)
    end
  end

  let!(:acme_january) { closed_order(acme, "2026-01-05", external_id: 101, tracking: ["1Z999"]) }
  let!(:foo_march) { closed_order(foo, "2026-03-15", external_id: -3, journal_external_id: -4) }
  let!(:deleted_december) { closed_order(deleted_org, "2025-12-31", tracking: ["ABC123", "XYZ%9"]) }
  let!(:acme_february) { closed_order(acme, "2026-02-01", external_id: -1, journal_external_id: 7777) }

  def closed_order(organization, date, external_id: nil, journal_external_id: nil, tracking: [])
    Order.create!(organization: organization, user: user, order_date: Time.zone.parse(date), status: :closed,
                  external_id: external_id, journal_external_id: journal_external_id).tap do |order|
      tracking.each { |number| order.tracking_details.create!(tracking_number: number, shipping_carrier: 0) }
    end
  end

  def table(params = {}, show_external_ids: true)
    orders = Order.where(id: [acme_january, foo_march, deleted_december, acme_february].map(&:id))
    described_class.new(orders, ActionController::Parameters.new(params), show_external_ids: show_external_ids)
  end

  def sorted_by(column, dir, **)
    table({ order: { "0" => { column: column.to_s, dir: dir } } }, **).page
  end

  def searching(value, **)
    table({ search: { value: value } }, **).page
  end

  describe "columns" do
    it "includes the Ext Id columns only when they're shown" do
      expect(table.columns).to eq(%i[id county organization order_date status external_id journal_external_id tracking_numbers])
      expect(table(show_external_ids: false).columns).to eq(%i[id county organization order_date status tracking_numbers])
    end
  end

  describe "defaults" do
    it "returns every order, newest order number first" do
      expect(table.page).to eq([acme_february, deleted_december, foo_march, acme_january])
      expect(table.records_total).to eq(4)
      expect(table.records_filtered).to eq(4)
    end

    it "echoes draw as an integer" do
      expect(table({ draw: "7" }).draw).to eq(7)
    end

    it "loads organizations, including deleted ones, and tracking details" do
      page = table.page
      expect(page.map { |order| order.organization.name }).to eq(["ACME", "Zed Closed Org", "Foo Inc", "ACME"])
      expect(page.all? { |order| order.association(:tracking_details).loaded? }).to be(true)
    end
  end

  describe "a member's orders" do
    # A non-admin's orders come through their organizations, so the relation
    # already joins organizations.
    def member_table(params = {})
      orders = users(:acme_root).orders.where(id: [acme_january, foo_march, acme_february].map(&:id))
      described_class.new(orders, ActionController::Parameters.new(params), show_external_ids: false)
    end

    it "sorts, searches and pages only that member's orders" do
      expect(member_table.page).to eq([acme_february, acme_january])
      expect(member_table.records_total).to eq(2)

      sorted = member_table({ order: { "0" => { column: "2", dir: "asc" } }, search: { value: "acme 2026" } })
      expect(sorted.page).to eq([acme_february, acme_january])
      expect(sorted.records_filtered).to eq(2)
      expect(member_table({ search: { value: "foo" } }).page).to be_empty
    end
  end

  describe "sorting" do
    it "sorts by order number" do
      expect(sorted_by(0, "asc")).to eq([acme_january, foo_march, deleted_december, acme_february])
      expect(sorted_by(0, "desc")).to eq([acme_february, deleted_december, foo_march, acme_january])
    end

    it "sorts by county, with no county first, then by newest order number" do
      expect(sorted_by(1, "asc")).to eq([deleted_december, foo_march, acme_february, acme_january])
      expect(sorted_by(1, "desc")).to eq([acme_february, acme_january, foo_march, deleted_december])
    end

    it "sorts by organization name, ignoring case" do
      acme.update_columns(name: "acme")
      expect(sorted_by(2, "asc")).to eq([acme_february, acme_january, foo_march, deleted_december])
    end

    it "sorts by order date" do
      expect(sorted_by(3, "asc")).to eq([deleted_december, acme_january, acme_february, foo_march])
      expect(sorted_by(3, "desc")).to eq([foo_march, acme_february, acme_january, deleted_december])
    end

    it "sorts Ext Ids numerically, with empty ones as the smallest" do
      expect(sorted_by(5, "asc")).to eq([deleted_december, foo_march, acme_february, acme_january])
      expect(sorted_by(5, "desc")).to eq([acme_january, acme_february, foo_march, deleted_december])
      expect(sorted_by(6, "asc")).to eq([deleted_december, acme_january, foo_march, acme_february])
    end

    it "sorts by tracking numbers as text" do
      expect(sorted_by(7, "asc")).to eq([acme_january, deleted_december, acme_february, foo_march])
    end

    it "uses the shown columns' positions when Ext Ids are hidden" do
      expect(sorted_by(5, "asc", show_external_ids: false)).to eq([acme_january, deleted_december, acme_february, foo_march])
    end

    it "accepts DataTables' order parameter as an array" do
      expect(table({ order: [{ column: "3", dir: "asc" }] }).page.first).to eq(deleted_december)
    end

    it "falls back to newest order number for unknown columns or directions" do
      newest_first = [acme_february, deleted_december, foo_march, acme_january]
      expect(sorted_by(99, "asc")).to eq(newest_first)
      expect(sorted_by("abc", "asc")).to eq(newest_first)
      expect(sorted_by(3, "sideways")).to eq(sorted_by(3, "desc"))
    end
  end

  describe "searching" do
    it "matches any column, ignoring case" do
      expect(searching("aCmE")).to eq([acme_february, acme_january])
      expect(searching("alameda")).to eq([foo_march])
      expect(searching("3/15/2026")).to eq([foo_march])
      expect(searching(deleted_december.id.to_s)).to include(deleted_december)
      expect(searching("abc123")).to eq([deleted_december])
    end

    it "requires every word, in any column" do
      expect(searching("santa clara")).to eq([acme_february, acme_january])
      expect(searching("acme 1/5/2026")).to eq([acme_january])
      expect(searching("acme alameda")).to be_empty
    end

    it "treats a quoted phrase as one word" do
      expect(searching('"santa clara"')).to eq([acme_february, acme_january])
      expect(searching('"clara santa"')).to be_empty
    end

    it "matches the text shown for orders without tracking and for status" do
      expect(searching("no shipment")).to eq([acme_february, foo_march])
      expect(searching("closed")).to eq([acme_february, deleted_december, foo_march, acme_january])
    end

    it "matches the Ext Id text, only when those columns are shown" do
      expect(searching("export failed")).to eq([foo_march])
      expect(searching("n/a")).to eq([foo_march])
      expect(searching("export queued")).to eq([acme_february])
      expect(searching("7777")).to eq([acme_february])
      expect(searching("export failed", show_external_ids: false)).to be_empty
    end

    it "finds orders of deleted organizations" do
      expect(searching("zed")).to eq([deleted_december])
    end

    it "treats % and _ as plain characters" do
      expect(searching("%")).to eq([deleted_december])
      expect(searching("xyz%9")).to eq([deleted_december])
      expect(searching("_")).to be_empty
    end

    it "ignores blank searches" do
      expect(searching("   ").size).to eq(4)
    end

    it "counts the matches separately from the total" do
      searched = table({ search: { value: "acme" } })
      expect(searched.records_filtered).to eq(2)
      expect(searched.records_total).to eq(4)
    end
  end

  describe "untrusted parameters" do
    it "ignores parameters with the wrong shape instead of raising" do
      malformed = table({ search: "acme", draw: { x: "1" }, start: { x: "1" }, length: { x: "1" }, order: "abc" })

      expect(malformed.search_terms).to be_empty
      expect(malformed.draw).to eq(0)
      expect(malformed.start).to eq(0)
      expect(malformed.length).to eq(50)
      expect(malformed.page).to eq([acme_february, deleted_december, foo_march, acme_january])
    end

    it "returns an empty page for a start past the end, even one too big for the database" do
      expect(table({ start: "99999999999999999999999" }).page).to eq([])
      expect(table({ start: "4" }).page).to eq([])
    end

    it "uses at most MAX_SEARCH_TERMS distinct search terms, so a long search can't make a huge query" do
      matching = %w[a c m e ac cm me acm cme acme]
      search = table({ search: { value: (matching + matching + ["zzz-no-match"]).join(" ") } })

      expect(described_class::MAX_SEARCH_TERMS).to eq(10)
      expect(search.search_terms).to eq(matching)
      expect(search.page).to eq([acme_february, acme_january])
    end

    it "treats SQL in the search, sort column and direction as plain values" do
      expect(searching("'); DROP TABLE orders; --")).to be_empty
      expect(table({ order: { "0" => { column: "1; DROP TABLE orders", dir: "asc" } } }).sort_column).to eq(:id)
      expect(table({ order: { "0" => { column: "2", dir: "asc; DROP TABLE orders" } } }).sort_direction).to eq("desc")
      expect(Order.count).to be >= 4
    end
  end

  describe "paging" do
    it "returns the requested slice" do
      expect(table({ start: "1", length: "10" }).page).to eq([deleted_december, foo_march, acme_january])
    end

    it "never returns every row: a length of -1 (DataTables' \"All\") uses the default" do
      expect(table({ length: "-1" }).length).to eq(50)
    end

    it "only allows the offered lengths, falling back to the default" do
      expect(described_class::PAGE_LENGTHS.map { |length| table({ length: length.to_s }).length }).to eq([10, 25, 50, 100])
      expect(table({ length: "1000" }).length).to eq(50)
      expect(table({ length: "37" }).length).to eq(50)
      expect(table({ length: "0" }).length).to eq(50)
      expect(table({ length: "abc" }).length).to eq(50)
      expect(table.length).to eq(50)
    end

    it "checks a saved page length the same way" do
      expect(described_class.page_length("25")).to eq(25)
      expect(described_class.page_length("-1")).to eq(50)
      expect(described_class.page_length(nil)).to eq(50)
    end

    it "treats a negative start as the first row" do
      expect(table({ start: "-5", length: "10" }).page).to eq([acme_february, deleted_december, foo_march, acme_january])
    end
  end
end
