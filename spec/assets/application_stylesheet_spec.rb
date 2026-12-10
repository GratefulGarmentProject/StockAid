require "rails_helper"

RSpec.describe "application.css" do
  let(:css) { Rails.application.assets["application.css"].to_s }

  # Bootstrap 5 picks black text when white falls under its 4.5 contrast ratio,
  # which it does on the Bootstrap 3 theme colors the app keeps. Bootstrap 3
  # always used white text on these, and buttons and badges should keep it.
  %w[primary secondary success info warning danger].each do |color|
    it "uses white text on .btn-#{color}" do
      expect(css).to match(/\.btn-#{color}\s*\{\s*--bs-btn-color:\s*#fff\b/)
    end

    it "uses white text on .text-bg-#{color}" do
      expect(css).to match(/\.text-bg-#{color}\s*\{\s*color:\s*#fff\b/)
    end
  end

  it "keeps dark text on light backgrounds" do
    expect(css).to match(/\.btn-light\s*\{\s*--bs-btn-color:\s*#000\b/)
    expect(css).to match(/\.text-bg-light\s*\{\s*color:\s*#000\b/)
  end
end
