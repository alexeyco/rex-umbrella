local original_dofile = dofile
local notification_fails = false
local worker_fails = false
local shown, notification
local items = {
  { path = "one", status = "Updated" },
  { path = "two", status = "Cloned" },
  { path = "three", status = "Deleted" },
  { path = "four", status = "Skipped", reason = "Local changes" },
  { path = "five", status = "Error", reason = "Authentication failed" },
}

dofile = function(path)
  if path:match("/sync%.lua$") then
    if worker_fails then error("Failed to load plugin") end
    return { new = function(root)
      assert(root == "/workspace")
      return { apply = function(_, repos)
        assert(repos == rex.args.repos)
        return items
      end }
    end }
  end
  return original_dofile(path)
end

rex = {
  args = { root = "/workspace", repos = {}, session = "session", block = "block", rex_command = "rex" },
  json = { encode = function(value)
    if worker_fails then
      assert(value.items[1].id == "worker-error")
      return "{}"
    end
    assert(value.items[1].id == "one" and value.items[1].detail == "Updated")
    assert(value.items[4].detail == "Skipped: Local changes")
    return "{}"
  end },
  exec = function(argv)
    if argv[1] == "osascript" then
      notification = argv[3]
      if notification_fails then return nil, "Unavailable" end
      return { ok = true }
    end
    assert(argv[1] == "rex" and argv[7] == "rex_umbrella_results")
    shown = true
    return { ok = true }
  end,
}

original_dofile("lua/worker.lua")
assert(shown and notification:find("Updated: 1", 1, true) and notification:find("Cloned: 1", 1, true))
assert(notification:find("Deleted: 1", 1, true))
assert(notification:find("Skipped: 1", 1, true) and notification:find("Failed: 1", 1, true))
notification_fails, shown = true, false
original_dofile("lua/worker.lua")
assert(shown, "Results must be shown when notifications are unavailable")
worker_fails, notification_fails, shown, notification = true, false, false, nil
assert(not pcall(original_dofile, "lua/worker.lua"))
assert(shown and notification:find("Some operations may have completed", 1, true))
dofile = original_dofile

print("Notification and result tests passed")
