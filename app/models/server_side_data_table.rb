# Sorting, searching and paging a table in the database instead of the browser,
# following DataTables' server-side protocol
# (https://datatables.net/manual/server-side). Matches what DataTables did with
# every row loaded in the browser:
#
# - Search: every word (or "quoted phrase") must appear, ignoring case,
#   somewhere in the row's visible text. Only the first MAX_SEARCH_TERMS
#   distinct terms are used, because each one adds a condition to the query.
# - Sorting: by any one column, defaulting to the newest record first.
# - Paging: start and length. Only PAGE_LENGTHS are allowed; anything else,
#   including DataTables' -1 ("All"), uses the default.
#
# Subclasses list their columns and say how each one is shown as text
# (text_sql), sorted (sort_sql) and loaded for a page (load_page).
class ServerSideDataTable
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

  # records: the records this user can see in this table.
  # params: the DataTables request parameters. They come from the browser, so
  # anything with an unexpected shape or value falls back to a default.
  def initialize(records, params, columns:)
    @records = records.unscope(:includes)
    @params = params.respond_to?(:to_unsafe_h) ? params.to_unsafe_h : params.to_h.with_indifferent_access
    @columns = columns
  end

  def draw
    @params[:draw].to_s.to_i
  end

  def records_total
    @records_total ||= @records.count
  end

  def records_filtered
    @records_filtered ||= filtered.count
  end

  # The records on the requested page, sorted, with what the table shows loaded.
  def page
    @page ||= begin
      ids = filtered.reorder(Arel.sql(order_clause)).offset(start).limit(length).pluck(:id)
      records_by_id = load_page(ids).index_by(&:id)
      ids.map { |id| records_by_id[id] }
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

  # An unknown column falls back to the default sort (newest record first,
  # unless the table says otherwise).
  def sort_column
    requested_sort_column || default_sort.first
  end

  def sort_direction
    return default_sort.last unless requested_sort_column

    order_param[:dir].to_s.casecmp?("asc") ? "asc" : "desc"
  end

  private

  def table_name
    @records.klass.table_name
  end

  # The column and direction used when the request doesn't name a known column.
  # It must match the table's first sort in the browser (th.sort-asc or
  # th.sort-desc, otherwise the first column descending), so the first page
  # rendered in the HTML is the one DataTables expects.
  def default_sort
    [:id, "desc"]
  end

  # The relation with whatever text_sql needs joined. Subclasses override it.
  def joined
    @records
  end

  # Loads the records with these ids, with what the table shows.
  def load_page(ids)
    @records.klass.where(id: ids)
  end

  # Columns whose empty values sort with the smallest ones, like empty text does.
  def nullable_sort_columns
    []
  end

  def search_value
    search = @params[:search]
    search.is_a?(Hash) ? search[:value].to_s : ""
  end

  def requested_sort_column
    index = order_param&.dig(:column).to_s
    column = columns[index.to_i] if index.match?(/\A\d+\z/)
    column unless unsortable_columns.include?(column)
  end

  # Columns with nothing to sort or search, like buttons (th data-orderable="false").
  def unsortable_columns
    []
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
      relation.where(Arel.sql(row_text_sql).matches("%#{ApplicationRecord.sanitize_sql_like(term)}%"))
    end
  end

  # The record id breaks ties so paging is stable.
  def order_clause
    "#{sort_sql(sort_column)} #{sort_direction.upcase}#{nulls_clause}, #{table_name}.id DESC"
  end

  def nulls_clause
    return "" unless nullable_sort_columns.include?(sort_column)

    sort_direction == "asc" ? " NULLS FIRST" : " NULLS LAST"
  end

  # The row's text as the table shows it, for searching.
  def row_text_sql
    "concat_ws(' ', #{(columns - unsortable_columns).map { |column| text_sql(column) }.join(', ')})"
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
end
