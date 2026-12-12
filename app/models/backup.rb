# frozen_string_literal: true

require "open3"
require "stringio"
require "tempfile"

class Backup
  PREFIX = "backup".freeze
  CHUNK_SIZE = 64 * 1024

  ACTIVE_RECORD_PG_DUMP_OPTIONS = {
    host: "--host",
    port: "--port",
    username: "--username",
    database: "--dbname"
  }.freeze

  attr_reader :error_message

  # Test if the given filename appears to be a StockAid backup file
  def self.file?(filename)
    filename =~ /\A#{PREFIX}\.\d+\.sql\z/
  end

  def initialize
    return unless block_given?

    begin
      yield(self)
    ensure
      close
    end
  end

  def error?
    backup!
    error_message.present?
  end

  def filename
    @filename ||= "#{PREFIX}.#{Time.zone.now.strftime('%Y%m%d%H%M%S')}.sql"
  end

  def tempfile_path
    backup!
    @tempfile.path
  end

  # Yields the dump in chunks, then deletes it, even if sending stops partway.
  def each_chunk
    backup!
    @tempfile.open

    while (chunk = @tempfile.read(CHUNK_SIZE))
      yield chunk
    end
  ensure
    close
  end

  def close
    @tempfile&.close!
  end

  private

  def backup!
    return if @backed_up
    backup_to_tempfile
  ensure
    @backed_up = true
  end

  def backup_to_tempfile
    @tempfile = Tempfile.new(filename)
    dump_db
  ensure
    @tempfile.close
  end

  def dump_db
    Open3.popen3(*dump_db_env_and_cmd) do |stdin, stdout, stderr, wait_thread|
      stdin.close
      threads = [wait_thread, stderr_thread(stderr)]
      IO.copy_stream(stdout, @tempfile)
      threads.each(&:join)
      check_for_errors(wait_thread.value)
    end
  end

  def stderr_thread(stderr)
    Thread.new do
      error_output = StringIO.new
      IO.copy_stream(stderr, error_output)
      @error_output = error_output.string
    end
  end

  def check_for_errors(status)
    return if status.success?
    Rails.logger.error "Error while backing up the database
      Command: #{dump_db_cmd.join(' ')}
      Status Code: #{status.exitstatus}
      *** Error Output ***
#{@error_output}
      *** End Error Output ***"
    @error_message = "Error backing up database!"
  end

  def dump_db_env_and_cmd
    dump_db_env + dump_db_cmd
  end

  def dump_db_cmd
    raise "Missing database name!" unless db_config[:database]
    ar_options = ACTIVE_RECORD_PG_DUMP_OPTIONS.select { |option, _| db_config[option].present? }
    ar_options = ar_options.map { |option, arg| "#{arg}=#{db_config[option]}" }
    %w[pg_dump --clean --no-owner --no-acl --format=p] + ar_options
  end

  def dump_db_env
    if db_config[:password].present?
      [{ "PGPASSWORD" => db_config[:password] }]
    else
      []
    end
  end

  # The database settings, from config/database.yml and DATABASE_URL.
  def db_config
    ActiveRecord::Base.connection_db_config.configuration_hash
  end
end
