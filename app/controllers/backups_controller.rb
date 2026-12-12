class BackupsController < ApplicationController
  require_permission :can_backup?

  # The dump is written to a temporary file first, so an error can still send
  # the user back with a message. Then the file is streamed in chunks, the same
  # way send_csv streams CSV files, and deleted once it's sent.
  #
  # This used to stream with ActionController::Live, which runs the action and
  # its before_actions on another thread. Devise signals "sign in first" with
  # `throw :warden`, which can't leave that thread, so signed-out visitors got
  # an error instead of the sign-in page.
  def show
    backup = Backup.new

    if backup.error?
      backup.close
      return redirect_to :root, flash: { error: backup.error_message }
    end

    send_backup(backup)
  end

  private

  def send_backup(backup)
    headers["X-Accel-Buffering"] = "no"
    headers["Cache-Control"] = "no-cache"
    headers["Content-Type"] = "application/octet-stream"
    headers["Content-Disposition"] = %(attachment; filename="#{backup.filename}")
    headers["Last-Modified"] = Time.zone.now.ctime.to_s
    self.response_body = Enumerator.new { |output| backup.each_chunk { |chunk| output << chunk } }
  end
end
