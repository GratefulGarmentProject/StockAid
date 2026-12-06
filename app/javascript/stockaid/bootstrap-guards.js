import "./guards"

;(function($) {
    var originalDefaultTarget = $.guards.defaults.target;

    // Ensure input-group inputs have errors placed in the proper
    // location.
    $.guards.defaults.target = function(errorElement) {
        if (!$(this).parent().is(".input-group")) {
            return originalDefaultTarget.call(this, errorElement);
        }

        errorElement.insertAfter($(this).parent());
        return false;
    };

    // Mark invalid fields the Bootstrap way. Error messages use a single class
    // (guards builds a selector from it) styled as Bootstrap's invalid-feedback
    // in bootstrap_overrides.scss.
    $.guards.defaults.invalidClass = "is-invalid";
    $.guards.defaults.messageClass = "guard-error-message";
})(jQuery);
