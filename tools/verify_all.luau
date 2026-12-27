--!strict
-- One-Click End-to-End Verification Runner (`lune run tools/verify_all`)
-- Executes all 9 mandatory static, unit, and place-build gates in strict deterministic order,
-- halting immediately with a non-zero exit code on the first failing gate.

local fs = require("@lune/fs")
local net = require("@lune/net")
local process = require("@lune/process")

local GLOBAL_TYPES_URL =
	"https://raw.githubusercontent.com/JohnnyMorganz/luau-lsp/1.36.0/scripts/globalTypes.d.luau"

local function resolveGlobalTypesPath(): string
	local candidates: { string } = {}
	local tempEnv = process.env.TEMP or process.env.TMP or process.env.TMPDIR
	if type(tempEnv) == "string" and #tempEnv > 0 then
		local normalized = string.gsub(tempEnv, "\\", "/")
		table.insert(candidates, normalized .. "/globalTypes.d.luau")
	end
	table.insert(candidates, "/tmp/globalTypes.d.luau")
	table.insert(candidates, "dist/globalTypes.d.luau")

	for _, candidate in ipairs(candidates) do
		if fs.isFile(candidate) then
			return candidate
		end
	end

	if not fs.isDir("dist") then
		fs.writeDir("dist")
	end
	local targetPath = candidates[1] or "dist/globalTypes.d.luau"
	print("[verify_all] Downloading Roblox globalTypes.d.luau -> " .. targetPath)
	local resp = net.request(GLOBAL_TYPES_URL)
	assert(
		resp.ok,
		"[verify_all] Failed to download globalTypes.d.luau: HTTP " .. tostring(resp.statusCode)
	)
	fs.writeFile(targetPath, resp.body)
	return targetPath
end

if not fs.isDir("dist") then
	fs.writeDir("dist")
end

local globalTypesPath = resolveGlobalTypesPath()

type GateStep = {
	label: string,
	program: string,
	args: { string },
}

local STEPS: { GateStep } = {
	{
		label = "1/9 [G-STATIC] Compile Parameterized Profile",
		program = "lune",
		args = { "run", "tools/compile_profile" },
	},
	{
		label = "2/9 [G-STATIC] StyLua Formatting Check",
		program = "stylua",
		args = { "--check", "src/", "tests/", "tools/" },
	},
	{
		label = "3/9 [G-STATIC] Selene Static Lint",
		program = "selene",
		args = { "src/", "tests/" },
	},
	{
		label = "4/9 [G-STATIC] Rojo Sourcemap Generation",
		program = "rojo",
		args = { "sourcemap", "default.project.json", "--output", "sourcemap.json" },
	},
	{
		label = "5/9 [G-STATIC] Luau-LSP Strict Type Analysis",
		program = "luau-lsp",
		args = {
			"analyze",
			"--definitions=" .. globalTypesPath,
			"--sourcemap=sourcemap.json",
			"--ignore=**/Packages/**",
			"--ignore=**/ServerPackages/**",
			"src/",
			"tests/",
		},
	},
	{
		label = "6/9 [G-STATIC] Source Map Index Refresh",
		program = "lune",
		args = { "run", "tools/source_map_gen" },
	},
	{
		label = "7/9 [G-UNIT] Headless Lune Unit & Fuzz Suite",
		program = "lune",
		args = { "run", "tests/lune/runner" },
	},
	{
		label = "8/9 [G-BUILD] Rojo Place Artifact Build",
		program = "rojo",
		args = { "build", "default.project.json", "-o", "dist/build.rbxl" },
	},
	{
		label = "9/9 [G-BUILD] Bake Studio Edit-Mode Preview",
		program = "lune",
		args = { "run", "tools/bake_studio_preview" },
	},
}

print("=== Universal Roblox Game Factory — One-Click Verification Suite ===")
for _, step in ipairs(STEPS) do
	print(string.format("\n>>> %s (%s %s)", step.label, step.program, table.concat(step.args, " ")))
	local res = process.spawn(step.program, step.args)
	if res.stdout and #res.stdout > 0 then
		local trimmedOut = string.gsub(res.stdout, "%s+$", "")
		if #trimmedOut > 0 then
			print(trimmedOut)
		end
	end
	if res.stderr and #res.stderr > 0 then
		local trimmedErr = string.gsub(res.stderr, "%s+$", "")
		if #trimmedErr > 0 then
			print(trimmedErr)
		end
	end
	if not res.ok then
		print(string.format("\n[FAIL] Gate aborted at '%s' (exit code %d)", step.label, res.code))
		process.exit(if res.code ~= 0 then res.code else 1)
	end
end

print("\n[OK] ALL 9 VERIFICATION GATES PASSED (EXIT 0)")
