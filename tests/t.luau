--!strict
-- Tiny test helper for Lune: describe/it/expect plus a summary. Runner: tests/run.luau.
local T = { passed = 0, failed = 0, failures = {} :: { string } }
local prefix = ""

function T.describe(name: string, body: () -> ())
	local outer = prefix
	prefix = if outer == "" then name else outer .. " > " .. name
	body()
	prefix = outer
end

function T.it(name: string, body: () -> ())
	local ok, err = pcall(body :: () -> string?)
	if ok then
		T.passed += 1
	else
		T.failed += 1
		table.insert(T.failures, `{prefix} > {name}: {err}`)
	end
end

local function fail(message: string)
	error(message, 3)
end

function T.eq<V>(actual: V, expected: V, label: string?)
	if actual ~= expected then
		fail(`{label or "value"}: expected {tostring(expected)}, got {tostring(actual)}`)
	end
end

function T.near(actual: number, expected: number, eps: number, label: string?)
	if math.abs(actual - expected) > eps then
		fail(`{label or "value"}: expected {expected} ± {eps}, got {actual}`)
	end
end

function T.truthy(value: any, label: string?)
	if not value then
		fail(`{label or "value"}: expected truthy, got {tostring(value)}`)
	end
end

function T.errors(body: () -> (), label: string?)
	local ok = pcall(body)
	if ok then
		fail(`{label or "call"}: expected an error`)
	end
end

return T
