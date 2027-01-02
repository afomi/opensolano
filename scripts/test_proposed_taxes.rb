# Checks that every proposed tax has a published source, and that its spending adds up to its revenue.
# Run: ruby scripts/test_proposed_taxes.rb [path to another file]
require "date"
require "yaml"

root = File.expand_path("..", __dir__)
CITIES = YAML.load_file(File.join(root, "_data/budgets.yml"))["cities"].map { |c| c["slug"] }
STATUSES = ["Proposed", "On the ballot", "Approved", "Rejected"].freeze

def past_date?(value)
  Date.iso8601(value.to_s) <= Date.today
rescue Date::Error
  false
end

def whole?(value)
  value.is_a?(Integer) && value.positive?
end

def problems(proposal)
  found = []
  %w[slug name].each { |k| found << "#{k} is missing" if proposal[k].to_s.strip.empty? }
  found << "jurisdiction must be a city in budgets.yml" unless CITIES.include?(proposal["jurisdiction"])
  found << "status must be one of: #{STATUSES.join(", ")}" unless STATUSES.include?(proposal["status"])
  found << "status_date must be a past date" unless past_date?(proposal["status_date"])
  source = proposal["source"] || {}
  found << "source needs a document" if source["document"].to_s.strip.empty?
  found << "source needs an https link" unless source["url"].to_s.start_with?("https://")
  found << "source needs a past retrieved date" unless past_date?(source["retrieved"])
  %w[revenue spending].each { |k| found << "source needs a #{k} page" unless whole?((source["pages"] || {})[k]) }
  sums = %w[revenues spending].map do |list|
    lines = proposal[list] || []
    unless lines.any? && lines.all? { |l| whole?(l["amount"]) && !l["name"].to_s.strip.empty? }
      found << "#{list} needs names and whole dollar amounts"
    end
    lines.sum { |l| l["amount"].to_i }
  end
  found << "spending differs from revenue by $#{(sums[0] - sums[1]).abs}" unless sums[0] == sums[1]
  found
end

# A made-up proposal proves the checks work while the real list is empty.
sample = YAML.load(<<~YAML)
  slug: sample
  jurisdiction: vacaville
  name: Sample
  status: Proposed
  status_date: "2026-01-01"
  source: { document: Sample, url: "https://example.org", retrieved: "2026-01-01", pages: { revenue: 1, spending: 2 } }
  revenues: [{ name: Sample tax, amount: 100 }]
  spending: [{ name: Roads, amount: 60 }, { name: Not yet decided, amount: 40 }]
YAML
abort("FAIL: a complete sample is refused: #{problems(sample)}") unless problems(sample).empty?
{ "source" => nil, "spending" => [{ "name" => "Roads", "amount" => 60 }], "status" => "Maybe", "jurisdiction" => "nowhere" }.each do |key, value|
  abort("FAIL: a sample with a bad #{key} is accepted") if problems(sample.merge(key => value)).empty?
end

proposals = YAML.load_file(ARGV[0] || File.join(root, "_data/proposed_taxes.yml")).fetch("proposals")
errors = proposals.flat_map { |p| problems(p).map { |e| "#{p["slug"] || "(no slug)"}: #{e}" } }
errors << "two proposals share a slug" if proposals.map { |p| p["slug"] }.uniq.size < proposals.size
abort(errors.map { |e| "FAIL: #{e}" }.join("\n")) unless errors.empty?
puts "OK: #{proposals.size} proposed taxes listed, each with a source and matching spending"
