# The user invitations table (Closed Invitations), sorted, searched and paged in
# the database. See ServerSideDataTable for what matches the browser's
# DataTables. Like the table in the browser, it sorts by expiration by default:
# soonest first, with expired invitations last.
#
# One difference from the browser: an unexpired invitation's expiration is
# shown in the viewer's time zone by JavaScript, so it can't be searched.
# "EXPIRED" can.
class UserInvitationsDataTable < ServerSideDataTable
  def initialize(invitations, params)
    super(invitations, params, columns: %i[name email organization role invited_by expires])
    @now = Time.zone.now
  end

  private

  def default_sort
    [:expires, "asc"]
  end

  # Aliased so they can't clash with joins already in the invitations relation.
  def joined
    @records.joins("INNER JOIN organizations invitation_organizations " \
                   "ON invitation_organizations.id = user_invitations.organization_id")
            .joins("INNER JOIN users invitation_inviters ON invitation_inviters.id = user_invitations.invited_by_id")
  end

  def load_page(ids)
    UserInvitation.where(id: ids).includes(:organization, :invited_by)
  end

  def sort_sql(column)
    case column
    when :role then text_sql(column)
    # Expired invitations sort as if they expire last.
    when :expires then "(CASE WHEN #{expired_sql} THEN 'infinity'::timestamp ELSE user_invitations.expires_at END)"
    else "LOWER(#{text_sql(column)})"
    end
  end

  def text_sql(column)
    case column
    when :name, :email then "user_invitations.#{column}"
    when :organization then "invitation_organizations.name"
    when :role then role_text_sql
    when :invited_by then "invitation_inviters.name"
    when :expires then "(CASE WHEN #{expired_sql} THEN 'EXPIRED' ELSE '' END)"
    end
  end

  # Matches invite.expired?.
  def expired_sql
    "user_invitations.expires_at < #{UserInvitation.connection.quote(@now)}"
  end

  # Matches t(invite.role, scope: "role.organization").
  def role_text_sql
    whens = I18n.t("role.organization").map do |role, label|
      "WHEN #{UserInvitation.connection.quote(role.to_s)} THEN #{UserInvitation.connection.quote(label)}"
    end
    "(CASE user_invitations.role #{whens.join(' ')} ELSE user_invitations.role END)"
  end
end
