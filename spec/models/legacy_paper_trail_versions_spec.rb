require "rails_helper"

RSpec.describe "Legacy PaperTrail item versions" do
  include LegacyPaperTrailVersions

  let(:root) { users(:root) }
  let(:item) { items(:medium_flip_flops) }
  let(:reconciliation) { InventoryReconciliation.create!(user: root, title: "Legacy", complete: true) }

  let!(:reconciliation_version) do
    insert_legacy_item_version(item,
                               object: legacy_item_object_yaml(item, current_quantity: 2, value: "12.5"),
                               object_changes: legacy_quantity_changes_yaml(from: 2, to: 5),
                               created_at: Time.utc(2024, 2, 1, 12),
                               whodunnit: root.id.to_s,
                               edit_amount: 5,
                               edit_method: "new_total",
                               edit_reason: "reconciliation",
                               edit_source: reconciliation.paper_trail_edit_source)
  end

  it "reads the changeset" do
    expect(reconciliation_version.changeset).to eq("current_quantity" => [2, 5])
  end

  it "reifies BigDecimal and TimeWithZone attributes" do
    reified = reconciliation_version.reify
    expect(reified.description).to eq("Medium Flip Flops")
    expect(reified.current_quantity).to eq(2)
    expect(reified.value).to eq(BigDecimal("12.5"))
    expect(reified.created_at).to eq(Time.utc(2024, 1, 2, 3, 4, 5.123456r))
  end

  it "reads TimeWithZone values in object_changes" do
    version = insert_legacy_item_version(item,
                                         object: legacy_item_object_yaml(item, current_quantity: 5, value: "12.5"),
                                         object_changes: legacy_deleted_at_changes_yaml,
                                         created_at: Time.utc(2024, 2, 3, 4, 5, 6))
    expect(version.changeset["deleted_at"].first).to be_nil
    expect(version.changeset["deleted_at"].last).to eq(Time.utc(2024, 2, 3, 4, 5, 6.654321r))
  end

  it "reads BigDecimal values in object_changes" do
    version = insert_legacy_item_version(item,
                                         object: legacy_item_object_yaml(item, current_quantity: 5, value: "12.5"),
                                         object_changes: legacy_value_changes_yaml(from: "12.5", to: "15"),
                                         created_at: Time.utc(2024, 2, 3, 4, 5, 6))
    expect(version.changeset).to eq("value" => [BigDecimal("12.5"), BigDecimal("15")])
  end

  it "reads object_changes stored as a HashWithIndifferentAccess" do
    version = insert_legacy_item_version(item,
                                         object: legacy_item_object_yaml(item, current_quantity: 5, value: "12.5"),
                                         object_changes: <<~YAML,
                                           --- !ruby/hash:ActiveSupport::HashWithIndifferentAccess
                                           current_quantity:
                                           - 5
                                           - 7
                                         YAML
                                         created_at: Time.utc(2024, 2, 3, 4, 5, 6))
    expect(version.changeset).to eq("current_quantity" => [5, 7])
  end

  it "computes completed reconciliation deltas" do
    deltas = reconciliation.deltas.enum_for(:each).to_a

    expect(deltas.size).to eq(1)
    delta = deltas.first
    expect(delta.item).to eq(item)
    expect(delta.current_quantity).to eq(2)
    expect(delta.final_count).to eq(5)
    expect(delta.changed_amount).to eq(3)
    expect(delta.total_value_changed).to eq(BigDecimal("37.5"))
  end

  it "computes past total value from the legacy version" do
    expect(item.total_value(at: Time.utc(2024, 1, 15))).to eq(BigDecimal("25"))
  end

  it "yields legacy versions in the item history" do
    yielded = []
    item.each_history_version { |version, user_name| yielded << [version, user_name] }
    expect(yielded).to include([reconciliation_version, root.name])
  end
end
