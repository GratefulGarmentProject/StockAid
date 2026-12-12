// Setup & Testing page: queue a test job and poll until it finishes.
var POLL_INTERVAL_MS = 1000;
var TIMEOUT_MS = 30000;

function showSetupTestJobResult(icon, cssClass, message) {
  var result = $("#setup-test-job-result").empty();
  $("<p>").addClass(cssClass).append(icon).append(" ").append(document.createTextNode(message)).appendTo(result);
}

function showSetupTestJobProgress(message) {
  var spinner = $('<span class="spinner-border spinner-border-sm" aria-hidden="true"></span>');
  showSetupTestJobResult(spinner, "text-body-secondary", message);
}

function finishSetupTestJob(button, succeeded, message) {
  var icon = $("<i>").addClass(succeeded ? "bi bi-check-circle-fill" : "bi bi-x-circle-fill");
  showSetupTestJobResult(icon, succeeded ? "text-success" : "text-danger", message);
  button.prop("disabled", false);
}

function pollSetupTestJob(button, statusUrl, startedAt) {
  $.ajax({
    url: statusUrl,
    type: "GET",
    dataType: "json",
    success: function(data) {
      if (data.finished) {
        finishSetupTestJob(button, true, data.message);
      } else if (Date.now() - startedAt > TIMEOUT_MS) {
        finishSetupTestJob(button, false, "The test job didn't finish within " + (TIMEOUT_MS / 1000) + " seconds. Are background jobs running?");
      } else {
        showSetupTestJobProgress(data.message);
        setTimeout(function() { pollSetupTestJob(button, statusUrl, startedAt); }, POLL_INTERVAL_MS);
      }
    },
    error: function() {
      finishSetupTestJob(button, false, "There was an error checking on the test job.");
    }
  });
}

$(document).on("click", ".run-setup-test-job", function() {
  var button = $(this);
  button.prop("disabled", true);
  showSetupTestJobProgress("Queueing the test job...");

  $.ajax({
    url: button.data("url"),
    type: "POST",
    dataType: "json",
    success: function(data) {
      pollSetupTestJob(button, data.status_url, Date.now());
    },
    error: function() {
      finishSetupTestJob(button, false, "There was an error queueing the test job.");
    }
  });
});
