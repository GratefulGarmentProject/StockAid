class CreateTestJobRuns < ActiveRecord::Migration[8.1]
  def change
    create_table :test_job_runs do |t|
      t.datetime :finished_at

      t.timestamps
    end
  end
end
