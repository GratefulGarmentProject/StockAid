require "rails_helper"

RSpec.describe SetupController, type: :request do
  describe "the Setup & Testing link" do
    it "is in the user menu for super admins" do
      sign_in users(:super_user)
      get root_path
      expect(response.body).to include("Setup &amp; Testing")
    end

    it "is hidden from other users" do
      sign_in users(:acme_root)
      get root_path
      expect(response).to have_http_status(:ok)
      expect(response.body).not_to include("Setup &amp; Testing")
    end
  end

  describe "permission check" do
    before { sign_in users(:acme_root) }

    it "blocks the page" do
      expect { get setup_path }.to raise_error(PermissionError)
    end

    it "blocks queueing a test job" do
      expect { post test_job_setup_path }.to raise_error(PermissionError)
    end

    it "blocks checking a test job" do
      expect { get test_job_status_setup_path(run_id: TestJobRun.create!.id) }.to raise_error(PermissionError)
    end
  end

  context "as a super admin" do
    before { sign_in users(:root) }

    describe "#show" do
      it "shows the test job button" do
        get setup_path
        expect(response).to have_http_status(:ok)
        expect(response.body).to include("run-setup-test-job")
      end
    end

    describe "#test_job" do
      it "queues a test job for a new run and returns where to check on it" do
        expect { post test_job_setup_path }.to change(TestJobRun, :count).by(1)

        run = TestJobRun.last
        expect(SetupTestJob).to have_been_enqueued.with(run.id)
        expect(response.parsed_body).to eq("status_url" => test_job_status_setup_path(run_id: run.id))
      end

      it "clears out runs older than a day" do
        old_run = TestJobRun.create!(created_at: 2.days.ago)
        post test_job_setup_path
        expect(TestJobRun.exists?(old_run.id)).to be(false)
      end
    end

    describe "#test_job_status" do
      it "reports a run that hasn't finished" do
        run = TestJobRun.create!
        get test_job_status_setup_path(run_id: run.id)
        expect(response.parsed_body).to include("finished" => false)
      end

      it "reports a finished run with how long it took" do
        run = TestJobRun.create!
        run.update!(finished_at: run.created_at + 2.5.seconds)
        get test_job_status_setup_path(run_id: run.id)
        expect(response.parsed_body).to eq("finished" => true, "message" => "OK! The test job finished 2.5 seconds after it was queued.")
      end
    end
  end
end

RSpec.describe SetupTestJob, type: :job do
  it "waits, then marks its run finished" do
    run = TestJobRun.create!
    job = described_class.new(run.id)
    allow(job).to receive(:sleep)

    job.perform_now

    expect(job).to have_received(:sleep).with(SetupTestJob::SLEEP_SECONDS)
    expect(run.reload).to be_finished
  end
end
