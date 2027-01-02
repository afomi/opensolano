# Checks the built site for addresses that can't receive mail and city links that lead nowhere.
# Run after a build: ruby scripts/test_site_facts.rb
site = File.expand_path("../_site", __dir__)
pages = Dir.glob(File.join(site, "**/*.html"))
abort("FAIL: no built pages, run npm run build first") if pages.empty?

errors = []
city_ids = File.read(File.join(site, "jurisdictions/index.html")).scan(/id="([a-z-]+)"/).flatten
city_links = 0

pages.each do |path|
  html = File.read(path)
  page = path.delete_prefix("#{site}/")
  # The opensolano.org domain has no mail service.
  errors << "#{page}: has an @opensolano.org address" if html.include?("@opensolano.org")
  html.scan(%r{href="/jurisdictions/?#([^"]+)"}).flatten.each do |id|
    city_links += 1
    errors << "#{page}: links to #{id}, which isn't on the cities page" unless city_ids.include?(id)
  end
end
errors << "no links to the cities page were found" if city_links.zero?

abort(errors.uniq.map { |e| "FAIL: #{e}" }.join("\n")) unless errors.empty?
puts "OK: #{pages.size} pages, no @opensolano.org addresses, and all #{city_links} city links lead to a city"
