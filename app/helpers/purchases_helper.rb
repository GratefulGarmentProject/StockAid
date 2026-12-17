module PurchasesHelper
  # The cells of a purchases table row (purchases/_table), shared by the
  # rendered tables and the closed purchases JSON so both show exactly the same thing.
  def purchase_table_cells(purchase, show_external_ids:)
    cells = [purchase.id.to_s, purchase.vendor_po_number.to_s, purchase.vendor.name,
             purchase.formatted_purchase_date.to_s, purchase.status.titleize]

    if show_external_ids
      cells << external_id_or_status(purchase, link: true).to_s
      cells << external_id_or_status(purchase, link: true, prefix: :variance).to_s
    end

    cells.map { |cell| ERB::Util.html_escape(cell) }
  end

  # A row for the closed purchases JSON, in DataTables' server-side format.
  def purchase_table_json_row(purchase, show_external_ids:)
    cells = purchase_table_cells(purchase, show_external_ids: show_external_ids)
    cells.each_with_index.to_h { |cell, index| [index, cell] }
         .merge(DT_RowClass: purchase_table_row_class(purchase), DT_RowAttr: purchase_table_row_attributes(purchase))
  end

  def purchase_table_row_class(purchase)
    purchase.open_purchase? ? "purchase font-bold" : "purchase"
  end

  def purchase_table_row_attributes(purchase)
    { "data-purchase-po" => purchase.vendor_po_number,
      "data-href" => edit_purchase_path(purchase, redirect_to: "purchases") }
  end

  def cancel_edit_purchase_path
    Redirect.to(purchases_path, params, allow: :purchases)
  end

  def cancel_new_purchase_path
    Redirect.to(purchases_path, params, allow: :purchases)
  end

  def purchase_detail_quantity_class(purchase_detail)
    if purchase_detail.quantity == purchase_detail.requested_quantity
      "same-quantity"
    elsif purchase_detail.quantity > purchase_detail.requested_quantity
      "different-quantity more-quantity"
    else
      "different-quantity less-quantity"
    end
  end

  def sync_purchase_button(purchase)
    css_class = "btn btn-primary"

    css_class += " disabled" unless purchase.vendor.synced?

    button = link_to "Sync to NetSuite",
                     sync_purchase_path(purchase),
                     class: css_class,
                     data: { bs_toggle: "tooltip" },
                     method: :post

    if purchase.vendor.synced?
      button
    else
      disabled_title_wrapper("Please sync the vendor to be able to sync to NetSuite.") { button }
    end
  end

  def close_purchase_button(purchase)
    css_class = "btn btn-primary"

    css_class += " disabled" unless purchase.vendor.synced?

    button = button_tag(name: "purchase[status]",
                        value: "complete_purchase",
                        class: css_class,
                        title: "Change status from received to closed") do
      concat "Close Purchase "
      concat tag.i(class: "bi bi-chevron-right")
    end

    if purchase.vendor.synced?
      button
    else
      disabled_title_wrapper("Please sync the vendor to be able to close.") { button }
    end
  end

  def receive_purchase_button(purchase)
    css_class = "btn btn-primary"

    css_class += " disabled" unless purchase.fully_received?

    button = button_tag(name: "purchase[status]",
                        value: "receive_purchase",
                        class: css_class,
                        title: "Change status from shipped to received") do
      concat tag.i(class: "bi bi-chevron-right")
      concat "Purchase Received"
    end

    if purchase.fully_received?
      button
    else
      disabled_title_wrapper("Please finish marking the items received to be able to finalize receiving.") { button }
    end
  end

  def vendor_options
    Vendor.active.order(Arel.sql("LOWER(name)")).map do |vendor|
      [vendor.name, vendor.id, {
        "data-name" => vendor.name,
        "data-phone-number" => vendor.phone_number,
        "data-website" => vendor.website,
        "data-email" => vendor.email,
        "data-contact-name" => vendor.contact_name,
        "data-search-text" => vendor.data_search_text
      }]
    end
  end

  def purchase_row_item_options(purchase_detail)
    return [] if purchase_detail.item.blank?
    items_for_options = Item.where(category: purchase_detail.item.category)
    options = items_for_options.map { |i| [i.description, i.id, { "data-item-value" => i.value }] }
    options_for_select(options, purchase_detail.item.id)
  end

  # This method creates a link with `data-id` `data-fields` attributes.
  # These attributes are used to create new instances of the nested fields through Javascript.
  def link_to_add_association_fields(form, association_name, &block)
    # build a new associated object
    new_object = form.object.send(association_name).klass.new
    # Get objects unique ruby id to use in the construction of fields as index
    ruby_obj_id = new_object.object_id

    fields = form.fields_for(association_name, new_object, child_index: ruby_obj_id) do |builder|
      render("#{association_name.to_s.singularize}_fields", record: new_object, form: builder)
    end

    link_to "#", data: { ruby_obj_id: ruby_obj_id, fields: fields.delete("\n") },
                 class: "btn btn-outline-secondary add-#{association_name.to_s.singularize.tr('_', '-')}-fields", &block
  end

  def link_to_remove_purchase_association_row(record)
    type = record.class.name.underscore.split("_").last
    # New (non saved) PurchaseDetail or PurchaseShipment
    return non_persisted_delete_button(type) unless record.persisted?
    # Persisted (saved) PurchaseDetail with saved PurchaseShipment(s)
    return purchase_detail_with_shipments_delete_button if shipments?(record)
    # Persisted (saved) PurchaseDetail or PurchaseShipment that can be deleted
    persisted_delete_button(record, type)
  end

  private

  def non_persisted_delete_button(type)
    button_tag non_persisted_deleted_options(type).merge(shared_delete_options(type)) do
      shared_delete_content
    end
  end

  def non_persisted_deleted_options(type)
    { type: :button, class: "btn btn-danger remove-purchase-#{type}-fields" }
  end

  def shared_delete_options(type)
    { title: "Delete this #{type} record" }
  end

  def purchase_detail_with_shipments_delete_button
    button_tag title: "Disabled: Shipments exist!", class: "btn btn-danger", disabled: true do
      shared_delete_content
    end
  end

  def persisted_delete_button(record, type)
    link_to send("purchase_#{type}_path", id: record.id), persisted_deleted_options(record, type) do
      shared_delete_content
    end
  end

  def persisted_deleted_options(record, type)
    shared_delete_options(type).merge(
      remote: true, method: :delete, class: "btn btn-danger",
      data: { confirm: send("purchase_#{type}_confirm", record),
              confirm_title: "Deleting a #{type}", confirm_fade: "true" }
    )
  end

  def purchase_detail_confirm(_)
    t("purchase.detail.confirm_delete_dialog")
  end

  def purchase_shipment_confirm(purchase_shipment)
    if purchase_shipment.persisted?
      t("purchase.shipment.confirm_delete_dialog_persisted")
    else
      t("purchase.shipment.confirm_delete_dialog")
    end
  end

  def purchase_short_confirm(_)
    t("purchase.short.confirm_delete_dialog_persisted")
  end

  def shipments?(record)
    record.respond_to?(:purchase_shipments) && record.purchase_shipments.present?
  end

  def shared_delete_content
    content_tag :span, nil, class: "bi bi-trash"
  end
end
