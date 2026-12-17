# The purchases tables (Closed Purchases), sorted, searched and paged in the
# database. See ServerSideDataTable for what matches the browser's DataTables.
# Sorting defaults to newest purchase id first.
class PurchasesDataTable < ServerSideDataTable
  # purchases: the purchases shown in this table.
  # show_external_ids: whether the NetSuite External Id columns are shown.
  def initialize(purchases, params, show_external_ids:)
    columns = %i[id vendor_po_number vendor purchase_date status]
    columns += %i[external_id variance_external_id] if show_external_ids
    super(purchases, params, columns: columns)
  end

  private

  # Aliased so it can't clash with joins already in the purchases relation.
  def joined
    @records.joins("INNER JOIN vendors purchase_vendors ON purchase_vendors.id = purchases.vendor_id")
  end

  def load_page(ids)
    Purchase.where(id: ids).includes(:vendor)
  end

  def nullable_sort_columns
    %i[external_id variance_external_id]
  end

  def sort_sql(column)
    case column
    when :id, :purchase_date, :external_id, :variance_external_id then "purchases.#{column}"
    when :status then status_text_sql
    else "LOWER(#{text_sql(column)})"
    end
  end

  def text_sql(column)
    case column
    when :id then "purchases.id::text"
    when :vendor_po_number then "COALESCE(purchases.vendor_po_number, '')"
    when :vendor then "purchase_vendors.name"
    when :purchase_date then "to_char(purchases.purchase_date, 'FMMM/FMDD/YYYY')"
    when :status then status_text_sql
    when :external_id, :variance_external_id then external_id_text_sql("purchases.#{column}")
    end
  end

  # Matches purchase.status.titleize.
  def status_text_sql
    whens = Purchase.statuses.map do |name, value|
      "WHEN #{Integer(value)} THEN #{Purchase.connection.quote(name.titleize)}"
    end
    "(CASE purchases.status #{whens.join(' ')} ELSE '' END)"
  end
end
