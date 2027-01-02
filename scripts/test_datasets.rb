# Checks that every entry in _data/datasets.yml can be traced to its source,
# and that the homepage lists the same entries.
# Run: ruby scripts/test_datasets.rb
require "bundler/setup"
require "date"
require "liquid"
require "yaml"

root = File.expand_path("..", __dir__)
datasets = YAML.load_file(File.join(root, "_data/datasets.yml"), permitted_classes: [Date])
pages = Dir[File.join(root, "{*,experiments/*,cities/**/*}.html")].map do |f|
  File.read(f)[/^permalink:\s*(\S+)/, 1] || "/#{f.delete_prefix("#{root}/").delete_suffix("index.html")}"
end
errors = []
errors << "no datasets listed" if datasets.empty?

datasets.each do |d|
  id = d["id"] || "(no id)"
  %w[title description covers].each { |k| errors << "#{id}: #{k} is missing" if d[k].to_s.strip.empty? }
  errors << "#{id}: no page has the permalink #{d["page"].inspect}" unless pages.include?(d["page"])
  errors << "#{id}: data file #{d["file"].inspect} is missing" unless d["file"] && File.file?(File.join(root, d["file"]))
  errors << "#{id}: last_updated must be a past date" unless d["last_updated"].is_a?(Date) && d["last_updated"] <= Date.today
  sources = d["sources"] || []
  errors << "#{id}: no sources" if sources.empty?
  sources.each { |s| errors << "#{id}: a source needs a name and an https link" unless s["name"] && s["url"].to_s.start_with?("https://") }
end

# Render the homepage section with one extra entry: a list typed by hand would leave it out.
extra = { "title" => "Sample entry", "description" => "Sample text", "page" => "/sample/", "last_updated" => Date.new(2001, 2, 3) }
section = File.read(File.join(root, "index.html"))[/<!-- Datasets Section -->.*?(?=<!-- CTA Section for Datasets -->)/m]
if section
  listed = datasets + [extra]
  html = Liquid::Template.parse(section).render("site" => { "data" => { "datasets" => listed } })
  items = html.scan(%r{<li\b.*?</li>}m)
  errors << "homepage: lists #{items.size} datasets, expected #{listed.size}" unless items.size == listed.size
  listed.zip(items).each do |d, item|
    next if item.nil?
    shown = [%(href="#{d["page"]}"), d["title"], d["description"], %(datetime="#{d["last_updated"]}")]
    shown.each { |text| errors << "homepage: #{d["title"]} is missing #{text}" unless item.include?(text) }
  end
else
  errors << "homepage: the datasets section was not found in index.html"
end

abort(errors.map { |e| "FAIL: #{e}" }.join("\n")) unless errors.empty?
puts "OK: #{datasets.size} datasets, each with a page, a data file, a date and a source, and all on the homepage"
