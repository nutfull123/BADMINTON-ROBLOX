--!strict
-- Runs every tests/*.spec.luau: `lune run tests/run`. Exits 1 when any test fails.
local fs = require("@lune/fs")
local process = require("@lune/process")
local T = require("./t")

local names = fs.readDir("tests")
table.sort(names)
for _, name in names do
	local base = string.match(name, "^(.+)%.spec%.luau$")
	if base then
		(require :: (string) -> ())(`./{base}.spec`)
	end
end

for _, line in T.failures do
	print("FAIL " .. line)
end
print(`Tests: {T.passed} passed, {T.failed} failed`)
if T.failed > 0 then
	process.exit(1)
end
