require "rails_helper"

RSpec.describe PurchasesDataTable do
  let!(:zeta_january) { closed_purchase("Zeta Supply", "PO-100", "2026-01-05", external_ids: [101, nil]) }
  let!(:guinan_december) { closed_purchase("Guinan's Adventures", nil, "2025-12-31", external_ids: [-3, -4]) }
  let!(:alpha_march) { closed_purchase("alpha 50%_off Goods", "po-7", "2026-03-15", external_ids: [nil, 7777]) }

  def closed_purchase(vendor_name, po_number, date, external_ids:)
    vendor = Vendor.find_or_create_by!(name: vendor_name)
    Purchase.create!(user: users(:root), vendor: vendor, vendor_po_number: po_number,
                     purchase_date: Date.parse(date)).tap do |purchase|
      purchase.update_columns(status: Purchase.statuses[:closed], external_id: external_ids[0],
                              variance_external_id: external_ids[1])
    end
  end

  def table(params = {}, show_external_ids: true)
    purchases = Purchase.closed.where(id: [zeta_january, guinan_december, alpha_march].map(&:id))
    described_class.new(purchases, ActionController::Parameters.new(params), show_external_ids: show_external_ids)
  end

  def sorted_by(column, dir, **)
    table({ order: { "0" => { column: column.to_s, dir: dir } } }, **).page
  end

  def searching(value, **)
    table({ search: { value: value } }, **).page
  end

  it "includes the External Id columns only when they're shown" do
    expect(table.columns).to eq(%i[id vendor_po_number vendor purchase_date status external_id variance_external_id])
    expect(table(show_external_ids: false).columns).to eq(%i[id vendor_po_number vendor purchase_date status])
  end

  describe "defaults" do
    it "returns every purchase, newest purchase id first, with vendors loaded" do
      expect(table.page).to eq([alpha_march, guinan_december, zeta_january])
      expect(table.page.all? { |purchase| purchase.association(:vendor).loaded? }).to be(true)
      expect(table.records_total).to eq(3)
    end
  end

  describe "sorting" do
    it "sorts by PO number as text, with no PO number first" do
      expect(sorted_by(1, "asc")).to eq([guinan_december, zeta_january, alpha_march])
    end

    it "sorts by vendor name, ignoring case" do
      expect(sorted_by(2, "asc")).to eq([alpha_march, guinan_december, zeta_january])
    end

    it "sorts by purchase date" do
      expect(sorted_by(3, "desc")).to eq([alpha_march, zeta_january, guinan_december])
    end

    it "sorts External Ids numerically, with empty ones as the smallest" do
      expect(sorted_by(5, "asc")).to eq([alpha_march, guinan_december, zeta_january])
      expect(sorted_by(6, "desc")).to eq([alpha_march, guinan_december, zeta_january])
    end
  end

  describe "searching" do
    it "matches the shown text" do
      expect(searching("po-100")).to eq([zeta_january])
      expect(searching("guinan 12/31/2025")).to eq([guinan_december])
      expect(searching("closed")).to eq([alpha_march, guinan_december, zeta_january])
    end

    it "matches the External Id text, only when those columns are shown" do
      expect(searching("\"Export failed!\"")).to eq([guinan_december])
      expect(searching("7777")).to eq([alpha_march])
      expect(searching("7777", show_external_ids: false)).to be_empty
    end

    it "treats % and _ as plain characters" do
      expect(searching("50%_off")).to eq([alpha_march])
      expect(searching("50%off")).to be_empty
    end
  end

  describe "paging" do
    it "returns the requested slice and never everything" do
      expect(table({ start: "1", length: "10" }).page).to eq([guinan_december, zeta_january])
      expect(table({ length: "-1" }).length).to eq(50)
    end
  end
end
