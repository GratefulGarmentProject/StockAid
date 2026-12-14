require "rails_helper"

RSpec.describe UserInvitationsController, type: :request do
  let(:super_admin) { users(:root) }

  before { sign_in super_admin }

  describe "#open" do
    it "renders ok" do
      get open_user_invitations_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "#closed" do
    let(:closed_names) { UserInvitation.where(email: User.select(:email)).order(:expires_at).pluck(:name) }

    def closed_json(params = {})
      get closed_user_invitations_path(format: :json), params: params
      expect(response).to have_http_status(:ok)
      response.parsed_body
    end

    def closed_table
      Nokogiri::HTML(response.body).at_css("table.data-table")
    end

    def normalized_html(html)
      Nokogiri::HTML.fragment(html.strip).to_html
    end

    it "renders ok" do
      get closed_user_invitations_path
      expect(response).to have_http_status(:ok)
    end

    it "renders the first page, matching the JSON, with what DataTables needs for later pages" do
      get closed_user_invitations_path
      table = closed_table

      expect(table["data-server-side-url"]).to eq(closed_user_invitations_path(format: :json))
      expect(JSON.parse(table["data-deferred-counts"])).to eq([closed_names.size, closed_names.size])
      expect(table["data-page-length"]).to eq("50")
      expect(JSON.parse(table["data-page-lengths"])).to eq([10, 25, 50, 100])
      expect(table["data-page-length-cookie"]).to eq("datatable-server-side-length")
      expect(table.at_css("thead th.sort-asc").text).to eq("Expires")

      rows = table.css("tbody tr")
      json_rows = closed_json(length: "50")["data"]
      expect(closed_names).to include("Used Acme Invite", "Used Foo Invite")
      expect(rows.map { |row| row.at_css("td").text }).to eq(closed_names)
      expect(rows.size).to eq(json_rows.size)
      rows.zip(json_rows).each do |row, json_row|
        expect(row["class"]).to eq(json_row["DT_RowClass"])
        expect(row.css("td").map { |cell| normalized_html(cell.inner_html) })
          .to eq(json_row.except("DT_RowClass").values.map { |cell| normalized_html(cell) })
      end
    end

    it "returns a page in DataTables' format, with the row's color and EXPIRED shown" do
      user_invitations(:used_acme_invite).update_columns(expires_at: 1.day.ago)
      json = closed_json(draw: "2", search: { value: "\"Used Acme\"" })

      expect(json["draw"]).to eq(2)
      expect(json["recordsTotal"]).to eq(closed_names.size)
      expect(json["recordsFiltered"]).to eq(1)
      row = json["data"].sole
      expect(row.except("DT_RowClass").values).to eq(["Used Acme Invite", "used_acme_invite@stockaid-acme-domain.com",
                                                      "ACME", "Normal", "Acme Root", "<strong>EXPIRED</strong>"])
      expect(row["DT_RowClass"]).to eq("text-danger")
    end

    it "responds normally to malformed DataTables parameters and never returns everything" do
      json = closed_json(search: "foo", draw: { x: "1" }, start: "99999999999999999999999", order: "abc")
      expect(json["draw"]).to eq(0)
      expect(json["data"]).to eq([])
      expect(closed_json(length: "-1")["data"].size).to eq([closed_names.size, 50].min)
    end

    context "as an org admin" do
      before { sign_in users(:acme_root) }

      it "returns only their organizations' closed invitations" do
        json = closed_json
        expect(json["recordsTotal"]).to eq(1)
        expect(json["data"].map { |row| row["0"] }).to eq(["Used Acme Invite"])
      end
    end

    context "as a member" do
      before { sign_in users(:acme_normal) }

      it "is not allowed, for the page or the JSON" do
        expect { get closed_user_invitations_path }.to raise_error(PermissionError)

        sign_in users(:acme_normal)
        expect { get closed_user_invitations_path(format: :json) }.to raise_error(PermissionError)
      end
    end
  end

  describe "#open" do
    it "still loads every open invitation in the browser" do
      get open_user_invitations_path
      table = Nokogiri::HTML(response.body).at_css("table.data-table")

      expect(table["data-server-side-url"]).to be_nil
      expect(table.css("tbody tr").size).to eq(UserInvitation.where.not(email: User.select(:email)).count)
      expect(table.css("tbody td[data-sort]").size).to eq(table.css("tbody tr").size)
    end
  end

  describe "#new" do
    it "renders ok" do
      get new_user_invitation_path
      expect(response).to have_http_status(:ok)
    end
  end

  describe "#create" do
    it "creates an invitation and redirects" do
      post user_invitations_path, params: {
        user: {
          organization_id: organizations(:acme).id,
          name: "New Invitee",
          email: "new_invitee_unique@test.example.com",
          role: "none"
        }
      }
      expect(response).to redirect_to(users_path)
    end

    def invite(role)
      post user_invitations_path, params: {
        user: { organization_id: organizations(:acme).id, name: "Role Invitee", email: "role_invitee@test.example.com", role: role }
      }
    end

    it "invites with an organization role the form offers" do
      invite("admin")
      expect(UserInvitation.find_by(email: "role_invitee@test.example.com").role).to eq("admin")
    end

    it "rejects an organization role the app doesn't have" do
      expect { invite("root") }.to raise_error(PermissionError)
      expect(UserInvitation.find_by(email: "role_invitee@test.example.com")).to be_nil
    end
  end

  describe "#show (no auth required)" do
    let(:invite) { user_invitations(:acme_invite) }

    it "renders ok with valid token" do
      get user_invitation_path(invite), params: {
        auth_token: invite.auth_token,
        email: invite.email
      }
      expect(response).to have_http_status(:ok)
    end
  end

  describe "UserInvitation model" do
    it ".for_organization returns invitations for the given organization" do
      result = UserInvitation.for_organization(organizations(:acme))
      expect(result).to be_an(ActiveRecord::Relation)
    end
  end

  describe "#update (no auth required)" do
    let(:invite) { user_invitations(:acme_invite) }

    it "converts the invitation to a user and redirects" do
      patch user_invitation_path(invite), params: {
        auth_token: invite.auth_token,
        user: {
          name: invite.name,
          email: invite.email,
          primary_number: "(408) 555-7777",
          password: "SecurePass123!",
          password_confirmation: "SecurePass123!"
        }
      }
      expect(response).to have_http_status(:found)
    end
  end
end
