module ReconciliationsHelper
  def reconciliation_delta_table_row(delta, &block)
    data = { bs_toggle: "tooltip", bs_placement: "top", bs_title: delta.warning_text }

    if delta.warning_count_sheet_id
      data[:href] = inventory_reconciliation_count_sheet_path(delta.reconciliation, delta.warning_count_sheet_id)
    end

    content_tag(:tr, class: delta.row_css_class, data: data, &block)
  end

  def changed_amount_icon(delta)
    return unless delta.changed_amount?

    if delta.changed_amount > 0
      content_tag(:i, "", class: "bi bi-caret-up-fill")
    else
      content_tag(:i, "", class: "bi bi-caret-down-fill")
    end
  end
end
