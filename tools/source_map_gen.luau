-- Auto-generates docs/20_live_ops_state/04_SOURCE_MAP_INDEX.json for token-efficient AI navigation
local fs = require("@lune/fs")
local serde = require("@lune/serde")
local datetime = require("@lune/datetime")

local index = {
	generatedAt = datetime.now():toIsoDate(),
	generator = "tools/source_map_gen.luau",
	files = {},
}

local function scanDir(dirPath: string)
	if not fs.isDir(dirPath) then
		return
	end
	for _, entry in ipairs(fs.readDir(dirPath)) do
		local fullPath = dirPath .. "/" .. entry
		if fs.isDir(fullPath) then
			scanDir(fullPath)
		elseif string.find(entry, "%.template%.") or string.sub(entry, -9) == ".template" then
			continue
		elseif string.sub(entry, -5) == ".luau" then
			local content = fs.readFile(fullPath)
			local symbols = {}
			local lineNo = 0
			for line in string.gmatch(content .. "\n", "(.-)\n") do
				lineNo += 1
				local fnName = string.match(line, "^%s*local%s+function%s+([%w_%.%:]+)")
					or string.match(line, "^%s*function%s+([%w_%.%:]+)")
					or string.match(line, "^%s*export%s+type%s+([%w_]+)")
				if fnName then
					table.insert(symbols, { symbol = fnName, line = lineNo })
				end
			end
			index.files[fullPath] = {
				lineCount = lineNo,
				symbols = symbols,
			}
		end
	end
end

scanDir("src")
scanDir("tests")
scanDir("tools")

fs.writeFile("docs/20_live_ops_state/04_SOURCE_MAP_INDEX.json", serde.encode("json", index, true))
print("[OK] Updated docs/20_live_ops_state/04_SOURCE_MAP_INDEX.json")
