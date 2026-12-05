local Deletion = dofile("lua/delete.lua")
local oid = string.rep("a", 40)
local other = string.rep("b", 40)
local target = "/workspace/rex/example"
local repo = { path = "rex/example", dir = "rex", url = "git@example.com:user/example.git" }
local scenario, removed, status_checks, remote_checks, ref_checks, find_checks

local function result(output, ok, code)
  return { ok = ok ~= false, stdout = output or "", stderr = ok == false and "failed" or "", code = code or (ok == false and 1 or 0) }
end

rex = { exec = function(argv, opts)
  local cmd = table.concat(argv, " ")
  if argv[1] == "pwd" then
    if scenario.bad_parent and opts.cwd == "/workspace/rex" then return result("/outside") end
    return result(opts.cwd)
  end
  if cmd == "git rev-parse --show-toplevel" then return result(scenario.bad_root and "/workspace" or target) end
  if cmd == "git remote get-url origin" then return result(scenario.bad_origin and "wrong" or repo.url) end
  if cmd == "git rev-parse --verify HEAD" then return result(oid) end
  if cmd:match("^git status ") then
    status_checks = status_checks + 1
    if scenario.dirty or (scenario.late_dirty and find_checks >= 2) then return result("!! ignored/") end
    return result("")
  end
  if cmd == "git rev-parse --is-shallow-repository" then return result(scenario.shallow and "true" or "false") end
  if argv[1] == "git" and argv[2] == "config" then return result("", scenario.partial or false, scenario.partial and 0 or 1) end
  if argv[1] == "test" then return result("", scenario.alternate or false, scenario.alternate and 0 or 1) end
  if cmd == "git stash list" then return result(scenario.stash and "stash@{0}: WIP" or "") end
  if cmd == "git worktree list --porcelain" then
    return result("worktree " .. target .. (scenario.worktree and "\nworktree /other" or ""))
  end
  if argv[1] == "find" then
    find_checks = find_checks + 1
    return result(target .. "/.git" .. (scenario.nested and "\n" .. target .. "/sub/.git" or ""))
  end
  if cmd == "git remote" then return result(scenario.no_remote and "" or "origin\nbackup") end
  if cmd:match("^git fetch ") then
    assert(cmd:match(" %-%-no%-prune "))
    return result("", not (scenario.failed_fetch and argv[#argv] == "backup"))
  end
  if cmd:match("^git ls%-remote ") then
    remote_checks = remote_checks + 1
    if scenario.failed_remote and argv[#argv] == "backup" then return result("", false) end
    local wrong_tag = scenario.tag_mismatch or (scenario.tag_conflict and argv[#argv] == "backup")
    local tag = scenario.tag and ("\n" .. (wrong_tag and other or oid) .. "\trefs/tags/v1") or ""
    return result((scenario.no_heads and "" or oid .. "\trefs/heads/master") .. tag)
  end
  if cmd:match("^git for%-each%-ref ") then
    ref_checks = ref_checks + 1
    local tag = scenario.tag and ("\nrefs/tags/v1 " .. oid) or ""
    local extra = scenario.extra_ref and ("\nrefs/notes/commits " .. oid) or ""
    return result("refs/heads/master " .. (scenario.ref_changed and ref_checks > 1 and other or oid) .. tag .. extra)
  end
  if cmd:match("^git rev%-list ") then
    if scenario.rev_failure then return result("", false) end
    return result(scenario.unpublished and other or "")
  end
  if cmd == "git fsck --unreachable --no-reflogs" then
    if scenario.fsck_failure then return result("", false) end
    return result(scenario.unreachable and "unreachable commit " .. other or "")
  end
  if argv[1] == "rm" then
    assert(argv[2] == "-rf" and argv[3] == "--" and argv[4] == target)
    removed = true
    return result("")
  end
  error("Unexpected command: " .. cmd)
end }

local function check(input, expected, reason)
  scenario, removed, status_checks, remote_checks, ref_checks, find_checks = input, false, 0, 0, 0, 0
  local state, detail = Deletion.new("/workspace", repo):remove()
  assert(state == expected, tostring(state) .. ": " .. tostring(detail))
  assert(removed == (expected == "Deleted"))
  if reason then assert(detail and detail:find(reason, 1, true), tostring(detail)) end
end

check({}, "Deleted")
assert(remote_checks == 2 and status_checks == 2)
check({ bad_parent = true }, "Skipped", "path")
check({ bad_root = true }, "Skipped", "Git root")
check({ bad_origin = true }, "Skipped", "Origin")
check({ dirty = true }, "Skipped", "ignored")
check({ late_dirty = true }, "Skipped", "ignored")
check({ shallow = true }, "Skipped", "Shallow")
check({ partial = true }, "Skipped", "Partial")
check({ alternate = true }, "Skipped", "Shared")
check({ stash = true }, "Skipped", "Stash")
check({ worktree = true }, "Skipped", "worktrees")
check({ nested = true }, "Skipped", "Nested")
check({ no_remote = true }, "Skipped", "remote")
check({ failed_fetch = true }, "Skipped", "fetch")
check({ failed_remote = true }, "Skipped", "remote")
check({ no_heads = true }, "Skipped", "remote branches")
check({ tag = true }, "Deleted")
check({ tag = true, tag_mismatch = true }, "Skipped", "tag")
check({ tag = true, tag_conflict = true }, "Skipped", "tag")
check({ extra_ref = true }, "Skipped", "references")
check({ unpublished = true }, "Skipped", "Unpublished")
check({ rev_failure = true }, "Skipped", "published")
check({ unreachable = true }, "Skipped", "Unreachable")
check({ fsck_failure = true }, "Skipped", "Unreachable")
check({ ref_changed = true }, "Skipped", "changed")
assert(Deletion.new("/workspace", { path = "../escape", dir = "..", url = repo.url }):remove() == "Skipped")
print("Safe deletion tests passed")
