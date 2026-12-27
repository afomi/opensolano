# Writes _data/per_resident.json: what each Solano city spends, collects and
# maintains per resident. Run it with: ruby scripts/fetch_per_resident.rb
#
# Any failed request or missing figure stops the script and leaves the last
# file alone.
require "date"
require "json"
require "net/http"

FISCAL_YEAR = "2025" # the State Controller's name for FY 2024-25
CITIES = ["Benicia", "Dixon", "Fairfield", "Rio Vista", "Suisun City", "Vacaville", "Vallejo"]
SCO = "https://bythenumbers.sco.ca.gov"
EXPENDITURES = "ju3w-4gxp"
REVENUES = "rrtv-rsj9"
PER_CAPITA = "ykhf-vfsr"

# Total lane miles, 2024. MTC publishes these as a PDF only, so update by hand.
LANE_MILES_SOURCE = "https://mtc.ca.gov/digital-library/5099739-pavement-condition-index-pci-bay-area-jurisdictions-2024"
LANE_MILES = {
  "Benicia" => 197.7, "Dixon" => 158.2, "Fairfield" => 793.0, "Rio Vista" => 54.7,
  "Suisun City" => 153.6, "Vacaville" => 696.3, "Vallejo" => 744.4
}

# Total property tax rate, percent of assessed value, in each city's main tax
# rate area for 2026-27. The county publishes a PDF only, so update by hand.
TAX_RATE_YEAR = "2026-27"
TAX_RATE_SOURCE = "https://content.solanocounty.gov/sites/default/files/2026-10/General_Tax_Rates_by_City_2627.pdf"
TAX_RATES = {
  "Benicia" => 1.134905, "Dixon" => 1.107488, "Fairfield" => 1.121057, "Rio Vista" => 1.079695,
  "Suisun City" => 1.121587, "Vacaville" => 1.153190, "Vallejo" => 1.119188
}

SERVICES = {
  "police" => "Police_Current Expenditures",
  "fire" => "Fire_Current Expenditures",
  "parks" => "Parks and Recreation_Current Expenditures",
  "streets" => "Streets/Highways/Storm Drains_Current Expenditures"
}

def query(dataset, soql)
  uri = URI("#{SCO}/resource/#{dataset}.json")
  uri.query = URI.encode_www_form("$query" => soql)
  response = Net::HTTP.get_response(uri)
  abort "FAILED: #{dataset} answered #{response.code}" unless response.is_a?(Net::HTTPSuccess)
  JSON.parse(response.body)
end

names = CITIES.map { |c| "'#{c}'" }.join(",")
where = "entity_name in (#{names}) and fiscal_year='#{FISCAL_YEAR}'"
totals = query(PER_CAPITA, "select * where #{where}").to_h { |r| [r["entity_name"], r] }
lines = SERVICES.values.map { |l| "'#{l}'" }.join(",")
spending = query(EXPENDITURES, "select entity_name, line_description, value where #{where} and line_description in (#{lines})")
# Every property tax line, including the shares that replaced vehicle license
# fees and redevelopment. Transfer and parcel taxes are separate taxes.
property = query(REVENUES, "select entity_name, line_description, value where #{where} and category='Taxes' " \
                           "and line_description like '%Property Tax%' limit 5000")

cities = CITIES.map do |name|
  total = totals[name] or abort "FAILED: no FY #{FISCAL_YEAR} total for #{name}"
  population = Integer(total["estimated_population"])
  per_resident = ->(dollars) { (dollars.to_f / population).round }

  row = {
    "name" => name,
    "population" => population,
    "spending" => per_resident.(total["total_expenditures"])
  }
  SERVICES.each do |key, line|
    found = spending.select { |r| r["entity_name"] == name && r["line_description"] == line }
    abort "FAILED: expected one '#{line}' for #{name}, got #{found.size}" unless found.size == 1
    row[key] = per_resident.(found[0]["value"])
  end
  taxes = property.select { |r| r["entity_name"] == name && r["line_description"] !~ /Transfer/ }
  abort "FAILED: no property tax lines for #{name}" if taxes.empty?
  row["property_tax"] = per_resident.(taxes.sum { |r| r["value"].to_f })
  row["property_tax_rate"] = TAX_RATES.fetch(name)
  row["lane_miles"] = LANE_MILES.fetch(name)
  row["lane_miles_per_1000"] = (LANE_MILES.fetch(name) * 1000 / population).round(1)
  row
end

data = {
  "fiscal_year" => "FY 2024-25",
  "fetched_on" => Date.today.iso8601,
  "tax_rate_year" => TAX_RATE_YEAR,
  "sources" => {
    "spending" => "#{SCO}/d/#{EXPENDITURES}",
    "revenue" => "#{SCO}/d/#{REVENUES}",
    "tax_rates" => TAX_RATE_SOURCE,
    "lane_miles" => LANE_MILES_SOURCE
  },
  "cities" => cities
}
path = File.expand_path("../_data/per_resident.json", __dir__)
File.write(path, JSON.pretty_generate(data) + "\n")
puts "OK: wrote #{cities.size} cities to #{path}"
