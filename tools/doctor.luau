-- Universal Roblox Game Factory Environment Doctor (`lune run tools/doctor`)
local process = require("@lune/process")
local fs = require("@lune/fs")

local REQUIRED_TOOLS = {
	{ name = "rojo", args = { "--version" } },
	{ name = "wally", args = { "--version" } },
	{ name = "lune", args = { "--version" } },
	{ name = "selene", args = { "--version" } },
	{ name = "stylua", args = { "--version" } },
	{ name = "luau-lsp", args = { "--version" } },
	{ name = "asphalt", args = { "--version" } },
	{ name = "rbxcloud", args = { "--version" } },
}

local REQUIRED_DOCS = {
	"docs/00_universal/01_AGENT_GOVERNANCE_AND_GATES.md",
	"docs/00_universal/02_ARCHITECTURE_AND_PIPELINE_STANDARD.md",
	"docs/00_universal/03_BRAIN_AUDIT_AND_QA_CHECKLIST.md",
	"docs/00_universal/04_DISPATCH_AND_PROOF_PROTOCOL.md",
	"docs/00_universal/05_REFERENCE_GAME_DISSECTION_PLAYBOOK.md",
	"configs/stage-mcp-profiles.json",
}

print("=== Universal Roblox Game Factory Doctor ===")
local failures = 0

for _, tool in ipairs(REQUIRED_TOOLS) do
	local ok, res = pcall(function()
		return process.spawn(tool.name, tool.args)
	end)
	if ok and res.ok then
		local ver = (res.stdout or ""):gsub("%s+$", "")
		print(string.format("[OK]   %-10s -> %s", tool.name, ver))
	else
		print(string.format("[MISS] %-10s -> install via `rokit install`", tool.name))
		failures += 1
	end
end

print("\n--- Governance & Blueprint Checks ---")
for _, docPath in ipairs(REQUIRED_DOCS) do
	if fs.isFile(docPath) then
		print("[OK]   " .. docPath)
	else
		print("[FAIL] Missing: " .. docPath)
		failures += 1
	end
end

if fs.isFile("PROJECT_MANIFEST.json") then
	print("[OK]   PROJECT_MANIFEST.json present")
else
	print("[WARN] PROJECT_MANIFEST.json not created yet (copy PROJECT_MANIFEST.template.json)")
end

if fs.isFile(".env") then
	print("[OK]   .env present (ensure gitignored)")
else
	print("[INFO] .env not found (optional until Phase 7 Open Cloud publish)")
end

print(string.format("\nDoctor Finished: %d failure(s).", failures))
if failures > 0 then
	process.exit(1)
end
