module DeviseErrorMessagesHelper
  # Validation errors for the Devise forms, as a dismissible Bootstrap alert.
  def bootstrap_devise_error_messages!
    return "" if resource.errors.empty?

    tag.div(class: "alert alert-danger alert-dismissible") do
      safe_join([
                  tag.button(type: "button", class: "btn-close", data: { bs_dismiss: "alert" }, aria: { label: "Close" }),
                  tag.h4(devise_error_messages_sentence, class: "alert-heading"),
                  tag.ul(safe_join(resource.errors.full_messages.map { |message| tag.li(message) }), class: "mb-0")
                ])
    end
  end

  private

  def devise_error_messages_sentence
    I18n.t("errors.messages.not_saved",
           count: resource.errors.count,
           resource: resource.class.model_name.human.downcase)
  end
end
