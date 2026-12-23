-- Headless Lune Unit Test Runner (`lune run tests/lune/runner`)
local process = require("@lune/process")

local tests = {}

function tests.sanity_finite_number_check()
	local nanVal = 0 / 0
	assert(nanVal ~= nanVal, "NaN check sanity")
end

local passed = 0
local failed = 0
for name, fn in pairs(tests) do
	local ok, err = pcall(fn)
	if ok then
		print("[PASS] " .. name)
		passed += 1
	else
		print("[FAIL] " .. name .. " -> " .. tostring(err))
		failed += 1
	end
end

print(string.format("\nLune Test Summary: %d passed, %d failed.", passed, failed))
if failed > 0 then
	process.exit(1)
end
