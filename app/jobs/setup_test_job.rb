# A harmless job for checking that background jobs run, started from the
# Setup & Testing page. It only waits a couple of seconds.
class SetupTestJob < ApplicationJob
  queue_as :default

  SLEEP_SECONDS = 2

  def perform(test_job_run_id)
    sleep SLEEP_SECONDS
    TestJobRun.find(test_job_run_id).update!(finished_at: Time.current)
  end
end
