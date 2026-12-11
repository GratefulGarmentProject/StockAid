module OrdersHelper
  # The cells of an orders table row (orders/_table), shared by the rendered
  # tables and the closed orders JSON so both show exactly the same thing.
  def order_table_cells(order, show_external_ids:)
    cells = [order.id.to_s, order.organization.county.to_s, order.organization.name, order.formatted_order_date.to_s,
             order.status.titleize]

    if show_external_ids
      cells << external_id_or_status(order, link: true).to_s
      cells << external_id_or_status(order, link: true, prefix: :journal).to_s
    end

    cells << order_tracking_numbers_cell(order)
    cells.map { |cell| ERB::Util.html_escape(cell) }
  end

  # A row for the closed orders JSON, in DataTables' server-side format.
  def order_table_json_row(order, show_external_ids:)
    cells = order_table_cells(order, show_external_ids: show_external_ids)
    cells.each_with_index.to_h { |cell, index| [index, cell] }
         .merge(DT_RowClass: "order", DT_RowAttr: order_table_row_attributes(order))
  end

  def order_table_row_attributes(order)
    { "data-order-id" => order.id, "data-href" => edit_order_path(order, redirect_to: "orders") }
  end

  def order_tracking_numbers_cell(order)
    tracking_details = order.tracking_details.sort_by(&:id)
    return "No shipment information" if tracking_details.empty?

    safe_join(tracking_details.map do |tracking_detail|
      safe_join([link_to(tracking_detail.tracking_number, tracking_detail.tracking_url, target: "_blank"), tag.br])
    end)
  end

  def order_has_tracking_details?(order)
    order.tracking_details.first.nil?
  end

  def cancel_edit_order_path
    Redirect.to(orders_path, params, allow: :orders)
  end

  def cancel_new_order_path
    Redirect.to(orders_path, params, allow: :orders)
  end

  def order_detail_quantity_class(order_detail)
    if order_detail.quantity == order_detail.requested_quantity
      "same-quantity"
    elsif order_detail.quantity > order_detail.requested_quantity
      "different-quantity more-quantity"
    else
      "different-quantity less-quantity"
    end
  end

  def sync_order_button(order)
    css_class = "btn btn-primary"

    css_class += " disabled" unless order.organization.synced?

    button = link_to "Sync to NetSuite",
                     sync_order_path(order),
                     class: css_class,
                     data: { bs_toggle: "tooltip" },
                     method: :post

    if order.organization.synced?
      button
    else
      disabled_title_wrapper("Please sync the organization to be able to sync to NetSuite.") { button }
    end
  end

  def close_order_button(order)
    icon = content_tag(:i, "", class: "bi bi-chevron-right")
    button = content_tag(:button,
                         "Close Order".html_safe + icon,
                         type: "submit",
                         name: "order[status]",
                         value: "close",
                         class: "btn btn-primary")

    if order.organization.synced?
      button
    else
      disabled_title_wrapper("Please sync the organization to NetSuite to be able to close this order.") { button }
    end
  end

  def show_cancel_button?(order, user)
    !order.new_record? && !order.canceled? && user.can_cancel_order?(order)
  end

  def cancel_order_confirm(order)
    confirm_options = { title: "Canceling Order" }

    confirm_options[:message] = "This will <b><em>NOT</em></b> delete the order in NetSuite. Are you sure?".html_safe if order.synced?

    confirm(**confirm_options)
  end
end
