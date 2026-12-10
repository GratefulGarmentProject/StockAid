require "set"

class Item < ApplicationRecord
  def self.default_scope
    not_deleted
  end

  belongs_to :category
  belongs_to :item_program_ratio
  has_many :item_program_ratio_values, through: :item_program_ratio
  has_many :programs, through: :item_program_ratio_values
  has_many :order_details
  has_many :orders, through: :order_details
  has_many :requested_orders, -> { for_requested_statuses }, through: :order_details, source: :order
  has_many :bin_items
  has_many :bins, -> { includes(:bin_location).order(:label) }, through: :bin_items
  validates :description, presence: true
  validates :value, numericality: { other_than: 0.0 }

  # Specify which fields will trigger an audit entry
  has_paper_trail only: %i[description category_id current_quantity sku value deleted_at],
                  meta: { edit_amount: :edit_amount,
                          edit_method: :edit_method,
                          edit_reason: :edit_reason,
                          edit_source: :edit_source }

  attr_accessor :edit_amount, :edit_method, :edit_reason, :edit_source
  attr_writer :requested_quantity

  # These aren't database columns. The enums provide the lists of edit reasons
  # and methods, and every stored item version includes these attributes.
  attribute :edit_reasons, :integer
  attribute :edit_methods, :integer
  enum :edit_reasons, %i[donation donation_adjustment purchase adjustment order_adjustment reconciliation spoilage
                         transfer transfer_internal transfer_external]
  enum :edit_methods, %i[add subtract new_total]

  before_create :assign_sku

  def self.find_any(id)
    unscoped.find(id)
  end

  def self.find_deleted(id)
    deleted.find id
  end

  def self.for_category(category_id)
    if category_id.present?
      where(category_id: category_id)
    else
      all
    end
  end

  UNSELECTABLE_EDIT_REASONS = Set.new(%w[donation donation_adjustment adjustment order_adjustment purchase reconciliation transfer])

  def self.selectable_edit_reasons(user)
    edit_reasons.reject do |x|
      UNSELECTABLE_EDIT_REASONS.include?(x) || (x == "transfer_external" && !user.root_admin?)
    end
  end

  def self.selectable_edit_methods
    @selectable_edit_methods ||= edit_methods.reject { |x| %w[new_total].include?(x) }
  end

  def self.inject_requested_quantities(items)
    map = Item.where(id: items.map(&:id)).with_requested_quantity.index_by { |x| x }
    items.each { |item| item.requested_quantity = map[item].requested_quantity }
  end

  def self.with_requested_quantity
    references(requested_orders: :order_details).includes(requested_orders: :order_details)
  end

  def self.deleted
    unscoped.where.not(deleted_at: nil)
  end

  def self.not_deleted
    where(deleted_at: nil)
  end

  def soft_delete
    self.deleted_at = Time.zone.now
    save
  end

  def restore
    self.deleted_at = nil
    save!
  end

  def deleted?
    deleted_at != nil
  end

  def past_total_value(time)
    past_version = paper_trail.version_at(time)
    return nil if past_version.blank? || past_version.value.nil?
    past_version.current_quantity * past_version.value
  end

  def total_value(at: nil)
    return current_total_value if at.blank? || at >= updated_at
    past_total_value(at)
  end

  def current_total_value
    return if value.nil?
    current_quantity * value
  end

  def requested_quantity
    raise "Cannot retrieve requested_quantity unless it is set first!" unless @requested_quantity || all_loaded?
    @requested_quantity ||= requested_orders.map(&:order_details).flatten.select { |x| x.item_id == id }.sum(&:quantity)
  end

  def available_quantity
    current_quantity - requested_quantity
  end

  def to_json
    {
      id: id,
      description: description,
      program_ids: programs.map(&:id),
      current_quantity: current_quantity,
      requested_quantity: requested_quantity,
      value: value
    }
  end

  def pending_orders
    orders.where(status: Order.statuses[:pending])
  end

  def mark_event(params)
    return unless params[:edit_amount] && params[:edit_method] && params[:edit_reason]
    self.edit_amount = params[:edit_amount].to_i
    self.edit_method = params[:edit_method]
    self.edit_reason = params[:edit_reason]
    self.edit_source = params[:edit_source]

    update_quantity
  end

  def relevant_history?(version)
    version.edit_reason == "bulk_pricing_change" || version.changeset["current_quantity"] || version.changeset["value"]
  end

  def each_history_version
    results = versions.includes(:item).select { |v| relevant_history?(v) }.reverse
    user_ids = results.map(&:whodunnit).uniq.compact
    user_names_by_id = User.where(id: user_ids).pluck(:id, :name).to_h

    results.each do |version|
      user_name =
        if version.whodunnit.blank?
          "System"
        elsif user_names_by_id.include?(version.whodunnit.to_i)
          user_names_by_id[version.whodunnit.to_i]
        else
          "Unknown (#{version.whodunnit})"
        end

      yield(version, user_name)
    end
  end

  def update_bins!(params)
    return if params.require(:item).permit(:updating_bins)[:updating_bins] != "true"
    new_bin_ids = params.require(:item).permit(bin_id: [])[:bin_id] || []
    delete_missing_bins(new_bin_ids)
    add_missing_bins(new_bin_ids)
  end

  def generate_sku
    base_sku = "#{sku_category}#{category.increment_next_sku}".to_i

    checksum = 9 - (base_sku % 9)

    "#{base_sku}#{checksum}".to_i
  end

  def sku_category
    prefix = category.id.to_s.length
    "#{prefix}#{category.id}"
  end

  def program_ratio_split_for(programs) # rubocop:disable Metrics/AbcSize
    programs = Set.new(programs)

    {}.tap do |result|
      total_applied = 0.0

      item_program_ratio.item_program_ratio_values.each do |value|
        if programs.include?(value.program)
          result[value.program] = value.percentage / 100.0
          total_applied += value.percentage
        end
      end

      if total_applied == 0.0
        item_program_ratio.item_program_ratio_values.each do |value|
          result[value.program] = value.percentage / 100.0
        end
      elsif total_applied < 100.0
        multiplier = 100.0 / total_applied

        # This effectively replaces each hash entry's value with the result of
        # the block (kind of like using map! on an array)
        result.update(result) do |_key, value|
          value * multiplier
        end
      end
    end
  end

  private

  def delete_missing_bins(new_bin_ids)
    bins_to_delete = Set.new(bin_items.map(&:bin_id) - new_bin_ids)

    bin_items.each do |bin_item|
      bin_item.destroy! if bins_to_delete.include?(bin_item.bin_id)
    end
  end

  def add_missing_bins(new_bin_ids)
    to_add = new_bin_ids - bin_items.map(&:bin_id)

    to_add.each do |bin_id|
      bin_items.create!(bin_id: bin_id)
    end
  end

  def update_quantity
    case edit_method
    when "add"
      self.current_quantity += edit_amount
    when "subtract"
      self.current_quantity -= edit_amount
    when "new_total"
      self.current_quantity = edit_amount
    end
  end

  def all_loaded?
    requested_orders.loaded? && requested_orders.all? { |order| order.order_details.loaded? }
  end

  def assign_sku
    self.sku = generate_sku
  end
end
