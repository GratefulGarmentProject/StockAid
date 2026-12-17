module DonationsHelper
  # The cells of a donations table row (donations/_table), shared by the
  # rendered tables and the closed donations JSON so both show exactly the same thing.
  def donation_table_cells(donation, show_external_ids:, for_closed: false, for_deleted: false)
    cells = [donation.id.to_s, donation_county_cell(donation, for_closed: for_closed),
             truncate(donation.donor.name, length: 50), donation.item_count.to_s,
             number_to_currency(donation.value, unit: "$", precision: 2)]

    if show_external_ids
      cells << external_id_or_status(donation, link: true).to_s
      cells << external_id_or_status(donation, link: true, prefix: :journal).to_s
    end

    cells << donation.formatted_donation_date.to_s
    cells << donation_last_cell(donation, for_deleted: for_deleted)
    cells.map { |cell| ERB::Util.html_escape(cell) }
  end

  # A row for the closed donations JSON, in DataTables' server-side format.
  def donation_table_json_row(donation, show_external_ids:)
    cells = donation_table_cells(donation, show_external_ids: show_external_ids, for_closed: true)
    cells.each_with_index.to_h { |cell, index| [index, cell] }.merge(DT_RowAttr: donation_table_row_attributes(donation))
  end

  def donation_table_row_attributes(donation, for_deleted: false)
    for_deleted ? {} : { "data-href" => donation_path(donation) }
  end

  def donation_county_cell(donation, for_closed:)
    return fix_donation_county_button(donation) if donation.county.blank? && for_closed

    donation.county&.name.to_s
  end

  # Deleted donations show a restore button where the others show notes.
  def donation_last_cell(donation, for_deleted:)
    return restore_donation_button(donation) if for_deleted

    truncate(donation.notes.to_s, length: 50)
  end

  def restore_donation_button(donation)
    link_to "", restore_donation_path(donation), method: :patch, class: "btn btn-success btn-sm bi bi-plus-lg"
  end

  def fix_donation_county_button(donation)
    css_class = "btn btn-danger"
    css_class += " disabled" if donation.donor.county_id.blank?

    button = button_to "Fix", fix_county_donation_path(donation), class: css_class, method: :post, disabled: donation.donor.county_id.blank?

    if donation.donor.county_id.blank?
      disabled_title_wrapper("Please update the donor with a county.") { button }
    else
      button
    end
  end

  def sync_donation_button(donation)
    css_class = "btn btn-primary"

    css_class += " disabled" unless donation.donor.synced?

    button = link_to "Sync to NetSuite",
                     sync_donation_path(donation),
                     class: css_class,
                     data: { bs_toggle: "tooltip" },
                     method: :post

    if donation.donor.synced?
      button
    else
      disabled_title_wrapper("Please sync the donor to be able to sync to NetSuite.") { button }
    end
  end

  def close_donation_button(donation)
    css_class = "btn btn-primary"
    enabled = donation.donor.synced? && donation.revenue_stream&.synced?

    css_class += " disabled" unless enabled

    button = link_to "Close",
                     close_donation_path(donation),
                     class: css_class,
                     data: { bs_toggle: "tooltip" },
                     method: :post

    if enabled
      button
    else
      message = []
      message << "sync the donor to NetSuite" unless donation.donor.synced?
      message << "set up the external ID for the revenue stream" unless donation.revenue_stream&.synced?
      message = message.join(" and ")
      disabled_title_wrapper("To be able to close this donation, please #{message}.") { button }
    end
  end
end
