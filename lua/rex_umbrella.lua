local source = debug.getinfo(1, "S").source
if source:sub(1, 1) == "@" then
  source = source:sub(2)
end

-- Rex and standalone Lua use different source prefixes.
local directory = source:match("^(.*)/[^/]+$") or "."
local manifest = dofile(directory .. "/manifest.lua")
local command = dofile(directory .. "/command.lua")
local M = {}

local function pick(options)
  local result, why, detail = rex.ui.pick(options)
  if not result and why ~= "cancelled" then
    error("Could not open selection: " .. tostring(detail or why), 0)
  end
  return result
end

local function read_manifest(ctx)
  if ctx.server then
    error("Remote sessions are not supported", 0)
  end
  if not ctx.session_id or not ctx.block_id then
    error("Focus a local terminal first", 0)
  end

  local process, err = rex.call("block.method", {
    session_id = ctx.session_id,
    block_id = ctx.block_id,
    method = "process",
    args = {},
  })
  local root = process and process.foreground and process.foreground.cwd
  if not root or root == "" then
    error("Could not read the terminal directory: " .. tostring(err or "unknown directory"), 0)
  end

  local file = io.open(root .. "/.umbrella.yaml", "r")
  if not file then
    error("No .umbrella.yaml in " .. root, 0)
  end

  local content = file:read("*a")
  file:close()

  local groups, parse_err = manifest.parse(content)
  if not groups then
    error("Invalid .umbrella.yaml: " .. parse_err, 0)
  end
  return root, groups
end

local function repository_items(root, groups)
  local items, repos = {}, {}

  for _, group in ipairs(groups) do
    for _, repo in ipairs(group.repos) do
      local present = command.exists(root .. "/" .. repo.path)
      local branch
      if present then
        branch = command.run(
          { "git", "symbolic-ref", "--quiet", "--short", "HEAD" },
          root .. "/" .. repo.path,
          1
        )
      end

      repos[repo.path] = repo
      items[#items + 1] = {
        id = repo.path,
        title = repo.path,
        detail = present and (branch and branch ~= "" and branch or "—") or nil,
        selected = present,
        icon = "folder",
      }
    end
  end

  return items, repos
end

-- Compare the submitted selection with the snapshot shown to the user.
local function planned_changes(items, repos, choices)
  local wanted, changes = {}, {}

  for _, path in ipairs(choices) do
    wanted[path] = true
  end

  for _, item in ipairs(items) do
    local selected = wanted[item.id] == true
    if item.selected ~= selected then
      changes[#changes + 1] = {
        operation = item.selected and "delete" or "clone",
        repo = repos[item.id],
      }
    elseif selected then
      changes[#changes + 1] = { operation = "pull", repo = repos[item.id] }
    end
  end

  return changes
end

local function confirm_changes(changes)
  local items = {}
  local has_deletions = false

  for _, change in ipairs(changes) do
    if change.operation == "delete" then
      has_deletions = true
    end

    items[#items + 1] = {
      id = change.repo.path,
      title = change.repo.path,
      detail = ({ delete = "Delete", clone = "Clone", pull = "Pull" })[change.operation],
      selected = true,
      icon = "folder",
    }
  end

  if not has_deletions then
    return changes
  end

  local confirmed = pick({
    title = "Confirm repository changes",
    placeholder = "Filter changes",
    confirm = "Apply changes",
    multiple = true,
    items = items,
  })
  if not confirmed or #confirmed == 0 then
    return {}
  end

  local allowed, filtered = {}, {}
  for _, path in ipairs(confirmed) do
    allowed[path] = true
  end
  for _, change in ipairs(changes) do
    if allowed[change.repo.path] then
      filtered[#filtered + 1] = change
    end
  end
  return filtered
end

local function start_worker(ctx, root, changes, rex_command)
  local args, err = rex.json.encode({
    root = root,
    repos = changes,
    session = ctx.session_id,
    block = ctx.block_id,
    rex_command = rex_command,
  })
  if not args then
    error("Could not prepare synchronization: " .. tostring(err), 0)
  end

  local handle, start_err = rex.exec.start({
    rex_command, "do", directory .. "/worker.lua", "--args", args,
  }, { detach = true, stdout = false, stderr = false })
  if not handle then
    error("Could not start synchronization: " .. tostring(start_err), 0)
  end
end

local function run(ctx, rex_command)
  local root, groups = read_manifest(ctx)
  local items, repos = repository_items(root, groups)
  local choices = pick({
    title = "Choose repositories",
    placeholder = "Filter repositories",
    confirm = "Apply selection",
    multiple = true,
    items = items,
  })
  if not choices then
    return
  end

  local changes = planned_changes(items, repos, choices)
  if #changes == 0 then
    return
  end

  changes = confirm_changes(changes)
  if #changes > 0 then
    start_worker(ctx, root, changes, rex_command)
  end
end

-- Register the picker and results actions; opts.key and opts.rex_command are optional.
function M.setup(opts)
  local rex_command = (opts and opts.rex_command) or "rex"
  rex.action({
    name = "rex_umbrella",
    title = "Umbrella: Sync repositories",
    run = function(ctx)
      return run(ctx, rex_command)
    end,
  })
  rex.action({
    name = "rex_umbrella_results",
    title = "Umbrella: Sync results",
    run = function(_, args)
      pick({ title = "Repository sync results", placeholder = "Filter results", items = args.items })
    end,
  })
  rex.bind((opts and opts.key) or "cmd+shift+u", "rex_umbrella")
end

return M
