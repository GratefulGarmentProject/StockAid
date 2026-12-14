class UserInvitationsController < ApplicationController
  active_tab "users"
  no_login only: %i[show update]
  require_permission :can_invite_user?, except: %i[show update]

  def new
    @user = User.new
    @user = User.find params[:user] if params[:user]
  end

  def create
    current_user.invite_user params
    redirect_to users_path
  rescue ActiveRecord::RecordInvalid => e
    @user = e.record.user
    @error_record = e.record
    render :new
  end

  def open
    @invites = UserInvitation.open_for_organization(current_user)

    render :index
  end

  # The HTML page includes the first page of invitations. After that, DataTables
  # loads each page from the JSON, which searches, sorts and pages in the database.
  def closed
    respond_to do |format|
      format.html do
        @closed_invitations_table =
          closed_invitations_table(length: UserInvitationsDataTable.page_length(cookies[UserInvitationsDataTable::PAGE_LENGTH_COOKIE]))
        render :index
      end

      format.json { render json: closed_invitations_json }
    end
  end

  def show
    @invite = UserInvitation.find_and_check(params)
  end

  def update
    UserInvitation.convert_to_user(params)
    redirect_to :root
  end

  private

  # Loads everything the table shows.
  def closed_invitations_table(table_params)
    UserInvitationsDataTable.new(UserInvitation.closed_for_organization(current_user), table_params).tap do |table|
      table.records_total
      table.records_filtered
      table.page
    end
  end

  def closed_invitations_json
    table = closed_invitations_table(params)

    {
      draw: table.draw,
      recordsTotal: table.records_total,
      recordsFiltered: table.records_filtered,
      data: table.page.map { |invite| helpers.invitation_table_json_row(invite) }
    }
  end
end
