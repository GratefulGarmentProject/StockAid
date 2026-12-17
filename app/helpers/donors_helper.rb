module DonorsHelper
  # The cells of a donors table row (donors/index), shared by the rendered table
  # and the JSON so both show exactly the same thing. Long values are shortened,
  # with the full value shown on hover.
  def donor_table_cells(donor)
    [donor.county&.name.to_s,
     shortened_with_title(donor.name, 25),
     shortened_with_title(donor.email, 25),
     shortened_with_title(donor.primary_number, 13),
     shortened_with_title(donor.secondary_number, 13),
     shortened_with_title(donor.primary_address, 20),
     donor.created_at.strftime("%-m/%-d/%Y"),
     external_id_or_status(donor, link: true).to_s,
     donor.external_type.to_s,
     delete_donor_button(donor)].map { |cell| ERB::Util.html_escape(cell) }
  end

  # A row for the donors JSON, in DataTables' server-side format.
  def donor_table_json_row(donor)
    donor_table_cells(donor).each_with_index.to_h { |cell, index| [index, cell] }
                            .merge(DT_RowClass: "donor", DT_RowAttr: donor_table_row_attributes(donor))
  end

  def donor_table_row_attributes(donor)
    { "data-donor-id" => donor.id, "data-href" => edit_donor_path(donor) }
  end

  def shortened_with_title(value, length)
    return "" if value.blank?

    tag.span(truncate(value, length: length), title: value)
  end

  def delete_donor_button(donor)
    link_to "", donor_path(donor), method: :delete, class: "btn btn-danger btn-sm bi bi-trash float-end",
                                   data: confirm(title: "Deleting Donor: #{donor.name}")
  end

  def cancel_edit_donor_path
    Redirect.to(donors_path, params, allow: %i[order users])
  end
end
