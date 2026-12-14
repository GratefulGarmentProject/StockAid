# The donations tables (Closed Donations), sorted, searched and paged in the
# database. See ServerSideDataTable for what matches the browser's DataTables.
# Sorting defaults to newest donation number first.
#
# One difference from the browser: the table shortens long donor names and
# notes, but searches match their full text.
class DonationsDataTable < ServerSideDataTable
  # donations: the donations shown in this table.
  # show_external_ids: whether the NetSuite Ext Id columns are shown.
  def initialize(donations, params, show_external_ids:)
    columns = %i[id county donor item_count value]
    columns += %i[external_id journal_external_id] if show_external_ids
    columns += %i[donation_date notes]
    super(donations, params, columns: columns)
  end

  private

  # Aliased so they can't clash with joins already in the donations relation.
  def joined
    @records.joins("INNER JOIN donors donation_donors ON donation_donors.id = donations.donor_id")
            .joins("LEFT OUTER JOIN counties donation_counties ON donation_counties.id = donations.county_id")
  end

  def load_page(ids)
    Donation.where(id: ids).includes(:county, :donor, :donation_details)
  end

  def nullable_sort_columns
    %i[external_id journal_external_id]
  end

  def sort_sql(column)
    case column
    when :id, :donation_date, :external_id, :journal_external_id then "donations.#{column}"
    when :item_count then item_count_sql
    when :value then value_sql
    when :county then "LOWER(COALESCE(donation_counties.name, ''))"
    else "LOWER(#{text_sql(column)})"
    end
  end

  def text_sql(column)
    case column
    when :id then "donations.id::text"
    # The table shows a Fix button when a closed donation has no county.
    when :county then "COALESCE(donation_counties.name, 'Fix')"
    when :donor then "donation_donors.name"
    when :item_count then "#{item_count_sql}::text"
    # Matches number_to_currency, as in "$1,250.50".
    when :value then "to_char(#{value_sql}, 'FM$999,999,999,990.00')"
    when :external_id, :journal_external_id then external_id_text_sql("donations.#{column}")
    when :donation_date then "to_char(donations.donation_date, 'FMMM/FMDD/YYYY')"
    when :notes then "COALESCE(donations.notes, '')"
    end
  end

  # Matches donation.item_count.
  def item_count_sql
    "(SELECT COALESCE(SUM(quantity), 0) FROM donation_details WHERE donation_details.donation_id = donations.id)"
  end

  # Matches donation.value.
  def value_sql
    "(SELECT COALESCE(SUM(quantity * value), 0) FROM donation_details WHERE donation_details.donation_id = donations.id)"
  end
end
