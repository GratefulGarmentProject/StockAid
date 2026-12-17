require "rails_helper"

RSpec.describe OrdersController, type: :request do
  let(:super_admin) { users(:root) }

  before { sign_in super_admin }

  describe "#index" do
    it "renders ok" do
      get orders_path
      expect(response).to have_http_status(:ok)
    end

    context "as org user (non-super-admin)" do
      before { sign_in users(:acme_root) }

      it "renders ok and uses non-super-admin path" do
        get orders_path
        expect(response).to have_http_status(:ok)
      end
    end
  end

  describe "#closed" do
    let(:closed_ids) { Order.where(status: :closed).order(id: :desc).pluck(:id) }
    let(:acme_closed) do
      Order.create!(organization: organizations(:acme), user: users(:root), order_date: Time.zone.parse("2026-02-03"),
                    status: :closed, ship_to_name: "Acme Receiving", ship_to_address: "1 Acme Way").tap do |order|
        order.tracking_details.create!(tracking_number: "1Z999", shipping_carrier: :UPS)
      end
    end

    def closed_json(params = {})
      get closed_orders_path(format: :json), params: params
      expect(response).to have_http_status(:ok)
      response.parsed_body
    end

    it "renders ok" do
      get closed_orders_path
      expect(response).to have_http_status(:ok)
    end

    def closed_table
      Nokogiri::HTML(response.body).at_css("table.data-table")
    end

    it "renders the first page, matching the JSON, with what DataTables needs for later pages" do
      acme_closed
      get closed_orders_path
      table = closed_table

      expect(table["data-server-side-url"]).to eq(closed_orders_path(format: :json))
      expect(JSON.parse(table["data-deferred-counts"])).to eq([closed_ids.size, closed_ids.size])
      expect(table["data-page-length"]).to eq("50")
      expect(JSON.parse(table["data-page-lengths"])).to eq([10, 25, 50, 100])
      expect(table["data-page-length-cookie"]).to eq("datatable-server-side-length")
      expect(table.css("thead th").map(&:text)).to include("Ext Id", "Journal Ext Id")

      rows = table.css("tbody tr")
      expect(rows.map { |row| row["data-order-id"].to_i }).to eq(closed_ids.first(50))

      json_row = closed_json(length: "50")["data"].first
      expect(rows.first["data-href"]).to eq(json_row["DT_RowAttr"]["data-href"])
      expect(rows.first.css("td").map(&:inner_html)).to eq(json_row.except("DT_RowClass", "DT_RowAttr").values)
    end

    it "renders the first page at the saved page length, ignoring lengths the table doesn't offer" do
      cookies[OrdersDataTable::PAGE_LENGTH_COOKIE] = "10"
      get closed_orders_path
      expect(closed_table["data-page-length"]).to eq("10")
      expect(closed_table.css("tbody tr").size).to eq([closed_ids.size, 10].min)

      cookies[OrdersDataTable::PAGE_LENGTH_COOKIE] = "-1"
      get closed_orders_path
      expect(closed_table["data-page-length"]).to eq("50")
    end

    it "returns a page of closed orders in DataTables' format, newest first" do
      acme_closed
      json = closed_json(draw: "3", start: "1", length: "10")

      expect(json["draw"]).to eq(3)
      expect(json["recordsTotal"]).to eq(closed_ids.size)
      expect(json["recordsFiltered"]).to eq(closed_ids.size)
      expect(json["data"].map { |row| row["DT_RowAttr"]["data-order-id"] }).to eq(closed_ids.drop(1).first(10))
    end

    it "builds each row like the rendered table, including the Ext Id columns" do
      acme_closed.update_columns(external_id: -3)
      row = closed_json(search: { value: "1Z999" })["data"].sole

      expect(row["DT_RowClass"]).to eq("order")
      expect(row["DT_RowAttr"]).to eq("data-order-id" => acme_closed.id,
                                      "data-href" => edit_order_path(acme_closed, redirect_to: "orders"))
      expect(row.except("DT_RowClass", "DT_RowAttr").keys).to eq(%w[0 1 2 3 4 5 6 7])
      expect(row.values_at("0", "1", "2", "3", "4")).to eq([acme_closed.id.to_s, "Santa Clara", "ACME", "2/3/2026", "Closed"])
      expect(row["5"]).to include("Export failed!")
      expect(row["6"]).to eq("")
      expect(row["7"]).to include(">1Z999</a>")
    end

    it "includes orders of deleted organizations" do
      org = organizations(:closed_order_org)
      org_closed_count = Order.where(status: :closed, organization_id: org.id).count
      org.update_columns(deleted_at: 1.day.ago)
      json = closed_json(search: { value: "\"#{org.name}\"" })

      expect(org_closed_count).to be > 0
      expect(json["recordsFiltered"]).to eq(org_closed_count)
      expect(json["data"].map { |row| row["2"] }.uniq).to eq([org.name])
    end

    it "responds normally to malformed DataTables parameters" do
      json = closed_json(search: "foo", draw: { x: "1" }, start: "99999999999999999999999", order: "abc")
      expect(json["draw"]).to eq(0)
      expect(json["data"]).to eq([])
    end

    it "never returns every order, even when asked for all of them" do
      json = closed_json(length: "-1")
      expect(json["data"].size).to eq([closed_ids.size, OrdersDataTable::DEFAULT_PAGE_LENGTH].min)
    end

    context "as org user (non-super-admin)" do
      before { sign_in users(:acme_root) }

      it "renders ok and uses non-super-admin path" do
        get closed_orders_path
        expect(response).to have_http_status(:ok)
      end

      it "renders the table without the Ext Id columns" do
        get closed_orders_path
        headers = Nokogiri::HTML(response.body).css("table.data-table thead th").map(&:text)
        expect(headers).not_to include("Ext Id")
      end

      it "returns only their organizations' closed orders, without the Ext Id columns" do
        acme_closed
        acme_closed_ids = Order.where(status: :closed, organization: organizations(:acme)).order(id: :desc).pluck(:id)
        json = closed_json

        expect(closed_ids.size).to be > acme_closed_ids.size
        expect(json["recordsTotal"]).to eq(acme_closed_ids.size)
        expect(json["data"].map { |row| row["DT_RowAttr"]["data-order-id"] }).to eq(acme_closed_ids)
        row = json["data"].first
        expect(row["DT_RowAttr"]["data-order-id"]).to eq(acme_closed.id)
        expect(row.except("DT_RowClass", "DT_RowAttr").keys).to eq(%w[0 1 2 3 4 5])
        expect(row["5"]).to include(">1Z999</a>")
      end
    end
  end

  describe "#rejected" do
    it "renders ok" do
      get rejected_orders_path
      expect(response).to have_http_status(:ok)
    end

    context "as org user (non-super-admin)" do
      before { sign_in users(:acme_root) }

      it "renders ok and uses non-super-admin path" do
        get rejected_orders_path
        expect(response).to have_http_status(:ok)
      end
    end
  end

  describe "#canceled" do
    let(:canceled_ids) { Order.where(status: :canceled).order(id: :desc).pluck(:id) }
    let!(:acme_canceled) do
      Order.create!(organization: organizations(:acme), user: users(:root), order_date: Time.zone.parse("2026-04-05"),
                    status: :canceled, ship_to_name: "Acme Receiving", ship_to_address: "1 Acme Way")
    end
    let!(:foo_canceled) do
      Order.create!(organization: organizations(:foo_inc), user: users(:root), order_date: Time.zone.parse("2026-04-06"),
                    status: :canceled, ship_to_name: "Foo Receiving", ship_to_address: "1 Foo Way")
    end

    def canceled_json(params = {})
      get canceled_orders_path(format: :json), params: params
      expect(response).to have_http_status(:ok)
      response.parsed_body
    end

    def canceled_table
      Nokogiri::HTML(response.body).at_css("table.data-table")
    end

    it "renders ok" do
      get canceled_orders_path
      expect(response).to have_http_status(:ok)
    end

    it "renders the first page, matching the JSON, with what DataTables needs for later pages" do
      get canceled_orders_path
      table = canceled_table

      expect(table["data-server-side-url"]).to eq(canceled_orders_path(format: :json))
      expect(JSON.parse(table["data-deferred-counts"])).to eq([canceled_ids.size, canceled_ids.size])
      expect(table["data-page-length"]).to eq("50")
      expect(JSON.parse(table["data-page-lengths"])).to eq([10, 25, 50, 100])
      expect(table["data-page-length-cookie"]).to eq("datatable-server-side-length")
      expect(table.css("thead th").map(&:text)).not_to include("Ext Id")

      rows = table.css("tbody tr")
      expect(rows.map { |row| row["data-order-id"].to_i }).to eq(canceled_ids.first(50))

      json_rows = canceled_json(length: "50")["data"]
      expect(rows.size).to eq(json_rows.size)
      rows.zip(json_rows).each do |row, json_row|
        expect(row["data-href"]).to eq(json_row["DT_RowAttr"]["data-href"])
        expect(row.css("td").map(&:inner_html)).to eq(json_row.except("DT_RowClass", "DT_RowAttr").values)
      end
    end

    it "returns a page of canceled orders in DataTables' format, newest first, without the Ext Id columns" do
      json = canceled_json(draw: "5", start: "1", length: "10")

      expect(json["draw"]).to eq(5)
      expect(json["recordsTotal"]).to eq(canceled_ids.size)
      expect(json["data"].map { |row| row["DT_RowAttr"]["data-order-id"] }).to eq(canceled_ids.drop(1).first(10))

      row = canceled_json(search: { value: "\"Foo Inc.\" 4/6/2026" })["data"].sole
      expect(row.except("DT_RowClass", "DT_RowAttr").values)
        .to eq([foo_canceled.id.to_s, "Santa Clara", "Foo Inc.", "4/6/2026", "Canceled", "No shipment information"])
    end

    it "responds normally to malformed DataTables parameters and never returns everything" do
      json = canceled_json(search: "foo", draw: { x: "1" }, start: "99999999999999999999999", order: "abc")
      expect(json["draw"]).to eq(0)
      expect(json["data"]).to eq([])
      expect(canceled_json(length: "-1")["data"].size).to eq([canceled_ids.size, 50].min)
    end

    context "as org user (non-super-admin)" do
      before { sign_in users(:acme_root) }

      it "renders ok and uses non-super-admin path" do
        get canceled_orders_path
        expect(response).to have_http_status(:ok)
      end

      it "returns only their organizations' canceled orders" do
        acme_ids = Order.where(status: :canceled, organization: organizations(:acme)).order(id: :desc).pluck(:id)
        json = canceled_json

        expect(acme_ids).to include(acme_canceled.id)
        expect(json["recordsTotal"]).to eq(acme_ids.size)
        expect(json["data"].map { |row| row["DT_RowAttr"]["data-order-id"] }).to eq(acme_ids)
      end
    end
  end

  describe "#new" do
    it "renders ok" do
      get new_order_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "#create" do
    it "creates an order and redirects to edit" do
      post orders_path, params: { order: { organization_id: organizations(:acme).id } }
      expect(response).to have_http_status(:found)
      order = Order.order(:id).last
      expect(response).to redirect_to(edit_order_path(order))
    end
  end

  describe "#edit" do
    it "renders ok for an open order" do
      get edit_order_path(orders(:open_order))
      expect(response).to have_http_status(:ok)
    end

    it "renders the select_items status view for a select_items order" do
      order = Order.create!(
        organization: organizations(:acme),
        user: super_admin,
        order_date: Time.zone.now,
        status: :select_items,
        ship_to_name: "Select Items Test",
        ship_to_address: "123 Select St."
      )
      get edit_order_path(order)
      expect(response).to have_http_status(:ok)
    end

    %w[select_ship_to confirm_order].each do |status|
      it "renders the #{status} status view" do
        order = orders(:unsynced_order)
        order.update_column(:status, Order.statuses[status])
        get edit_order_path(order)
        expect(response).to have_http_status(:ok)
        expect(response.body).to include(%(value="#{status == 'select_ship_to' ? 'confirm_ship_to' : 'submit_order'}"))
      end
    end

    it "renders the reject modal for a pending order" do
      get edit_order_path(orders(:pending_order))
      expect(response).to have_http_status(:ok)
      expect(response.body).to include('id="reject-modal"')
    end

    it "renders the read-only order table for a received order" do
      order = orders(:received_order_with_order_details)
      get edit_order_path(order)
      expect(response).to have_http_status(:ok)
      order.order_details.each do |detail|
        expect(response.body).to include(CGI.escapeHTML(detail.item.description))
      end
    end

    context "with a non-super user" do
      before { sign_in users(:acme_root) }

      it "redirects non-admins away from orders they can't edit" do
        get edit_order_path(orders(:open_order))
        expect(response).to redirect_to(orders_path)
      end
    end
  end

  describe "#update" do
    describe "approve" do
      let(:pending_order) { orders(:pending_order) }

      it "approves the order" do
        patch order_path(pending_order), params: { order: { status: "approve" } }
        expect(response).to have_http_status(:found)
        expect(pending_order.reload).to be_approved
      end
    end

    describe "hold (approved → pending)" do
      let(:open_order) { orders(:open_order) }

      it "puts the order on hold" do
        patch order_path(open_order), params: { order: { status: "hold" } }
        expect(response).to have_http_status(:found)
        expect(open_order.reload).to be_pending
      end
    end

    describe "allocate" do
      let(:open_order) { orders(:open_order) }

      it "allocates the order" do
        patch order_path(open_order), params: { order: { status: "allocate" } }
        expect(response).to have_http_status(:found)
        expect(open_order.reload).to be_filled
      end
    end

    describe "ship (filled → shipped)" do
      let(:item) { items(:small_flip_flops) }
      let!(:filled_order) do
        Order.create!(
          organization: organizations(:acme),
          user: super_admin,
          order_date: Time.zone.now,
          status: :filled,
          ship_to_name: "Ship Test",
          ship_to_address: "123 Ship St."
        ).tap { |o| o.order_details.create!(item: item, quantity: 2, value: item.value) }
      end

      it "ships the order and subtracts item quantities" do
        original_qty = item.current_quantity
        patch order_path(filled_order), params: { order: { status: "ship" } }
        expect(response).to have_http_status(:found)
        expect(filled_order.reload).to be_shipped
        expect(item.reload.current_quantity).to eq(original_qty - 2)
      end
    end

    describe "submit_order with order details (confirm_order → pending)" do
      let!(:confirm_order_with_details) do
        Order.create!(
          organization: organizations(:acme),
          user: super_admin,
          order_date: Time.zone.now,
          status: :confirm_order,
          ship_to_name: "Submit Receiver",
          ship_to_address: "123 Submit St."
        ).tap { |o| o.order_details.create!(item: items(:small_flip_flops), quantity: 3, value: 5.0) }
      end

      it "submits and sets requested_quantity on details" do
        patch order_path(confirm_order_with_details), params: { order: { status: "submit_order" } }
        expect(response).to have_http_status(:found)
        expect(confirm_order_with_details.reload).to be_pending
        detail = confirm_order_with_details.order_details.first
        expect(detail.requested_quantity).to eq(3)
      end
    end

    describe "cancel from shipped state" do
      let(:item) { items(:small_flip_flops) }
      let!(:shipped_order) do
        Order.create!(
          organization: organizations(:acme),
          user: super_admin,
          order_date: Time.zone.now,
          status: :shipped,
          ship_to_name: "Cancel Ship",
          ship_to_address: "123 Cancel St."
        ).tap { |o| o.order_details.create!(item: item, quantity: 1, value: item.value) }
      end

      it "restores item quantities when canceling from shipped" do
        original_qty = item.current_quantity
        patch order_path(shipped_order), params: { order: { status: "cancel" } }
        expect(response).to have_http_status(:found)
        expect(shipped_order.reload).to be_canceled
        expect(item.reload.current_quantity).to eq(original_qty + 1)
      end
    end

    describe "confirm_ship_to (select_ship_to → confirm_order)" do
      let!(:select_ship_to_order) do
        Order.create!(
          organization: organizations(:acme),
          user: super_admin,
          order_date: Time.zone.now,
          status: :select_ship_to,
          ship_to_name: "Confirm Ship",
          ship_to_address: "123 Confirm St."
        ).tap { |o| o.order_details.create!(item: items(:small_flip_flops), quantity: 0, value: 5.0) }
      end

      it "transitions to confirm_order and destroys zero-quantity details" do
        expect(select_ship_to_order.order_details.count).to eq(1)
        patch order_path(select_ship_to_order), params: { order: { status: "confirm_ship_to" } }
        expect(response).to have_http_status(:found)
        expect(select_ship_to_order.reload).to be_confirm_order
        expect(select_ship_to_order.order_details.count).to eq(0)
      end
    end

    describe "cancel without survey" do
      let(:open_order) { orders(:open_order) }

      it "cancels the order" do
        patch order_path(open_order), params: { order: { status: "cancel" } }
        expect(response).to have_http_status(:found)
        expect(open_order.reload).to be_canceled
      end
    end

    describe "update ship_to_name" do
      let(:open_order) { orders(:open_order) }

      it "updates and redirects to edit" do
        patch order_path(open_order), params: { order: { ship_to_name: "Updated Receiver" } }
        expect(response).to have_http_status(:found)
        expect(open_order.reload.ship_to_name).to eq("Updated Receiver")
      end
    end

    describe "update notes" do
      let(:open_order) { orders(:open_order) }

      it "updates notes and redirects" do
        patch order_path(open_order), params: { order: { notes: "Updated notes text" } }
        expect(response).to have_http_status(:found)
        expect(open_order.reload.notes).to eq("Updated notes text")
      end
    end

    describe "update ship_to_address" do
      let(:open_order) { orders(:open_order) }

      it "updates address and redirects" do
        patch order_path(open_order), params: { order: { ship_to_address: "456 New Address Ave" } }
        expect(response).to have_http_status(:found)
        expect(open_order.reload.ship_to_address).to eq("456 New Address Ave")
      end
    end

    describe "update with tracking_details" do
      let(:open_order) { orders(:open_order) }

      it "adds tracking details and redirects" do
        patch order_path(open_order), params: {
          order: {
            tracking_details: {
              tracking_number: ["TRACK12345"],
              shipping_carrier: ["1"]
            }
          }
        }
        expect(response).to have_http_status(:found)
        expect(open_order.reload.tracking_details.count).to be >= 1
      end
    end

    describe "update with order_details" do
      let(:item1) { items(:small_flip_flops) }
      let(:item2) { items(:medium_flip_flops) }
      let!(:order_with_details) do
        Order.create!(
          organization: organizations(:acme),
          user: super_admin,
          order_date: Time.zone.now,
          status: :approved,
          ship_to_name: "Detail Receiver",
          ship_to_address: "123 Detail St."
        ).tap do |o|
          o.order_details.create!(item: item1, quantity: 5, value: item1.value)
        end
      end

      it "updates existing details and adds new ones" do
        patch order_path(order_with_details), params: {
          order: {
            order_details: {
              item_id: [item1.id.to_s, item2.id.to_s],
              quantity: %w[3 7]
            }
          }
        }
        expect(response).to have_http_status(:found)
        order_with_details.reload
        detail1 = order_with_details.order_details.find_by(item_id: item1.id)
        expect(detail1.quantity).to eq(3)
        detail2 = order_with_details.order_details.find_by(item_id: item2.id)
        expect(detail2.quantity).to eq(7)
      end
    end

    describe "reject" do
      let(:pending_order) { orders(:pending_order) }

      it "rejects the order and sends an email" do
        allow(OrderMailer).to receive(:order_denied).and_return(double(deliver_now: nil))
        patch order_path(pending_order), params: {
          order: { status: "reject" },
          email: { reason: "Out of stock" }
        }
        expect(response).to have_http_status(:found)
        expect(pending_order.reload).to be_rejected
      end
    end

    describe "submit_order (confirm_order → pending)" do
      let!(:confirm_order) do
        Order.create!(
          organization: organizations(:acme),
          user: super_admin,
          order_date: Time.zone.now,
          status: :confirm_order,
          ship_to_name: "Test Receiver",
          ship_to_address: "123 Test St."
        )
      end

      it "submits and transitions to pending" do
        patch order_path(confirm_order), params: { order: { status: "submit_order" } }
        expect(response).to have_http_status(:found)
        expect(confirm_order.reload).to be_pending
      end
    end

    describe "cancel a confirm_order that requires survey answers" do
      let!(:survey) do
        Survey.create!(title: "Cancellation Test Survey").tap do |s|
          s.survey_revisions.create!(
            title: "v1",
            active: true,
            definition: { "fields" => [{ "type" => "text", "label" => "Test Question" }] }
          )
        end
      end

      let!(:order) do
        programs(:resource_closets).surveys << survey

        order = Order.create!(
          organization: organizations(:acme),
          user: super_admin,
          order_date: Time.zone.now,
          status: :confirm_order,
          ship_to_name: "Test Receiver",
          ship_to_address: "123 Test St."
        )
        order.order_details.create!(item: items(:small_flip_flops), quantity: 2, value: items(:small_flip_flops).value)
        order
      end

      let(:cancel_params) do
        revision = survey.active_revision
        {
          order: { status: "cancel" },
          # The confirm_order form always submits the revision hidden input even
          # when the Cancel Order button is clicked before filling in answers.
          # This is what the browser actually sends — no :answers key.
          survey_answers: {
            survey.id.to_s => { revision: revision.id.to_s }
          }
        }
      end

      it "cancels the order successfully without raising on missing survey answers" do
        patch order_path(order), params: cancel_params
        expect(response).to have_http_status(:found)
        expect(order.reload).to be_canceled
      end
    end
  end

  describe "#sync" do
    let(:closed_order) { orders(:closed_order) }

    it "syncs the order and enqueues export job" do
      expect do
        post sync_order_path(closed_order)
      end.to have_enqueued_job(ExportOrderJob).with(closed_order.id)
      expect(response).to redirect_to(edit_order_path(closed_order))
    end

    context "with a non-super user" do
      before { sign_in users(:acme_root) }

      it "raises PermissionError" do
        expect { post sync_order_path(closed_order) }.to raise_error(PermissionError)
      end
    end
  end

  describe "#resync_journal_line_items" do
    let(:journal_synced_order) do
      Order.create!(
        organization: organizations(:acme),
        user: users(:root),
        order_date: Time.zone.now,
        status: :closed,
        ship_to_name: "Resync Test",
        ship_to_address: "1 Resync Rd",
        external_id: 99_001,
        journal_external_id: 99_002
      )
    end

    it "resyncs successfully and redirects with success flash" do
      allow_any_instance_of(NetSuiteIntegration::OrderExporter).to receive(:resync_journal_line_items).and_return(true)
      post resync_journal_line_items_order_path(journal_synced_order)
      expect(response).to redirect_to(edit_order_path(journal_synced_order))
      expect(flash[:success]).to be_present
    end

    it "redirects with error flash when resync fails" do
      allow_any_instance_of(NetSuiteIntegration::OrderExporter).to receive(:resync_journal_line_items).and_return(false)
      post resync_journal_line_items_order_path(journal_synced_order)
      expect(response).to redirect_to(edit_order_path(journal_synced_order))
      expect(flash[:error]).to be_present
    end
  end

  describe "#survey_answers" do
    it "renders ok" do
      get survey_answers_order_path(orders(:open_order))
      expect(response).to have_http_status(:ok)
    end
  end

  describe "#update with survey_answers (non-cancel)" do
    let(:open_order) { orders(:open_order) }
    let(:survey) { surveys(:active_survey) }

    it "updates order and saves survey answers without error" do
      revision = survey.active_revision
      patch order_path(open_order), params: {
        order: { ship_to_name: "Updated via Survey Test", status: "" },
        survey_answers: {
          survey.id.to_s => {
            revision: revision.id.to_s,
            answers: { "0" => "survey answer text" }
          }
        }
      }
      expect(response).to have_http_status(:found)
    end
  end
end
