require "rails_helper"

RSpec.describe UserInvitationsDataTable do
  let!(:expired_acme) { invitation("Zed Acme", :acme_normal, from: %i[acme acme_root], role: "none", expires_at: 2.days.ago) }
  let!(:soon_foo) { invitation("alpha Foo", :foo_inc_normal, from: %i[foo_inc foo_inc_root], role: "admin", expires_at: 3.days.from_now) }
  let!(:later_acme) { invitation("Mid 50%_x", :super_user, from: %i[acme root], role: "admin", expires_at: 10.days.from_now) }
  let!(:old_acme) { invitation("Old", :used_acme_invite, from: %i[acme acme_root], role: "none", expires_at: 30.days.ago) }

  # from: the organization and who invited them.
  def invitation(name, user, from:, role:, expires_at:)
    organization, invited_by = from
    UserInvitation.create!(name: name, email: users(user).email, organization: organizations(organization),
                           invited_by: users(invited_by), role: role).tap do |invite|
      invite.update_columns(expires_at: expires_at)
    end
  end

  def table(params = {})
    invites = UserInvitation.where(id: [expired_acme, soon_foo, later_acme, old_acme].map(&:id))
    described_class.new(invites, ActionController::Parameters.new(params))
  end

  def sorted_by(column, dir)
    table({ order: { "0" => { column: column.to_s, dir: dir } } }).page
  end

  def searching(value)
    table({ search: { value: value } }).page
  end

  it "has the columns the invitations table shows" do
    expect(table.columns).to eq(%i[name email organization role invited_by expires])
  end

  describe "defaults" do
    it "sorts like the table: soonest expiring first, then expired ones, newest first" do
      expect(table.page).to eq([soon_foo, later_acme, old_acme, expired_acme])
      expect(table.sort_column).to eq(:expires)
      expect(table.sort_direction).to eq("asc")
      expect(table.records_total).to eq(4)
    end

    it "loads the organization and inviter" do
      page = table.page
      expect(page.map { |invite| invite.organization.name }).to eq(["Foo Inc.", "ACME", "ACME", "ACME"])
      expect(page.all? { |invite| invite.association(:invited_by).loaded? }).to be(true)
    end
  end

  describe "sorting" do
    it "sorts by name, ignoring case" do
      expect(sorted_by(0, "asc")).to eq([soon_foo, later_acme, old_acme, expired_acme])
    end

    it "sorts by role as shown" do
      expect(sorted_by(3, "asc")).to eq([later_acme, soon_foo, old_acme, expired_acme])
    end

    it "sorts by who invited them" do
      expect(sorted_by(4, "asc")).to eq([old_acme, expired_acme, soon_foo, later_acme])
    end

    it "sorts expired invitations after the rest" do
      expect(sorted_by(5, "desc")).to eq([old_acme, expired_acme, later_acme, soon_foo])
    end
  end

  describe "searching" do
    it "matches the shown text, including the role and EXPIRED" do
      expect(searching("expired")).to eq([old_acme, expired_acme])
      expect(searching("admin")).to eq([soon_foo, later_acme])
      expect(searching("foo admin")).to eq([soon_foo])
      expect(searching("\"acme root\"")).to eq([old_acme, expired_acme])
    end

    it "treats % and _ as plain characters" do
      expect(searching("50%_x")).to eq([later_acme])
      expect(searching("50%x")).to be_empty
    end
  end

  describe "paging" do
    it "returns the requested slice and never everything" do
      expect(table({ start: "1", length: "10" }).page).to eq([later_acme, old_acme, expired_acme])
      expect(table({ length: "-1" }).length).to eq(50)
    end
  end
end
