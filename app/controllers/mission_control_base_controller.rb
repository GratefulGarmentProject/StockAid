# Base controller for the Mission Control Jobs dashboard mounted at /jobs (see
# config/initializers/mission_control.rb). Only super admins may use it.
class MissionControlBaseController < ApplicationController
  require_permission :can_view_jobs_dashboard?
end
