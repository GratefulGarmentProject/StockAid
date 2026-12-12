require "rails_helper"

RSpec.describe Backup do
  describe "dumping the database" do
    it "writes a plain SQL dump of the current database" do
      Backup.new do |backup|
        expect(backup.error?).to be(false)
        expect(Backup.file?(backup.filename)).to be_truthy

        dump = File.read(backup.tempfile_path)
        expect(dump).to include("PostgreSQL database dump")
        expect(dump).to include("CREATE TABLE public.orders")
      end
    end

    it "reports an error when pg_dump fails" do
      config = ActiveRecord::Base.connection_db_config.configuration_hash.merge(database: "stockaid_missing_database")
      allow(ActiveRecord::Base).to receive(:connection_db_config)
        .and_return(ActiveRecord::DatabaseConfigurations::HashConfig.new("test", "primary", config))

      Backup.new do |backup|
        expect(backup.error?).to be(true)
        expect(backup.error_message).to eq("Error backing up database!")
      end
    end
  end

  describe "the pg_dump command" do
    def command_for(config)
      allow(ActiveRecord::Base).to receive(:connection_db_config)
        .and_return(ActiveRecord::DatabaseConfigurations::HashConfig.new("production", "primary", config))
      Backup.new.send(:dump_db_env_and_cmd)
    end

    it "connects with the database's host, port, user and password" do
      expect(command_for(adapter: "postgresql", host: "db.example.com", port: 5433, username: "stockaid",
                         password: "secret", database: "stockaid_production"))
        .to eq([{ "PGPASSWORD" => "secret" },
                "pg_dump", "--clean", "--no-owner", "--no-acl", "--format=p",
                "--host=db.example.com", "--port=5433", "--username=stockaid", "--dbname=stockaid_production"])
    end

    it "leaves out settings the database doesn't have" do
      expect(command_for(adapter: "postgresql", database: "stockaid_development"))
        .to eq(%w[pg_dump --clean --no-owner --no-acl --format=p --dbname=stockaid_development])
    end

    it "needs a database name" do
      expect { command_for(adapter: "postgresql", host: "localhost") }.to raise_error("Missing database name!")
    end
  end
end
