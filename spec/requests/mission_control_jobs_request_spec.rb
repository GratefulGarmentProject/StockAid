require "rails_helper"

# The Mission Control Jobs dashboard, mounted at /jobs. It reads Solid Queue in
# every environment (see config/application.rb), so these specs put jobs
# straight into Solid Queue's tables.
RSpec.describe "Mission Control Jobs dashboard", type: :request do
  let(:failed_job) do
    job = SolidQueue::Job.enqueue(SetupTestJob.new(TestJobRun.create!.id))
    job.ready_execution.destroy!
    job.failed_with(RuntimeError.new("Test failure"))
    job
  end

  let(:failed_jobs_path) { "/jobs/applications/stockaid/failed/jobs" }
  let(:retry_path) { "/jobs/applications/stockaid/jobs/#{failed_job.active_job_id}/retry" }
  let(:discard_path) { "/jobs/applications/stockaid/jobs/#{failed_job.active_job_id}/discard" }

  describe "the link on the Setup & Testing page" do
    it "points to the dashboard" do
      sign_in users(:super_user)
      get setup_path
      # A Turbolinks visit would keep the app's stylesheets and skip the
      # dashboard's own JS, so the button must do a full page load.
      link = Nokogiri::HTML(response.body).at_css(%(a[href="/jobs"]))
      expect(link.text).to eq("Open Jobs Dashboard")
      expect(link["class"]).to eq("btn btn-outline-secondary")
      expect(link["data-turbolinks"]).to eq("false")
    end
  end

  context "when signed out" do
    it "redirects to sign in" do
      get "/jobs"
      expect(URI(response.location).path).to eq("/users/sign_in")
    end

    it "redirects a retry to sign in without retrying" do
      post retry_path
      expect(URI(response.location).path).to eq("/users/sign_in")
      expect(failed_job.reload.failed_execution).to be_present
    end
  end

  shared_examples "blocked" do
    it "can't see the dashboard" do
      expect { get "/jobs" }.to raise_error(ActionController::RoutingError)
    end

    it "can't list failed jobs" do
      expect { get failed_jobs_path }.to raise_error(ActionController::RoutingError)
    end

    it "can't retry a job" do
      expect { post retry_path }.to raise_error(ActionController::RoutingError)
      expect(failed_job.reload.failed_execution).to be_present
    end

    it "can't discard a job" do
      expect { post discard_path }.to raise_error(ActionController::RoutingError)
      expect(SolidQueue::Job.exists?(failed_job.id)).to be(true)
    end
  end

  context "as an organization admin" do
    before { sign_in users(:acme_root) }

    include_examples "blocked"
  end

  context "as an organization member" do
    before { sign_in users(:acme_normal) }

    include_examples "blocked"
  end

  context "as a user with the report role" do
    before do
      user = users(:acme_normal)
      user.update!(role: "report")
      sign_in user
    end

    include_examples "blocked"
  end

  context "as a super admin" do
    before { sign_in users(:super_user) }

    it "shows the queues" do
      failed_job
      SolidQueue::Job.enqueue(SetupTestJob.new(TestJobRun.create!.id))
      get "/jobs"
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("default")
      expect(response.body).to include(%(href="/setup"))
    end

    it "lists failed jobs with their error" do
      failed_job
      get failed_jobs_path
      expect(response).to have_http_status(:ok)
      expect(response.body).to include("SetupTestJob")
      expect(response.body).to include("Test failure")
    end

    it "retries a failed job" do
      post retry_path
      expect(response).to have_http_status(:redirect)
      expect(failed_job.reload.failed_execution).to be_nil
      expect(failed_job.ready_execution).to be_present
    end

    it "discards a failed job" do
      post discard_path
      expect(response).to have_http_status(:redirect)
      expect(SolidQueue::Job.exists?(failed_job.id)).to be(false)
    end
  end
end
