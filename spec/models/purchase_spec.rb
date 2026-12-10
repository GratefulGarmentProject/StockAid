require "rails_helper"

RSpec.describe Purchase do
  let(:received) { purchases(:received_purchase) }

  describe ".for_vendor" do
    it "returns purchases for the given vendor" do
      results = Purchase.for_vendor(vendors(:guinan))
      expect(results).to include(received)
    end
  end

  describe "#fully_received?" do
    it "returns false when no details are fully received" do
      expect(received.fully_received?).to be false
    end
  end

  describe "#item_count" do
    it "returns the sum of quantities across all purchase details" do
      expect(received.item_count).to eq(16)
    end
  end

  describe "status state machine" do
    it "allows valid transitions" do
      expect(received.can_complete_purchase?).to be true
      expect(received.complete_purchase).to be_truthy
      expect(received.reload).to be_closed
    end

    it "refuses invalid transitions" do
      expect(received.can_place_purchase?).to be false
      expect(received.place_purchase).to be false
      expect { received.place_purchase! }.to raise_error("Invalid transition")
      expect(received.reload).to be_received
    end

    it "does not allow setting the status directly" do
      expect(received).not_to respond_to(:closed!)
    end
  end

  describe "#cost" do
    it "sums the line costs of all purchase details" do
      expected = received.purchase_details.sum { |detail| detail.quantity * detail.cost }
      expect(received.cost).to eq(expected)
    end

    it "ignores purchase details without a quantity" do
      purchase = Purchase.new
      purchase.purchase_details.build(quantity: nil, cost: 5)
      expect(purchase.cost).to eq(0)
      expect(purchase.display_cost).to eq("$0.00")

      purchase.purchase_details.build(quantity: 2, cost: 5)
      expect(purchase.cost).to eq(10)
    end
  end

  describe "#ppv_synced?" do
    it "returns false when variance_external_id is nil" do
      expect(received.ppv_synced?).to be false
    end

    it "returns true when variance_external_id is set and not failed" do
      received.update_column(:variance_external_id, 99)
      expect(received.ppv_synced?).to be true
    end
  end

  describe "#display_total_ppv" do
    it "returns a formatted currency string" do
      result = received.display_total_ppv
      expect(result).to be_a(String)
      expect(result).to match(/\$/)
    end
  end

  describe "#update" do
    context "when purchase has purchase details and partial shipments" do
      let!(:purchase) { purchases(:purchase_with_details_and_shipments) }

      it "will not let the purchase be destroyed" do
        expect { purchase.destroy }.to raise_error(ActiveRecord::DeleteRestrictionError)
      end

      it "will not let the purchase details be destroyed" do
        expect { purchase.purchase_details.first.destroy }.to raise_error(ActiveRecord::DeleteRestrictionError)
      end

      it "will let purchase_detail be destroyed when all purchase shipments have been destroyed" do
        pd = purchase.purchase_details.first
        pd_id = pd.id
        pd.purchase_shipments.destroy_all
        pd.reload
        expect(pd.destroy).to be_truthy
        expect { PurchaseDetail.find(pd_id) }.to raise_error(ActiveRecord::RecordNotFound)
      end

      it "will let purchase be destroyed when all purchase details (and shipments) have been destroyed" do
        p_id = purchase.id
        purchase.purchase_details.each do |pd|
          pd.purchase_shipments.destroy_all
          pd.destroy
        end
        purchase.reload
        expect(purchase.destroy).to be_truthy
        expect { Purchase.find(p_id) }.to raise_error(ActiveRecord::RecordNotFound)
      end
    end
  end
end
