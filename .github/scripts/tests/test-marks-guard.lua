-- Run from the repository root with Lua 5.1. Optional arg[1]: alternate Comm.lua.
local commPath = arg and arg[1] or "Cell/Comm/Comm.lua"
local function fixture()
   local env = setmetatable({}, {__index = _G})
   env._G = env
   env.strmatch, env.strfind = string.match, string.find
   local function load(path, ...)
      local chunk = assert(loadfile(path))
      setfenv(chunk, env)
      return chunk(...)
   end
   load("Cell/Libs/LibStub/LibStub.lua")
   load("Cell/Libs/LibDeflate/LibDeflate.lua")
   load("Cell/Libs/LibSerialize/LibSerialize.lua")
   local registered, printed, debugged, wire = {}, {}, {}, {}
   local calls = {decode = 0, decompress = 0, deserialize = 0}
   local comm = env.LibStub:NewLibrary("AceComm-3.0", 1)
   function comm:RegisterComm(prefix, callback) registered[prefix] = callback end
   function comm:SendCommMessage(prefix, message, channel, target, priority)
      wire[#wire + 1] = {prefix, message, channel, target, priority}
   end
   local cell = {L = setmetatable({}, {__index = function(_, k) return k end}),
      funcs = {}, vars = {hasPartyMarkPermission = true}, version = "r279-beta", versionNum = 279}
   env.Cell = cell
   env.CellDB = {tools = {marks = {true, nil, "target"}}}
   env.UnitName = function() return "Self" end
   env.UnitClass = function() return "Mage", "MAGE" end
   cell.funcs.GetClassColorStr = function() return "<class>" end
   cell.funcs.GetMarkEscapeSequence = function(i) return "<mark" .. i .. ">" end
   cell.funcs.Print = function(s) printed[#printed + 1] = s end
   cell.funcs.Debug = function(s) debugged[#debugged + 1] = s end
   cell.funcs.IsInRaid = function() return true end
   env.CreateFrame = function() return {SetScript = function() end, RegisterEvent = function() end} end
   env.ChatFrame_AddMessageEventFilter = function() end
   env.hooksecurefunc = function() end
   local deflate, serialize = env.LibStub("LibDeflate"), env.LibStub("LibSerialize")
   local decode, decompress, deserialize = deflate.DecodeForWoWAddonChannel,
      deflate.DecompressDeflate, serialize.Deserialize
   function deflate:DecodeForWoWAddonChannel(...)
      calls.decode = calls.decode + 1
      return decode(self, ...)
   end
   function deflate:DecompressDeflate(...)
      calls.decompress = calls.decompress + 1
      return decompress(self, ...)
   end
   function serialize:Deserialize(...)
      calls.deserialize = calls.deserialize + 1
      return deserialize(self, ...)
   end
   load(commPath, "Cell", cell)
   local f = {env = env, calls = calls, printed = printed, debugged = debugged, wire = wire}
   function f:message(locked, mark)
      if locked then cell.funcs.NotifyMarkLock(mark, "RaidTarget", "MAGE")
      else cell.funcs.NotifyMarkUnlock(mark, "RaidTarget", "MAGE") end
      assert(#wire == 1 and wire[1][1] == "CELL_MARKS" and wire[1][3] == "RAID" and wire[1][5] == "ALERT")
      local message = wire[1][2]
      wire[1] = nil
      for i = #printed, 1, -1 do printed[i] = nil end
      for i = #debugged, 1, -1 do debugged[i] = nil end
      return message
   end
   function f:receive(message, sender) registered.CELL_MARKS("CELL_MARKS", message, "RAID", sender or "Peer") end
   function f:codecs(n)
      assert(calls.decode == n and calls.decompress == n and calls.deserialize == n)
   end
   function f:encoded(value) return deflate:EncodeForWoWAddonChannel(deflate:CompressDeflate(serialize:Serialize(value))) end
   function f:invalid() return deflate:EncodeForWoWAddonChannel("not a deflate stream") end
   return f
end

local failures, passed = 0, 0
local function test(name, callback)
   local ok, why = pcall(callback)
   if ok then passed = passed + 1; print("PASS " .. name)
   else failures = failures + 1; print("FAIL " .. name .. ": " .. tostring(why)) end
end

test("disabled_permission_and_unused_modes_skip_all_codec_stages", function()
   local cases = {
      function(f) f.env.CellDB.tools.marks[1] = false end,
      function(f) f.env.CellDB.tools.marks[1] = nil end,
      function(f) f.env.Cell.vars.hasPartyMarkPermission = false end,
      function(f) f.env.Cell.vars.hasPartyMarkPermission = nil end,
   }
   for _, mode in ipairs({"player", "", "prefix-target", "prefix-both"}) do
      local value = mode
      cases[#cases + 1] = function(f) f.env.CellDB.tools.marks[3] = value end
   end
   for _, change in ipairs(cases) do
      local f = fixture(); local message = f:message(true, 8)
      change(f); f:receive(message); f:codecs(0)
      assert(#f.printed == 0 and #f.debugged == 0 and #f.wire == 0)
   end
end)

test("all_eight_marks_lock_unlock_and_mode_prefixes_keep_wire_and_output", function()
   for _, locked in ipairs({false, true}) do
      for mark = 1, 8 do
         local expected
         for _, mode in ipairs({"target", "both", "target-extra", "both-extra"}) do
            local f = fixture(); local message = f:message(locked, mark)
            expected = expected or message; assert(message == expected)
            f.env.CellDB.tools.marks[3] = mode; f:receive(message); f:codecs(1)
            local verb, prep = locked and " lock " or " unlock ", locked and " on " or " from "
            assert(#f.printed == 1 and f.printed[1] == "<class>Peer|r" .. verb .. "<mark" .. mark .. ">" .. prep .. "<class>RaidTarget|r.")
            assert(#f.wire == 0 and #f.debugged == 0)
         end
      end
   end
end)

test("self_messages_do_no_codec_or_receiver_work", function()
   local f = fixture(); f:receive(f:message(true, 8), "Self"); f:codecs(0)
   assert(#f.printed == 0 and #f.debugged == 0 and #f.wire == 0)
end)

test("feature_and_permission_changes_apply_to_the_next_message", function()
   local f = fixture(); local message = f:message(true, 8)
   f.env.CellDB.tools.marks[1] = false; f:receive(message); f:codecs(0)
   f.env.CellDB.tools.marks[1] = true; f:receive(message); f:codecs(1)
   f.env.Cell.vars.hasPartyMarkPermission = false; f:receive(message); f:codecs(1)
   assert(#f.printed == 1 and f.printed[1] == "<class>Peer|r lock <mark8> on <class>RaidTarget|r.")
   assert(#f.wire == 0)
end)

test("enabled_false_payload_and_invalid_deflate_keep_diagnostics", function()
   local f = fixture(); f:receive(f:encoded(false)); f:codecs(1)
   assert(#f.printed == 0 and #f.debugged == 0 and #f.wire == 0)
   f = fixture(); f:receive(f:invalid())
   assert(f.calls.decode == 1 and f.calls.decompress == 1 and f.calls.deserialize == 0)
   assert(#f.printed == 0 and #f.debugged == 1 and #f.wire == 0)
end)

print("Cell marks tests: " .. passed .. " passed, " .. failures .. " failed")
assert(failures == 0, "Cell marks regression failure")
