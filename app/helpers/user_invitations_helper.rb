module UserInvitationsHelper
  # The cells of an invitations table row (user_invitations/index), shared by
  # the rendered tables and the closed invitations JSON so both show exactly the
  # same thing.
  def invitation_table_cells(invite)
    [invite.name, invite.email, invite.organization.name, t(invite.role, scope: "role.organization"),
     invite.invited_by.name, invitation_expires_cell(invite)].map { |cell| ERB::Util.html_escape(cell) }
  end

  # A row for the closed invitations JSON, in DataTables' server-side format.
  def invitation_table_json_row(invite)
    invitation_table_cells(invite).each_with_index.to_h { |cell, index| [index, cell] }
                                  .merge(DT_RowClass: row_color_class(invite).to_s)
  end

  def invitation_expires_cell(invite)
    invite.expired? ? tag.strong("EXPIRED") : local_time(invite.expires_at)
  end

  # For sorting the Expires column in the browser: expired invitations last.
  def invitation_expires_sort_value(invite)
    invite.expired? ? 999_999_999_999 : invite.expires_at.to_i
  end

  def nearby_expiration_class(date)
    distance = (Time.zone.now - date).abs

    if distance <= 1.day.to_f
      "text-danger"
    elsif distance <= 3.days.to_f
      "text-warning"
    end
  end

  def row_color_class(invite)
    if invite.expired?
      "text-danger"
    elsif invite.expires_at < Time.zone.now + 1.day
      "table-danger"
    elsif invite.expires_at < Time.zone.now + 5.days
      "table-warning"
    end
  end
end
