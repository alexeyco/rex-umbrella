local source = debug.getinfo(1, "S").source
if source:sub(1, 1) == "@" then
  source = source:sub(2)
end

local directory = source:match("^(.*)/[^/]+$") or "."
local command = dofile(directory .. "/command.lua")
local Deletion = dofile(directory .. "/delete.lua")
local Synchronizer = {}
Synchronizer.__index = Synchronizer

function Synchronizer.new(root)
  return setmetatable({ root = root }, Synchronizer)
end

-- Clone only into the expected group directory, never through a symlink.
function Synchronizer:_clone(repo)
  local root = self.root
  local target = root .. "/" .. repo.path
  if command.exists(target) then
    return "Skipped", "Path now exists"
  end

  local canonical, err = command.run({ "pwd", "-P" }, root)
  if err then
    return "Error", err
  end

  local parent = root .. "/" .. repo.dir
  if not command.exists(parent) then
    local _, mkdir_err = command.run({ "mkdir", "-p", parent }, root)
    if mkdir_err then
      return "Error", mkdir_err
    end
  end

  local resolved, resolved_err = command.run({ "pwd", "-P" }, parent)
  if resolved_err or resolved ~= canonical .. "/" .. repo.dir then
    return "Skipped", "Group directory is not inside the workspace"
  end

  if command.exists(target) then
    return "Skipped", "Path now exists"
  end

  local _, clone_err = command.run({ "git", "clone", "--", repo.url, target }, root, 300)
  if clone_err then
    return "Error", clone_err
  end
  return "Cloned"
end

-- Update an existing checkout without rewriting local history.
function Synchronizer:_pull(repo)
  local target = self.root .. "/" .. repo.path
  if not command.exists(target) then
    return "Skipped", "Path is missing"
  end

  local head, head_err = command.run(
    { "git", "symbolic-ref", "--quiet", "--short", "HEAD" }, target)
  if head_err or head == "" then
    return "Skipped", "Detached or unknown HEAD"
  end

  local status, status_err = command.run(
    { "git", "status", "--porcelain=v1", "--untracked-files=all" }, target)
  if status_err then
    return "Skipped", "Could not check worktree"
  end
  if status ~= "" then
    return "Skipped", "Worktree contains changes or untracked files"
  end

  local _, pull_err = command.run(
    { "git", "pull", "--ff-only", "--no-rebase", "--", "origin", head }, target, 300)
  if pull_err then
    return "Error", pull_err
  end
  return "Updated"
end

-- Apply independent changes and return { path, status, reason } records.
-- An unexpected failure is reported for that repository; later changes continue.
function Synchronizer:apply(changes)
  local results = {}

  for _, change in ipairs(changes) do
    local function apply_change()
      if change.operation == "clone" then
        return self:_clone(change.repo)
      elseif change.operation == "pull" then
        return self:_pull(change.repo)
      elseif change.operation == "delete" then
        return Deletion.new(self.root, change.repo):remove()
      end
      return "Skipped", "Unknown operation"
    end

    local ok, status, reason = pcall(apply_change)
    if not ok then
      status, reason = "Error", "Unexpected error: " .. tostring(status)
    end

    results[#results + 1] = {
      path = change.repo.path,
      status = status,
      reason = reason,
    }
  end

  return results
end

return Synchronizer
