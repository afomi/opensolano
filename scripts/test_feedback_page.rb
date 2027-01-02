# Checks for the unofficial park feedback page (/feedback).
# Run: ruby scripts/test_feedback_page.rb
#
# Data checks always run. Built-page checks run when _site/feedback.html exists;
# build first with `npm run build:css && bundle exec jekyll build`.
# Every check prints an OK line, and any failure exits non-zero.
require "date"
require "yaml"

ROOT = File.expand_path("..", __dir__)
BUILT_PAGE = File.join(ROOT, "_site/feedback.html")

# The 41 slugs on the printed signs.
# Source: ~/workspace/parks-commission/feedback-signs/out/urls.csv (2026-08-16).
SIGN_SLUGS = %w[
  alamo-creek-park andrews-park arbor-oaks-park arlington-park
  brighton-landing-park browns-valley-park cambridge-park
  cannon-station-park centennial-park city-hall-park
  cooper-school-park corderos-park fairmont-beelard-park
  hawkins-park hemlock-park hume-grove-park keating-park
  lagoon-valley-park larsen-park little-oak-park
  lower-lagoon-valley-park southtown-magnolia-park meadowlands-park
  nelson-park normandy-meadows-park north-orchard-park padan-park
  patch-park patwin-park pena-adobe-park pheasant-country-park
  pocket-park ridgeview-park sierra-vista-park
  southtown-pocket-park southtown-pocket-park-2 southwood-park
  stonegate-park three-oaks-park trower-park willows-park
].freeze
QUESTIONS = %w[park category message contact source page_url].freeze

$failures = 0

def check(passed, ok, failure)
  $failures += 1 unless passed
  puts(passed ? "OK: #{ok}" : "FAIL: #{failure}")
end

def load_data(name)
  YAML.load_file(File.join(ROOT, "_data", name), permitted_classes: [Date])
end

def usable_center?(center)
  center.is_a?(Array) && center.size == 2 && center.all?(Numeric) &&
    center[0].between?(38.2, 38.5) && center[1].between?(-122.2, -121.8)
end

abort("FAIL: the sign list has #{SIGN_SLUGS.size} slugs, not 41") unless SIGN_SLUGS.size == 41

feedback = load_data("park_feedback.yml")
parks = load_data("vacaville_parks.yml")["parks"] + (feedback["extra_parks"] || [])
by_slug = parks.to_h { |p| [p["slug"], p] }

dupes = parks.map { |p| p["slug"] }.tally.select { |_, n| n > 1 }.keys
check(dupes.empty?, "#{parks.size} parks, no duplicate slugs", "duplicate park slugs: #{dupes.join(", ")}")

missing = SIGN_SLUGS - by_slug.keys
check(missing.empty?, "all 41 sign slugs resolve to a park", "sign slugs with no park entry: #{missing.join(", ")}")

bad = SIGN_SLUGS.reject { |s| usable_center?(by_slug.dig(s, "center")) }
check(
  bad.empty?,
  "all 41 sign parks have a [lat, lng] center inside the Vacaville bounding box",
  "parks without a center inside the Vacaville bounding box: #{bad.join(", ")}"
)

endpoint = feedback["endpoint"].to_s.strip
mailto = feedback["mailto"].to_s.strip
if endpoint.empty?
  check(
    mailto.include?("@"),
    "submission path: mailto fallback to #{mailto} (no endpoint configured)",
    "no submission path: set endpoint or mailto in _data/park_feedback.yml"
  )
else
  check(
    endpoint.match?(%r{\Ahttps://touchpoints\.app/api/forms/[0-9a-f-]{36}/submit\z}),
    "submission path: endpoint #{endpoint}",
    "endpoint is not a Touchpoints form submit URL: #{endpoint}"
  )
  unset = QUESTIONS.select { |k| (feedback["fields"] || {})[k].to_s.empty? }
  check(unset.empty?, "every answer has a question id", "endpoint is set but fields has no question id for: #{unset.join(", ")}")
end

disclaimer = feedback["disclaimer"].to_s
check(
  disclaimer.start_with?("This is not an official City of Vacaville service"),
  "disclaimer text present in data",
  "disclaimer text changed or missing in _data/park_feedback.yml"
)

if File.exist?(BUILT_PAGE)
  html = File.read(BUILT_PAGE, encoding: "UTF-8")
  check(!disclaimer.empty? && html.include?(disclaimer), "built page shows the disclaimer", "built page is missing the disclaimer")
  absent = SIGN_SLUGS.reject { |s| html.include?(%(data-slug="#{s}")) }
  check(absent.empty?, "built page has a picker option for all 41 sign slugs", "built page lacks options for: #{absent.join(", ")}")
  check(html.include?("/assets/js/park-feedback.js"), "built page loads park-feedback.js", "built page does not load park-feedback.js")
  check(
    html.include?("ParkFeedback.init(") && html.include?('"little-oak-park"'),
    "built page embeds park data for ParkFeedback.init",
    "built page does not embed park data"
  )
else
  puts "SKIP: #{BUILT_PAGE} is not built, so the page checks did not run"
end

abort("\n#{$failures} check(s) FAILED") if $failures.positive?
puts "\nAll feedback page checks passed"
