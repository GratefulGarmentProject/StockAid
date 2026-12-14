# The donors table, sorted, searched and paged in the database. See
# ServerSideDataTable for what matches the browser's DataTables. Like the table
# in the browser, it sorts by county, descending, by default.
#
# One difference from the browser: the table shortens long names, emails, phone
# numbers and addresses, but searches match their full text.
class DonorsDataTable < ServerSideDataTable
  def initialize(donors, params)
    super(donors, params, columns: %i[county name email primary_number secondary_number address created_at
                                      external_id external_type actions])
  end

  private

  def default_sort
    [:county, "desc"]
  end

  def unsortable_columns
    %i[actions]
  end

  # Aliased so it can't clash with joins already in the donors relation.
  def joined
    @records.joins("LEFT OUTER JOIN counties donor_counties ON donor_counties.id = donors.county_id")
  end

  def load_page(ids)
    Donor.where(id: ids).includes(:addresses, :county)
  end

  def nullable_sort_columns
    %i[external_id]
  end

  def sort_sql(column)
    case column
    when :created_at, :external_id then "donors.#{column}"
    else "LOWER(#{text_sql(column)})"
    end
  end

  def text_sql(column)
    case column
    when :county then "COALESCE(donor_counties.name, '')"
    when :name, :email, :primary_number, :secondary_number, :external_type then "COALESCE(donors.#{column}, '')"
    when :address then primary_address_sql
    when :created_at then "to_char(donors.created_at, 'FMMM/FMDD/YYYY')"
    when :external_id then external_id_text_sql("donors.external_id")
    end
  end

  # Matches donor.primary_address: the first of the donor's addresses.
  def primary_address_sql
    <<~SQL.squish
      COALESCE((SELECT addresses.address FROM donor_addresses
                INNER JOIN addresses ON addresses.id = donor_addresses.address_id
                WHERE donor_addresses.donor_id = donors.id ORDER BY donor_addresses.id LIMIT 1), '')
    SQL
  end
end
