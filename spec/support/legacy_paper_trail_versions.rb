# Inserts item versions exactly as PaperTrail 12 on Rails 6.1 serialized them
# (YAML with BigDecimal, ActiveSupport::TimeWithZone, and YAML aliases).
# Production data is full of these, so upgrades to Rails, PaperTrail, or Psych
# must keep them readable.
module LegacyPaperTrailVersions
  LEGACY_CREATED_AT = "2024-01-02 03:04:05.123456000 Z".freeze
  LEGACY_DELETED_AT = "2024-02-03 04:05:06.654321000 Z".freeze

  def legacy_item_object_yaml(item, current_quantity:, value:)
    <<~YAML
      ---
      value: !ruby/object:BigDecimal 18:#{BigDecimal(value.to_s)}
      current_quantity: #{current_quantity}
      deleted_at:
      id: #{item.id}
      description: #{item.description}
      category_id: #{item.category_id}
      created_at: !ruby/object:ActiveSupport::TimeWithZone
        utc: #{LEGACY_CREATED_AT}
        zone: &1 !ruby/object:ActiveSupport::TimeZone
          name: Etc/UTC
        time: #{LEGACY_CREATED_AT}
      updated_at: !ruby/object:ActiveSupport::TimeWithZone
        utc: #{LEGACY_CREATED_AT}
        zone: *1
        time: #{LEGACY_CREATED_AT}
      old_sku:
      sku: #{item.sku}
      item_program_ratio_id: #{item.item_program_ratio_id}
      edit_reasons:
      edit_methods:
    YAML
  end

  def legacy_quantity_changes_yaml(from:, to:)
    <<~YAML
      ---
      current_quantity:
      - #{from}
      - #{to}
    YAML
  end

  def legacy_value_changes_yaml(from:, to:)
    <<~YAML
      ---
      value:
      - !ruby/object:BigDecimal 18:#{BigDecimal(from.to_s)}
      - !ruby/object:BigDecimal 18:#{BigDecimal(to.to_s)}
    YAML
  end

  def legacy_deleted_at_changes_yaml
    <<~YAML
      ---
      deleted_at:
      -
      - !ruby/object:ActiveSupport::TimeWithZone
        utc: #{LEGACY_DELETED_AT}
        zone: !ruby/object:ActiveSupport::TimeZone
          name: Etc/UTC
        time: #{LEGACY_DELETED_AT}
    YAML
  end

  # Bypasses PaperTrail entirely so the stored text is exactly what is given.
  def insert_legacy_item_version(item, object:, object_changes:, created_at:, **meta)
    version_class = Item.paper_trail.version_class
    version_class.insert_all!([{ item_type: "Item", item_id: item.id, event: "update", object: object,
                                 object_changes: object_changes, created_at: created_at, **meta }])
    version_class.where(item_id: item.id).order(:id).last
  end
end
