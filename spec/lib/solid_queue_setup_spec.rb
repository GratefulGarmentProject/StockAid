require "rails_helper"

RSpec.describe "Solid Queue setup" do
  %w[production staging review].each do |env|
    describe "the #{env} environment" do
      let(:environment_config) { Rails.root.join("config/environments/#{env}.rb").read }

      it "runs jobs with Solid Queue" do
        expect(environment_config).to include("config.active_job.queue_adapter = :solid_queue")
      end

      it "uses the main database instead of a separate queue database" do
        expect(environment_config).not_to include("connects_to")
      end

      it "gives running jobs time to finish within Heroku's shutdown window" do
        expect(environment_config).to include("config.solid_queue.shutdown_timeout = 25.seconds")
      end

      describe "its queue configuration" do
        subject(:configuration) { SolidQueue::Configuration.new }

        before do
          allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new(env))
        end

        it "is valid" do
          expect(configuration).to be_valid, configuration.errors.full_messages.join(", ")
        end

        it "runs a dispatcher, a single-threaded worker and a scheduler" do
          processes = configuration.configured_processes
          expect(processes.map(&:kind)).to contain_exactly(:dispatcher, :worker, :scheduler)

          worker = processes.find { |process| process.kind == :worker }
          expect(worker.attributes).to include(queues: "*", threads: 1, polling_interval: 1)
        end

        it "clears finished jobs every hour" do
          scheduler = configuration.configured_processes.find { |process| process.kind == :scheduler }
          expect(scheduler.attributes[:recurring_tasks].map(&:key)).to eq(["clear_solid_queue_finished_jobs"])
        end
      end
    end
  end

  describe "the development environment" do
    it "runs jobs with Solid Queue, like production" do
      config = Rails.root.join("config/environments/development.rb").read
      expect(config).to include("config.active_job.queue_adapter = :solid_queue")
      expect(config).not_to include("connects_to")
    end

    it "has a valid queue configuration" do
      allow(Rails).to receive(:env).and_return(ActiveSupport::EnvironmentInquirer.new("development"))
      configuration = SolidQueue::Configuration.new
      expect(configuration).to be_valid, configuration.errors.full_messages.join(", ")
      expect(configuration.configured_processes.map(&:kind)).to contain_exactly(:dispatcher, :worker, :scheduler)
    end
  end

  describe "running Solid Queue inside Puma" do
    # Evaluates config/puma.rb's Solid Queue setup with the given environment
    # variables and returns how it runs Solid Queue: nil when it doesn't load
    # the plugin, otherwise the plugin's mode (:fork unless it sets one).
    def solid_queue_mode(env)
      calls = {}
      dsl = Object.new
      dsl.define_singleton_method(:plugin) { |name| calls[:plugin] = name }
      dsl.define_singleton_method(:solid_queue_mode) { |mode| calls[:mode] = mode }
      setup = Rails.root.join("config/puma.rb").read.lines.grep_v(/^\s*#/).join
                   .slice(/^development = .*?^end$/m)
      stub_const("ENV", env)
      dsl.instance_eval(setup)
      calls.fetch(:mode, :fork) if calls[:plugin] == :solid_queue
    end

    it "happens in development, so the server also runs jobs" do
      expect(solid_queue_mode({})).to eq(:fork)
      expect(solid_queue_mode("RAILS_ENV" => "development")).to eq(:fork)
    end

    it "only happens elsewhere when SOLID_QUEUE_IN_PUMA or SOLID_QUEUE_IN_PUMA_ASYNC is set" do
      expect(solid_queue_mode("RAILS_ENV" => "production", "RACK_ENV" => "production")).to be_nil
      expect(solid_queue_mode("RACK_ENV" => "production")).to be_nil
      expect(solid_queue_mode("RAILS_ENV" => "production", "SOLID_QUEUE_IN_PUMA" => "1")).to eq(:fork)
      expect(solid_queue_mode("RAILS_ENV" => "production", "SOLID_QUEUE_IN_PUMA_ASYNC" => "1")).to eq(:async)
    end

    it "uses async mode when SOLID_QUEUE_IN_PUMA_ASYNC is set, even alongside SOLID_QUEUE_IN_PUMA" do
      env = { "RAILS_ENV" => "production", "SOLID_QUEUE_IN_PUMA" => "1", "SOLID_QUEUE_IN_PUMA_ASYNC" => "1" }
      expect(solid_queue_mode(env)).to eq(:async)
      expect(solid_queue_mode("SOLID_QUEUE_IN_PUMA_ASYNC" => "1")).to eq(:async)
    end
  end

  it "has no Sidekiq or Redis configuration left" do
    expect(Rails.root.join("config/initializers/sidekiq.rb")).not_to exist
    expect(Rails.root.join("config/cable.yml")).not_to exist
    procfile = Rails.root.join("Procfile").read
    expect(procfile).to include("worker: bin/jobs")
    expect(procfile).not_to include("sidekiq")
  end

  describe "running a job through the Solid Queue tables" do
    around do |example|
      original_adapter = ActiveJob::Base.queue_adapter
      ActiveJob::Base.queue_adapter = :solid_queue
      example.run
    ensure
      ActiveJob::Base.queue_adapter = original_adapter
    end

    it "stores an export job and runs it the way a Solid Queue worker does" do
      donor = donors(:picard)
      exporter = instance_double(NetSuiteIntegration::DonorExporter, export: true)
      allow(NetSuiteIntegration::DonorExporter).to receive(:new).with(donor).and_return(exporter)
      allow(NetSuiteIntegration).to receive(:export_in_progress)

      expect { ExportDonorJob.perform_later(donor.id) }.to change(SolidQueue::Job, :count).by(1)

      job = SolidQueue::Job.last
      expect(job).to have_attributes(class_name: "ExportDonorJob", queue_name: "default")
      expect(SolidQueue::ReadyExecution.where(job_id: job.id)).to exist

      execution = SolidQueue::ReadyExecution.claim("*", 1, SolidQueue::Process.register(kind: "Worker", pid: 1, name: "spec-worker").id).first
      execution.perform

      expect(exporter).to have_received(:export)
      expect(job.reload).to be_finished
      expect(SolidQueue::FailedExecution.where(job_id: job.id)).not_to exist
    end
  end
end
