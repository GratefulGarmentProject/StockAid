# Sorting, searching and paging for an orders table in the database instead of
# the browser, following DataTables' server-side protocol
# (https://datatables.net/manual/server-side). Matches what DataTables did with
# every row loaded in the browser:
#
# - Search: every word (or "quoted phrase") must appear, ignoring case,
#   somewhere in the row's visible text. Only the first MAX_SEARCH_TERMS
#   distinct terms are used, because each one adds a condition to the query.
# - Sorting: by any one column, defaulting to newest order number first.
# - Paging: start and length. Only PAGE_LENGTHS are allowed; anything else,
#   including DataTables' -1 ("All"), uses the default.
class OrdersDataTable
  PAGE_LENGTHS = [10, 25, 50, 100].freeze
  MAX_SEARCH_TERMS = 10
  DEFAULT_PAGE_LENGTH = 50
  # The browser saves the chosen page length here, so the server can render the
  # first page at that length.
  PAGE_LENGTH_COOKIE = "datatable-server-side-length".freeze

  attr_reader :columns

  def self.page_length(value)
    length = value.to_s.to_i
    PAGE_LENGTHS.include?(length) ? length : DEFAULT_PAGE_LENGTH
  end

  # orders: the orders this user can see in this table (any statuses).
  # params: the DataTables request parameters. They come from the browser, so
  # anything with an unexpected shape or value falls back to a default.
  # show_external_ids: whether the NetSuite Ext Id columns are shown.
  def initialize(orders, params, show_external_ids:)
    @orders = orders.unscope(:includes)
    @params = params.respond_to?(:to_unsafe_h) ? params.to_unsafe_h : params.to_h.with_indifferent_access
    @columns = %i[id county organization order_date status]
    @columns += %i[external_id journal_external_id] if show_external_ids
    @columns << :tracking_numbers
  end

  def draw
    @params[:draw].to_s.to_i
  end

  def records_total
    @records_total ||= @orders.count
  end

  def records_filtered
    @records_filtered ||= filtered.count
  end

  # The orders on the requested page, sorted, with what the table shows loaded.
  def page
    @page ||= Organization.unscoped do
      ids = filtered.reorder(Arel.sql(order_clause)).offset(start).limit(length).pluck(:id)
      orders_by_id = Order.where(id: ids).includes(:organization, :tracking_details).index_by(&:id)
      ids.map { |id| orders_by_id[id] }
    end
  end

  def search_terms
    @search_terms ||= search_value.scan(/"([^"]*)"|(\S+)/).map { |phrase, word| phrase || word }
                                  .compact_blank.uniq.first(MAX_SEARCH_TERMS)
  end

  # Past the last row is an empty page; capping it there also keeps huge values
  # out of the query.
  def start
    @params[:start].to_s.to_i.clamp(0, records_filtered)
  end

  def length
    self.class.page_length(@params[:length])
  end

  # An unknown column falls back to the default sort: newest order number first.
  def sort_column
    requested_sort_column || :id
  end

  def sort_direction
    return "desc" unless requested_sort_column

    order_param[:dir].to_s.casecmp?("asc") ? "asc" : "desc"
  end

  private

  def search_value
    search = @params[:search]
    search.is_a?(Hash) ? search[:value].to_s : ""
  end

  def requested_sort_column
    index = order_param&.dig(:column).to_s
    columns[index.to_i] if index.match?(/\A\d+\z/)
  end

  # DataTables sends order as {"0" => {column:, dir:}} (or an array); only the
  # first sort column is used.
  def order_param
    order = @params[:order]
    first = order.is_a?(Hash) ? order.values.first : Array(order).first
    first if first.is_a?(Hash)
  end

  # Each term becomes `row text ILIKE '%term%'`. Arel quotes the term, and
  # sanitize_sql_like makes %, _ and \ in it literal.
  def filtered
    @filtered ||= search_terms.inject(joined) do |relation, term|
      relation.where(Arel.sql(row_text_sql).matches("%#{Order.sanitize_sql_like(term)}%"))
    end
  end

  # A plain SQL join so orders of deleted organizations are still included. It
  # uses its own alias because a member's orders already join organizations.
  def joined
    @orders.joins("INNER JOIN organizations order_organizations ON order_organizations.id = orders.organization_id")
  end

  def order_clause
    "#{sort_sql(sort_column)} #{sort_direction.upcase}#{nulls_clause}, orders.id DESC"
  end

  # Empty Ext Ids sort with the smallest values, like empty text does.
  def nulls_clause
    return "" unless %i[external_id journal_external_id].include?(sort_column)

    sort_direction == "asc" ? " NULLS FIRST" : " NULLS LAST"
  end

  def sort_sql(column)
    case column
    when :id, :order_date, :external_id, :journal_external_id then "orders.#{column}"
    when :status then status_text_sql
    else "LOWER(#{text_sql(column)})"
    end
  end

  # The row's text as the table shows it, for searching.
  def row_text_sql
    "concat_ws(' ', #{columns.map { |column| text_sql(column) }.join(', ')})"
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

  # Matches what external_id_or_status shows.
  def external_id_text_sql(column)
    <<~SQL.squish
      (CASE #{column}
        WHEN #{NetSuiteIntegration::EXPORT_QUEUED_EXTERNAL_ID} THEN 'Export queued'
        WHEN #{NetSuiteIntegration::EXPORT_IN_PROGRESS_EXTERNAL_ID} THEN 'Export in progress'
        WHEN #{NetSuiteIntegration::EXPORT_FAILED_EXTERNAL_ID} THEN 'Export failed!'
        WHEN #{NetSuiteIntegration::EXPORT_NOT_APPLICABLE_EXTERNAL_ID} THEN 'N/A'
        ELSE COALESCE(#{column}::text, '')
      END)
    SQL
  end

  def tracking_numbers_text_sql
    <<~SQL.squish
      COALESCE((SELECT string_agg(tracking_details.tracking_number, ' ' ORDER BY tracking_details.id)
                FROM tracking_details WHERE tracking_details.order_id = orders.id),
               'No shipment information')
    SQL
  end
end
