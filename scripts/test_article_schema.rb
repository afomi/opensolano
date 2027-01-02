# Checks the structured data that search engines read for every post.
# Run: ruby scripts/test_article_schema.rb [folder of posts]
# Renders _includes/article-schema.html in a temporary folder, so it needs no built site.
require "bundler/setup"
require "date"
require "fileutils"
require "jekyll"
require "json"
require "tmpdir"
require "uri"

root = File.expand_path("..", __dir__)
posts = Dir[File.join(ARGV[0] || File.join(root, "collections/_posts"), "*.{md,markdown,html}")]
errors = []
notes = []
# Git knows which posts are published. A missing image fails those, and is a note for a draft.
in_git = IO.popen(["git", "-C", root, "ls-files", "-z", "collections/_posts", "assets"], &:read).split("\0")
errors << "git lists no posts" if in_git.grep(/\Acollections/).empty?
errors << "no posts found" if posts.empty?
unless File.read(File.join(root, "_layouts/post.html")).include?("{% include article-schema.html %}")
  errors << "_layouts/post.html does not include article-schema.html"
end

# Made-up posts for the cases that real posts may not cover.
bare = "2024-01-02-bare.md"
full = "2024-01-02-full.md"
title = %q(Parks & "Recreation": what's next? </script> \ done)
samples = {
  bare => { "title" => title },
  full => {
    "title" => "Full", "description" => title, "author" => { "name" => 'Ana "A" Lee' },
    "image" => "https://example.org/a.png", "last_modified_at" => Date.new(2024, 2, 3)
  }
}

articles = {}
Dir.mktmpdir do |tmp|
  %w[_includes _data _layouts collections/_posts].each { |d| FileUtils.mkdir_p(File.join(tmp, d)) }
  FileUtils.cp(File.join(root, "_includes/article-schema.html"), File.join(tmp, "_includes"))
  FileUtils.cp(File.join(root, "_data/authors.yml"), File.join(tmp, "_data"))
  File.write(File.join(tmp, "_layouts/post.html"), "{% include article-schema.html %}")
  # Only the front matter matters here, so the text of each post is left out.
  posts.each do |f|
    front = File.read(f)[/\A---\s*\n.*?\n---\s*$/m]
    front ? File.write(File.join(tmp, "collections/_posts", File.basename(f)), "#{front}\n") : errors << "#{File.basename(f)}: no front matter"
  end
  samples.each do |name, data|
    File.write(File.join(tmp, "collections/_posts", name), "#{data.merge("layout" => "post").to_yaml}---\n")
  end

  Jekyll.logger.log_level = :error
  settings = YAML.load_file(File.join(root, "_config.yml")).slice("url", "baseurl", "title", "description", "collections_dir")
  site = Jekyll::Site.new(Jekyll.configuration(settings.merge(
    "source" => tmp, "destination" => File.join(tmp, "out"), "config" => [], "future" => true, "disable_disk_cache" => true
  )))
  site.reset
  site.read
  site.render
  site.posts.docs.each do |doc|
    blocks = doc.output.scan(%r{<script type="application/ld\+json">(.*?)</script>}m).flatten
    articles[doc.basename] = blocks.size == 1 ? JSON.parse(blocks.first) : raise(JSON::ParserError, "expected one block, found #{blocks.size}")
  rescue JSON::ParserError => e
    errors << "#{doc.basename}: not valid JSON (#{e.message.lines.first.strip})"
    articles[doc.basename] = nil
  end
end

(posts.map { |f| File.basename(f) } + samples.keys - articles.keys).each { |name| errors << "#{name}: was not rendered" }

iso_date = lambda do |value|
  value.to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/) && Date.iso8601(value)
rescue Date::Error
  false
end
https = lambda do |value|
  uri = URI.parse(value.to_s)
  uri.is_a?(URI::HTTPS) && !uri.host.to_s.empty?
rescue URI::InvalidURIError
  false
end

articles.compact.each do |name, a|
  errors << "#{name}: type is #{a["@type"].inspect}" unless a["@type"] == "Article"
  errors << "#{name}: headline is missing" if a["headline"].to_s.strip.empty?
  errors << "#{name}: datePublished #{a["datePublished"].inspect} is not an ISO date" unless iso_date.(a["datePublished"])
  errors << "#{name}: dateModified #{a["dateModified"].inspect} is not an ISO date" if a.key?("dateModified") && !iso_date.(a["dateModified"])
  errors << "#{name}: author has no name" if a.dig("author", "name").to_s.strip.empty?

  urls = { "page" => a.dig("mainEntityOfPage", "@id"), "publisher" => a.dig("publisher", "url"), "logo" => a.dig("publisher", "logo") }
  urls["author"] = a["author"]["url"] if a["author"]&.key?("url")
  urls["image"] = a["image"] if a.key?("image")
  urls.each { |k, v| errors << "#{name}: #{k} link #{v.inspect} is not an absolute https URL" unless https.(v) }

  own = "#{a.dig("publisher", "url")}/"
  urls.slice("image", "logo").each_value do |v|
    next unless v.to_s.start_with?(own)
    file = URI.decode_uri_component(v.delete_prefix(own))
    if !File.file?(File.join(root, file))
      draft = posts.any? { |f| File.basename(f) == name } && !in_git.include?("collections/_posts/#{name}")
      (draft ? notes : errors) << "#{name}: image file #{file} is missing"
    elsif !in_git.include?(file)
      notes << "#{name}: image file #{file} is not in git yet"
    end
  end
end

if (a = articles[bare])
  errors << "sample: title changed to #{a["headline"].inspect}" unless a["headline"] == title
  errors << "sample: a post with no author should credit OpenSolano" unless a["author"].values_at("@type", "name") == %w[Organization OpenSolano]
  errors << "sample: empty fields should be left out" if %w[image description dateModified].any? { |k| a.key?(k) }
end
if (a = articles[full])
  expected = { "description" => title, "image" => "https://example.org/a.png", "datePublished" => "2024-01-02", "dateModified" => "2024-02-03" }
  expected.each { |k, v| errors << "sample: #{k} is #{a[k].inspect}" unless a[k] == v }
  errors << "sample: author is #{a["author"].inspect}" unless a["author"] == { "@type" => "Person", "name" => 'Ana "A" Lee' }
end

notes.each { |n| puts "NOTE: #{n}" }
abort(errors.map { |e| "FAIL: #{e}" }.join("\n")) unless errors.empty?
puts "OK: #{posts.size} posts, each with a headline, a date, an author and https links in its structured data"
