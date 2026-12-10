import { Tooltip } from "bootstrap"

$(document).on("turbolinks:load", () => {
  document.querySelectorAll("[data-bs-toggle='tooltip']").forEach((element) => Tooltip.getOrCreateInstance(element));
});
