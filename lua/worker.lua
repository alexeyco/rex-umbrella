local source = debug.getinfo(1, "S").source
if source:sub(1, 1) == "@" then
  source = source:sub(2)
end

local directory = source:match("^(.*)/[^/]+$") or "."

-- The notification is best-effort: Rex results must still open without macOS.
local function notify(message)
  rex.exec({
    "osascript", "-e",
    'display notification "' .. message .. '" with title "Umbrella"',
  }, { timeout = 5, stdout = false, stderr = false })
end

local function show_picker(items)
  local args, err = rex.json.encode({ items = items })
  if not args then
    error("Could not encode results: " .. tostring(err), 0)
  end

  local result, call_err = rex.exec({
    rex.args.rex_command, "do", "-s", rex.args.session, "-b", rex.args.block,
    "rex_umbrella_results", "--args", args,
  }, { timeout = 300 })
  if not result or not result.ok then
    error("Could not show results: " .. tostring(call_err or result.stderr), 0)
  end
end

local function show_results(results)
  local items = {}
  local counts = { Updated = 0, Cloned = 0, Deleted = 0, Skipped = 0, Error = 0 }

  for _, result in ipairs(results) do
    if counts[result.status] then
      counts[result.status] = counts[result.status] + 1
    end
    items[#items + 1] = {
      id = result.path,
      title = result.path,
      detail = result.status .. (result.reason and ": " .. result.reason or ""),
      icon = "folder",
    }
  end

  pcall(notify, string.format(
    "Updated: %d · Cloned: %d · Deleted: %d · Skipped: %d · Failed: %d",
    counts.Updated, counts.Cloned, counts.Deleted, counts.Skipped, counts.Error))
  show_picker(items)
end

local function main()
  local Synchronizer = dofile(directory .. "/sync.lua")
  local synchronizer = Synchronizer.new(rex.args.root)
  show_results(synchronizer:apply(rex.args.repos))
end

-- The detached worker has no terminal. Surface unexpected failures instead of
-- discarding them with its stderr; operations may already have been applied.
local ok, err = pcall(main)
if not ok then
  pcall(notify, "Synchronization failed. Some operations may have completed.")
  pcall(show_picker, {{
    id = "worker-error",
    title = "Synchronization failed",
    detail = "Some operations may have completed",
  }})
  error(err, 0)
end
