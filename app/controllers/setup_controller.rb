class SetupController < ApplicationController
  require_permission :can_view_setup?

  def show; end

  def test_job
    run = TestJobRun.start!
    SetupTestJob.perform_later(run.id)
    render json: { status_url: test_job_status_setup_path(run_id: run.id) }
  end

  def test_job_status
    run = TestJobRun.find(params[:run_id])

    if run.finished?
      seconds = (run.finished_at - run.created_at).round(1)
      render json: { finished: true, message: "OK! The test job finished #{seconds} seconds after it was queued." }
    else
      render json: { finished: false, message: "The test job is queued or running..." }
    end
  end
end
