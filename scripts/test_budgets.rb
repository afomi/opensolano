# Checks that the city budget comparison can be traced to printed pages and adds up.
# Run: ruby scripts/test_budgets.rb [path to another budgets file]
require "date"
require "yaml"

root = File.expand_path("..", __dir__)
data = YAML.load_file(ARGV[0] || File.join(root, "_data/budgets.yml"))
cities = data["cities"] || []
errors = []
errors << "no cities listed" if cities.empty?
%w[fiscal_year basis last_updated].each { |k| errors << "#{k} is missing" if data[k].to_s.strip.empty? }

blank = ->(v) { v.to_s.strip.empty? }
page = ->(v) { v.is_a?(Integer) && v.positive? }
date = ->(v) { (d = Date.iso8601(v.to_s)) && d <= Date.today rescue false }

# Shares are computed from the amounts, so none may be typed into the file.
typed = ->(node) do
  case node
  when Hash then node.flat_map { |k, v| (k.to_s =~ /pct|percent|share|per_capita|per_resident/i ? [k] : []) + typed.(v) }
  when Array then node.flat_map(&typed)
  when String then node[/\d\s*(%|percent)/i] ? [node] : []
  else []
  end
end
typed.(data).each { |t| errors << "percentages and per-resident figures are computed, not typed: #{t.inspect}" }

cities.each do |c|
  name = c["name"] || c["slug"] || "(no name)"
  %w[slug name fiscal_year basis includes].each { |k| errors << "#{name}: #{k} is missing" if blank.(c[k]) }
  errors << "#{name}: covers #{c["fiscal_year"]}, the comparison is for #{data["fiscal_year"]}" unless c["fiscal_year"] == data["fiscal_year"]
  errors << "#{name}: population must be a whole number" unless page.(c["population"])

  source = c["source"] || {}
  errors << "#{name}: source needs a document" if blank.(source["document"])
  errors << "#{name}: source needs an https link" unless source["url"].to_s.start_with?("https://")
  errors << "#{name}: source needs a past retrieved date" unless date.(source["retrieved"])
  errors << "#{name}: population_from is missing" if blank.(source["population_from"])
  %w[pages pdf_pages].each do |set|
    %w[revenue spending population].each do |k|
      errors << "#{name}: #{set} needs a #{k} page number" unless page.((source[set] || {})[k])
    end
  end

  { "revenues" => "revenue_total", "expenditures" => "spending_total" }.each do |list, total|
    lines = c[list] || []
    amounts = lines.flat_map { |l| [l["amount"], *(l["parts"] || {}).values] } + [c[total]]
    unless lines.any? && amounts.all?(Integer)
      errors << "#{name}: #{list} and #{total} must be exact whole dollars"
      next
    end
    # Printed tables round each line to the dollar.
    gap = lines.sum { |l| l["amount"] } - c[total]
    errors << "#{name}: #{list} differ from the printed total by $#{gap}" if gap.abs > 2
    lines.select { |l| l["parts"] }.each do |l|
      errors << "#{name}: the parts of #{l["name"]} do not add up to it" unless l["parts"].values.sum == l["amount"]
    end
  end

  # Computed totals must give the net change that the city's document prints.
  if c["net_change"] && c["revenue_total"].to_i - c["spending_total"].to_i != c["net_change"]
    errors << "#{name}: revenue minus spending does not match the printed net change"
  end

  names = (c["expenditures"] || []).map { |l| l["name"] }
  safety = c["public_safety"] || []
  errors << "#{name}: public_safety must name its spending lines" if safety.empty? || (safety - names).any?
end

compared = cities.map { |c| c["name"] }
(data["rechecking"] || []).each do |c|
  errors << "#{c["name"]}: is both compared and being rechecked" if compared.include?(c["name"])
  errors << "#{c["name"]}: needs an https link to its city's reports" unless c["url"].to_s.start_with?("https://")
end

abort(errors.map { |e| "FAIL: #{e}" }.join("\n")) unless errors.empty?
puts "OK: #{cities.size} cities for #{data["fiscal_year"]}, each with a document and pages, and every list adds up to its printed total"
