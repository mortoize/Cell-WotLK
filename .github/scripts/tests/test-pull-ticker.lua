-- Run from the repository root with Lua5.1. Optional alternate ReadyAndPull.lua: arg[1].
local function read(path)
   local file = assert(io.open(path, "rb")); local value = file:read("*a"); file:close(); return value
end
local compatibility = read("Cell/Compatibility.lua")
local ready = read(arg and arg[1] or "Cell/Utilities/ReadyAndPull.lua")
local validation = assert(compatibility:match("local function ValidateIterations%(iterations%).-\n%s*end%s*\n%s*end"))
local first = assert(ready:find("local function Start(sec, sendToChat)", 1, true))
local last = assert(ready:find("local function Stop()", first, true))
local source = ready:sub(first, last - 1)
local function fixture()
   local texts, submitted, handles = {}, {}, {}
   local button = {SetMaxValue = function() end, Start = function() end,
      SetText = function(_, value) texts[#texts + 1] = value end}
   local env = setmetatable({floor = math.floor, F = {C_Timer = {}}, pullBtn = button,
      L = {["Go!"] = "Go", Pull = "Pull"}}, {__index = _G})
   local chunk = assert(loadstring(validation .. [[
      function F.C_Timer.NewTicker(duration, callback, iterations)
         ValidateIterations(iterations)
         return CaptureTicker(duration, callback, iterations)
      end
   ]] .. source .. "\nRunPull=Start"))
   env.CaptureTicker = function(duration, callback, iterations)
      local handle = {callback = callback, iterations = iterations, cancelled = false}
      function handle:Cancel() self.cancelled = true end
      assert(duration == 1); submitted[#submitted + 1] = iterations; handles[#handles + 1] = handle; return handle
   end
   setfenv(chunk, env); chunk()
   return env, texts, submitted, handles
end
local failed, passed = 0, 0
local function test(name, callback)
   local ok, why = pcall(callback)
   if ok then passed = passed + 1; print("PASS " .. name)
   else failed = failed + 1; print("FAIL " .. name .. ": " .. tostring(why)) end
end
test("fractional_dbm_pull_uses_positive_integer_ticker_and_finishes", function()
   for _, seconds in ipairs({0.001, 1, 1.001, 28.64, 28.66, 28.7, 28.72, 30}) do
      local env, texts, submitted, handles = fixture(); env.RunPull(seconds)
      assert(#submitted == 1 and submitted[1] == math.ceil(seconds) + 1)
      assert(texts[1] == math.ceil(seconds))
      for _ = 1, submitted[1] do handles[1].callback() end
      assert(texts[#texts - 1] == "Go" and texts[#texts] == "Pull")
   end
end)
test("replacement_pull_cancels_the_previous_ticker", function()
   local env, _, submitted, handles = fixture(); env.RunPull(28.66); env.RunPull(10)
   assert(#submitted == 2 and submitted[1] == 30 and submitted[2] == 11)
   assert(handles[1].cancelled == true and handles[2].cancelled == false)
end)
test("native_ticker_contract_still_rejects_fractional_and_zero_iterations", function()
   local env = fixture()
   for _, iterations in ipairs({0, -1, 1.5, "2"}) do
      local ok = pcall(env.F.C_Timer.NewTicker, 1, function() end, iterations)
      assert(ok == false)
   end
end)
print("Cell pull ticker tests: " .. passed .. " passed, " .. failed .. " failed")
assert(failed == 0, "Cell pull ticker regression failure")
