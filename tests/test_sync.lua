local Synchronizer = dofile("lua/sync.lua")
local paths = {
  ["/workspace/rex"] = true,
  ["/workspace/go"] = true,
  ["/workspace/rex/alpha"] = true,
}
local fail_unexpectedly = false

rex = {
  exec = function(argv, options)
    if argv[1] == "test" then
      return { ok = paths[argv[3]] == true, stdout = "", stderr = "" }
    end
    if argv[1] == "pwd" then
      if options.cwd == "/workspace/go" then
        return { ok = true, stdout = "/workspace/go", stderr = "" }
      end
      return { ok = true, stdout = options.cwd, stderr = "" }
    end
    if argv[1] == "git" and argv[2] == "symbolic-ref" then
      if options.cwd == "/workspace/rex/alpha" then
        return { ok = false, stdout = "", stderr = "" }
      end
      return { ok = true, stdout = "main\n", stderr = "" }
    end
    if argv[1] == "git" and argv[2] == "status" then
      if options.cwd == "/workspace/go/delta" then
        return { ok = true, stdout = " M tracked\n", stderr = "" }
      end
      return { ok = true, stdout = "", stderr = "" }
    end
    if argv[1] == "git" and argv[2] == "pull" then
      if options.cwd == "/workspace/go/echo" then
        return { ok = false, stdout = "", stderr = "Not possible to fast-forward" }
      end
      return { ok = true, stdout = "", stderr = "" }
    end
    if argv[1] == "git" and argv[2] == "clone" then
      if fail_unexpectedly and argv[4]:find("charlie", 1, true) then
        error("unexpected failure")
      end
      if argv[4]:find("delta", 1, true) then
        return { ok = false, stdout = "", stderr = "Authentication failed" }
      end
      paths[argv[5]] = true
      return { ok = true, stdout = "", stderr = "" }
    end
    error("Unexpected command: " .. table.concat(argv, " "))
  end,
}

local synchronizer = Synchronizer.new("/workspace")
local changes = {
  { operation = "clone", repo = { dir = "go", path = "go/charlie", url = "git@example.com:charlie.git" } },
  { operation = "clone", repo = { dir = "go", path = "go/delta", url = "git@example.com:delta.git" } },
  { operation = "clone", repo = { dir = "rex", path = "rex/alpha", url = "git@example.com:alpha.git" } },
}
local results = synchronizer:apply(changes)
assert(results[1].status == "Cloned" and results[1].path == "go/charlie")
assert(results[2].status == "Error" and results[2].reason == "Authentication failed")
assert(results[3].status == "Skipped" and results[3].reason == "Path now exists")

fail_unexpectedly = true
paths["/workspace/go/charlie"] = nil
results = synchronizer:apply(changes)
assert(results[1].status == "Error" and results[1].reason:find("unexpected failure", 1, true))
assert(results[2].status == "Error" and results[3].status == "Skipped")
fail_unexpectedly = false

-- Pull updates clean checkouts on their current branch and skips unsafe ones.
paths["/workspace/go/charlie"] = true
paths["/workspace/go/delta"] = true
paths["/workspace/go/echo"] = true
local pulls = {
  { operation = "pull", repo = { dir = "go", path = "go/charlie" } },
  { operation = "pull", repo = { dir = "go", path = "go/delta" } },
  { operation = "pull", repo = { dir = "rex", path = "rex/alpha" } },
  { operation = "pull", repo = { dir = "go", path = "go/echo" } },
  { operation = "pull", repo = { dir = "go", path = "go/foxtrot" } },
}
results = synchronizer:apply(pulls)
assert(results[1].status == "Updated" and results[1].path == "go/charlie")
assert(results[2].status == "Skipped" and results[2].reason == "Worktree contains changes or untracked files")
assert(results[3].status == "Skipped" and results[3].reason == "Detached or unknown HEAD")
assert(results[4].status == "Error" and results[4].reason == "Not possible to fast-forward")
assert(results[5].status == "Skipped" and results[5].reason == "Path is missing")

print("Synchronization tests passed")
