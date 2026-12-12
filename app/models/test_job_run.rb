# One click of the "Run Test Job" button on the Setup & Testing page. The
# SetupTestJob marks it finished, which shows the job queue is working with
# whatever job backend is configured.
class TestJobRun < ApplicationRecord
  def self.start!
    where(created_at: ...1.day.ago).delete_all
    create!
  end

  def finished?
    finished_at.present?
  end
end
