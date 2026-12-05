local source = debug.getinfo(1, "S").source
if source:sub(1, 1) == "@" then
  source = source:sub(2)
end
local directory = source:match("^(.*)/[^/]+$") or "."
local run = dofile(directory .. "/command.lua").run
local Deletion = {}
Deletion.__index = Deletion

local Snapshot = {}
Snapshot.__index = Snapshot

local function safe_component(value)
  return type(value) == "string" and value:match("^[%w_][%w_.%-]*$") and value ~= "." and value ~= ".."
end

local function blocked(message)
  return "Skipped", message
end

local function empty_status(target)
  local status, err = run({ "git", "status", "--porcelain=v1", "--ignored=matching",
    "--untracked-files=all", "--ignore-submodules=none" }, target)
  if err then
    return nil, "Could not check worktree"
  end
  if status ~= "" then
    return nil, "Worktree contains changes, untracked, or ignored files"
  end
  return true
end

function Deletion.new(root, repo)
  return setmetatable({ root = root, repo = repo }, Deletion)
end

-- Validate the physical checkout and capture state needed for the final recheck.
function Deletion:_inspect_checkout()
  local root, repo = self.root, self.repo
  if type(repo) ~= "table" or type(repo.path) ~= "string" then
    return nil, "Unsafe checkout path"
  end
  local dir, name = repo.path:match("^([^/]+)/([^/]+)$")
  if type(root) ~= "string" or root:sub(1, 1) ~= "/" or not safe_component(dir)
    or not safe_component(name) or dir ~= repo.dir or type(repo.url) ~= "string" then
    return nil, "Unsafe checkout path"
  end
  local target = root .. "/" .. repo.path
  local canonical, root_err = run({ "pwd", "-P" }, root)
  local parent, parent_err = run({ "pwd", "-P" }, root .. "/" .. dir)
  local physical, physical_err = run({ "pwd", "-P" }, target)
  if root_err or parent_err or physical_err or parent ~= canonical .. "/" .. dir
    or physical ~= canonical .. "/" .. repo.path then return nil, "Unexpected checkout path" end
  local actual, actual_err = run({ "git", "rev-parse", "--show-toplevel" }, target)
  if actual_err or actual ~= physical then
    return nil, "Unexpected Git root"
  end
  local gitdir, gitdir_err = run({ "pwd", "-P" }, target .. "/.git")
  if gitdir_err or gitdir ~= physical .. "/.git" then
    return nil, "External Git directory or linked worktree"
  end
  local origin, origin_err = run({ "git", "remote", "get-url", "origin" }, target)
  if origin_err or origin ~= repo.url then
    return nil, "Origin does not match manifest"
  end
  local clean, clean_err = empty_status(target)
  if not clean then
    return nil, clean_err
  end
  local shallow, shallow_err = run({ "git", "rev-parse", "--is-shallow-repository" }, target)
  if shallow_err or shallow ~= "false" then
    return nil, "Shallow or unverifiable repository"
  end
  local partial = rex.exec({ "git", "config", "--get-regexp", "^(extensions[.]partialclone|remote[.].*[.]promisor)$" },
    { cwd = target, timeout = 10 })
  if not partial or partial.ok or partial.code ~= 1 then
    return nil, "Partial or unverifiable repository"
  end
  local alternate = rex.exec({ "test", "-e", target .. "/.git/objects/info/alternates" }, { timeout = 10 })
  if not alternate or alternate.ok or alternate.code ~= 1 then
    return nil, "Shared or unverifiable Git objects"
  end
  local stash, stash_err = run({ "git", "stash", "list" }, target)
  if stash_err or stash ~= "" then
    return nil, "Stash exists or cannot be checked"
  end
  local worktrees, worktree_err = run({ "git", "worktree", "list", "--porcelain" }, target)
  if worktree_err then
    return nil, "Could not check worktrees"
  end
  local count = 0
  for line in (worktrees .. "\n"):gmatch("(.-)\n") do
    if line:match("^worktree ") then count = count + 1 end
  end
  if count ~= 1 then
    return nil, "Additional worktrees exist"
  end
  local nested, nested_err = run({ "find", target, "-name", ".git", "-print", "-prune" }, target, 60)
  if nested_err or nested ~= target .. "/.git" then
    return nil, "Nested or unverifiable Git repositories"
  end

  return { target = target, physical = physical, actual = actual, origin = origin,
    stash = stash, worktrees = worktrees, nested = nested }
end

-- Only current advertised remote heads count as evidence of publication.
function Deletion:_inspect_publication(target)
  local remotes, remote_err = run({ "git", "remote" }, target)
  if remote_err or remotes == "" then
    return nil, "No verifiable remote"
  end
  local heads, tags = {}, {}
  for remote in remotes:gmatch("[^\r\n]+") do
    local _, fetch_err = run({ "git", "fetch", "--no-prune", "--no-write-fetch-head", "--no-tags", "--", remote }, target, 300)
    if fetch_err then
      return nil, "Could not fetch every remote"
    end
    local refs, refs_err = run({ "git", "ls-remote", "--heads", "--tags", "--", remote }, target, 300)
    if refs_err then
      return nil, "Could not verify every remote"
    end
    for line in (refs .. "\n"):gmatch("(.-)\n") do
      if line ~= "" then
        local oid, ref = line:match("^([0-9a-f]+)%s+(refs/[^%s]+)$")
        if not oid or (#oid ~= 40 and #oid ~= 64) then
          return nil, "Invalid remote reference"
        end
        if ref:match("^refs/heads/") then
          heads[#heads + 1] = oid
        elseif ref:match("^refs/tags/") and not ref:match("%^{%}$") then
          tags[ref] = tags[ref] or {}
          tags[ref][oid] = true
        end
      end
    end
  end
  if #heads == 0 then
    return nil, "No remote branches to verify publication"
  end
  local head, head_err = run({ "git", "rev-parse", "--verify", "HEAD" }, target)
  if head_err then
    return nil, "Could not check HEAD"
  end
  local refs, refs_err = run({ "git", "for-each-ref", "--format=%(refname) %(objectname)" }, target)
  if refs_err then
    return nil, "Could not check local references"
  end
  for line in (refs .. "\n"):gmatch("(.-)\n") do
    if line ~= "" then
      local ref, oid = line:match("^(refs/%S+) ([0-9a-f]+)$")
      if not ref or not oid then
        return nil, "Invalid local reference"
      end
      if ref:match("^refs/tags/") then
        if not tags[ref] or not tags[ref][oid] then
          return nil, "Local tag is not published"
        end
        for remote_oid in pairs(tags[ref]) do
          if remote_oid ~= oid then
            return nil, "Remote tag differs"
          end
        end
      elseif not ref:match("^refs/heads/") and not ref:match("^refs/remotes/") then
        return nil, "Additional local references exist"
      end
    end
  end
  local argv = { "git", "rev-list", "--all", "HEAD", "--not" }
  for _, oid in ipairs(heads) do argv[#argv + 1] = oid end
  local unpublished, unpublished_err = run(argv, target, 60)
  if unpublished_err then
    return nil, "Could not verify published commits"
  end
  if unpublished ~= "" then
    return nil, "Unpublished commits exist"
  end
  local unreachable, unreachable_err = run({ "git", "fsck", "--unreachable", "--no-reflogs" }, target, 60)
  if unreachable_err or unreachable ~= "" then
    return nil, "Unreachable or unverifiable Git objects exist"
  end
  return { head = head, refs = refs, remotes = remotes }
end

-- Repeat mutable checks before deletion; this narrows, but cannot eliminate, races.
function Snapshot.new(checkout, publication)
  return setmetatable({ checkout = checkout, publication = publication }, Snapshot)
end

function Snapshot:verify()
  local checkout, publication = self.checkout, self.publication
  local target = checkout.target
  local physical, actual, origin = checkout.physical, checkout.actual, checkout.origin
  local stash, worktrees, nested = checkout.stash, checkout.worktrees, checkout.nested
  local head, refs, remotes = publication.head, publication.refs, publication.remotes
  local final_physical, final_path_err = run({ "pwd", "-P" }, target)
  local final_root, final_root_err = run({ "git", "rev-parse", "--show-toplevel" }, target)
  local final_refs, final_refs_err = run({ "git", "for-each-ref", "--format=%(refname) %(objectname)" }, target)
  local final_worktrees, final_worktrees_err = run({ "git", "worktree", "list", "--porcelain" }, target)
  local final_stash, final_stash_err = run({ "git", "stash", "list" }, target)
  local final_head, final_head_err = run({ "git", "rev-parse", "--verify", "HEAD" }, target)
  local final_remotes, final_remotes_err = run({ "git", "remote" }, target)
  local final_origin, final_origin_err = run({ "git", "remote", "get-url", "origin" }, target)
  local final_nested, final_nested_err = run({ "find", target, "-name", ".git", "-print", "-prune" }, target, 60)
  if final_path_err or final_root_err or final_physical ~= physical or final_root ~= actual
    or final_refs_err or final_refs ~= refs or final_worktrees_err or final_worktrees ~= worktrees
    or final_stash_err or final_stash ~= stash or final_head_err or final_head ~= head
    or final_remotes_err or final_remotes ~= remotes or final_origin_err or final_origin ~= origin
    or final_nested_err or final_nested ~= nested then
    return nil, "Checkout changed during verification"
  end
  local clean, clean_err = empty_status(target)
  if not clean then
    return nil, clean_err
  end
  return true
end

-- Remove only an exact, clean checkout whose local Git work is published.
-- Returns a status and an optional reason; uncertain checks always skip.
function Deletion:remove()
  local checkout, err = self:_inspect_checkout()
  if not checkout then
    return blocked(err)
  end

  local publication, publication_err = self:_inspect_publication(checkout.target)
  if not publication then
    return blocked(publication_err)
  end

  local snapshot = Snapshot.new(checkout, publication)
  local unchanged, recheck_err = snapshot:verify()
  if not unchanged then
    return blocked(recheck_err)
  end

  local _, remove_err = run({ "rm", "-rf", "--", checkout.target }, self.root, 300)
  if remove_err then
    return "Error", "Could not delete checkout"
  end
  return "Deleted"
end

return Deletion
