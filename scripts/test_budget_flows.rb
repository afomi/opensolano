# Checks that each budget flow balances and that its lines belong to a group.
# Run: ruby scripts/test_budget_flows.rb
require "yaml"

root = File.expand_path("..", __dir__)
flows = YAML.load_file(File.join(root, "_data/budget_flows.yml"))["jurisdictions"]
errors = []
errors << "no budget flows listed" if flows.empty?

# Spending lines that add up to the official total, where the entry has one.
spending_total = {
  "solano-county" => ->(_line) { true },
  "dixon" => ->(_line) { true },
  "fairfield" => ->(_line) { true },
  "vallejo" => ->(line) { line["group"] != "kept" }
}
(spending_total.keys - flows.map { |j| j["slug"] }).each { |slug| errors << "#{slug}: entry is missing" }

flows.each do |j|
  slug = j["slug"]
  sides = j["groups"].to_h { |g| [g["key"], g["side"]] }
  j["flows"].each { |l| errors << "#{slug}: #{l["name"]} has an unknown group" unless sides.key?(l["group"]) }
  j["flows"].each { |l| errors << "#{slug}: #{l["name"]} is derived and needs a note" if l["derived"] && l["note"].to_s.empty? }
  errors << "#{slug}: source needs a title, a link and pages" unless %w[title url pages].all? { |k| j["source"][k] }

  revenue, spending = %w[revenue spending].map do |side|
    j["flows"].select { |l| sides[l["group"]] == side }
  end
  gap = revenue.sum { |l| l["amount"] } - spending.sum { |l| l["amount"] }
  errors << "#{slug}: the two sides differ by $#{gap}" if gap.abs > 1 # printed tables round to the dollar

  next unless (counts = spending_total[slug])
  total = spending.select(&counts).sum { |l| l["amount"] }
  errors << "#{slug}: spending is $#{total}, official total is $#{j["total_official"]}" if (total - j["total_official"]).abs > 1
end

abort(errors.map { |e| "FAIL: #{e}" }.join("\n")) unless errors.empty?
puts "OK: #{flows.size} budget flows, both sides of each match (within $1 of rounding)"
