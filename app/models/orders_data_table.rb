# The orders tables (Closed Orders), sorted, searched and paged in the database.
# See ServerSideDataTable for what matches the browser's DataTables. Sorting
# defaults to newest order number first.
class OrdersDataTable < ServerSideDataTable
  # orders: the orders this user can see in this table (any statuses).
  # show_external_ids: whether the NetSuite Ext Id columns are shown.
  def initialize(orders, params, show_external_ids:)
    columns = %i[id county organization order_date status]
    columns += %i[external_id journal_external_id] if show_external_ids
    columns << :tracking_numbers
    super(orders, params, columns: columns)
  end

  # Includes orders of deleted organizations.
  def page
    @page ||= Organization.unscoped { super }
  end

  private

  # A plain SQL join so orders of deleted organizations are still included. It
  # uses its own alias because a member's orders already join organizations.
  def joined
    @records.joins("INNER JOIN organizations order_organizations ON order_organizations.id = orders.organization_id")
  end

  def load_page(ids)
    Order.where(id: ids).includes(:organization, :tracking_details)
  end

  def nullable_sort_columns
    %i[external_id journal_external_id]
  end

  def sort_sql(column)
    case column
    when :id, :order_date, :external_id, :journal_external_id then "orders.#{column}"
    when :status then status_text_sql
    else "LOWER(#{text_sql(column)})"
    end
  end

  def text_sql(column)
    case column
    when :id then "orders.id::text"
    when :county then "COALESCE(order_organizations.county, '')"
    when :organization then "order_organizations.name"
    when :order_date then "to_char(orders.order_date, 'FMMM/FMDD/YYYY')"
    when :status then status_text_sql
    when :external_id, :journal_external_id then external_id_text_sql("orders.#{column}")
    when :tracking_numbers then tracking_numbers_text_sql
    end
  end

  # Matches order.status.titleize.
  def status_text_sql
    whens = Order.statuses.map { |name, value| "WHEN #{Integer(value)} THEN #{Order.connection.quote(name.titleize)}" }
    "(CASE orders.status #{whens.join(' ')} ELSE '' END)"
  end

  def tracking_numbers_text_sql
    <<~SQL.squish
      COALESCE((SELECT string_agg(tracking_details.tracking_number, ' ' ORDER BY tracking_details.id)
                FROM tracking_details WHERE tracking_details.order_id = orders.id),
               'No shipment information')
    SQL
  end
end
