require "rails_helper"

RSpec.describe BackupsController, type: :request do
  # ActionController::Live runs actions on another thread, where Devise's
  # sign-in check raised an error instead of redirecting. Rails runs Live
  # actions inline in tests, so the specs below wouldn't catch that.
  it "doesn't use ActionController::Live" do
    expect(described_class.ancestors).not_to include(ActionController::Live)
  end

  def redirected_path
    URI(response.location).path
  end

  describe "GET /backup" do
    it "sends signed-out visitors to sign in" do
      get backup_path
      expect(redirected_path).to eq("/users/sign_in")
    end

    it "turns away signed-out requests for other formats, like scanners probing for backup.zip" do
      get "/backup.zip"
      expect(response).to have_http_status(:unauthorized)
    end

    it "is blocked for users who can't back up" do
      sign_in users(:acme_root)
      expect { get backup_path }.to raise_error(PermissionError)
    end

    context "as a super admin" do
      before { sign_in users(:super_user) }

      it "downloads a SQL dump of the database" do
        get backup_path
        expect(response).to have_http_status(:ok)
        expect(response.headers["Content-Type"]).to eq("application/octet-stream")
        expect(response.headers["Content-Disposition"]).to match(/\Aattachment; filename="backup\.\d{14}\.sql"\z/)
        expect(response.body).to include("PostgreSQL database dump")
        expect(response.body).to include("CREATE TABLE public.orders")
      end

      it "returns to the home page with the error when the backup fails" do
        allow_any_instance_of(Backup).to receive(:backup!)
        allow_any_instance_of(Backup).to receive(:error_message).and_return("Error backing up database!")
        get backup_path
        expect(redirected_path).to eq("/")
        expect(flash[:error]).to eq("Error backing up database!")
      end
    end
  end
end
