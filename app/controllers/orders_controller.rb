class OrdersController < ApplicationController
  require_permission :can_sync_orders?, only: %i[sync resync_journal_line_items]
  active_tab "orders"

  def index
    @orders = current_user.orders_with_access
  end

  # The HTML page includes the first page of orders. After that, DataTables
  # loads each page from the JSON, which searches, sorts and pages in the database.
  def closed
    respond_to do |format|
      format.html { @closed_orders_table = first_page_orders_table(current_user.closed_orders_with_access, closed_external_ids?) }
      format.json { render json: orders_json(current_user.closed_orders_with_access, closed_external_ids?) }
    end
  end

  def rejected
    Organization.unscoped do
      @orders = current_user.rejected_orders_with_access.to_a
    end
  end

  # Like closed: the first page in the HTML, later pages from the JSON.
  def canceled
    respond_to do |format|
      format.html { @canceled_orders_table = first_page_orders_table(current_user.canceled_orders_with_access, false) }
      format.json { render json: orders_json(current_user.canceled_orders_with_access, false) }
    end
  end

  def new
    @order = Order.new status: :select_items
    render "orders/status/select_items"
  end

  def create
    order = current_user.create_order(params)
    redirect_to edit_order_path(order)
  end

  def edit
    @order = Order.includes(order_details: %i[item bins]).find(params[:id])

    if current_user.can_edit_order?(@order)
      if Rails.root.join("app/views/orders/status/#{@order.status}.html.erb").exist?
        render "orders/status/#{@order.status}"
      end
    else
      redirect_to orders_path
    end
  end

  def update
    order = current_user.update_order params
    redirect_to edit_order_path(order)
  end

  def sync
    order = current_user.sync_order(params)
    redirect_to edit_order_path(order)
  end

  def resync_journal_line_items
    order, success = current_user.resync_order_journal_line_items(params)

    if success
      redirect_to edit_order_path(order), flash: { success: "Successfully resynced journal line items" }
    else
      redirect_to edit_order_path(order), flash: { error: "Failed to resync journal line items, please check NetSuite errors" }
    end
  end

  def survey_answers
    @order = Order.find(params[:id])
    raise PermissionError unless current_user.can_view_survey_answers?(@order)
  end

  private

  # Closed orders show the NetSuite Ext Id columns to those who can sync them.
  def closed_external_ids?
    current_user.can_sync_orders?
  end

  def first_page_orders_table(orders, show_external_ids)
    length = OrdersDataTable.page_length(cookies[OrdersDataTable::PAGE_LENGTH_COOKIE])
    orders_table(orders, { length: length }, show_external_ids)
  end

  # Loads everything the table shows, including orders of deleted organizations.
  def orders_table(orders, table_params, show_external_ids)
    Organization.unscoped do
      OrdersDataTable.new(orders, table_params, show_external_ids: show_external_ids).tap do |table|
        table.records_total
        table.records_filtered
        table.page
      end
    end
  end

  def orders_json(orders, show_external_ids)
    table = orders_table(orders, params, show_external_ids)

    {
      draw: table.draw,
      recordsTotal: table.records_total,
      recordsFiltered: table.records_filtered,
      data: table.page.map { |order| helpers.order_table_json_row(order, show_external_ids: show_external_ids) }
    }
  end
end
