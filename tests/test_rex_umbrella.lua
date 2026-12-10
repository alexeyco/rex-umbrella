local parser = dofile("lua/manifest.lua")
local sample = [[
# Two categories
- dir: rex
  repos:
    - git@github.com:example/alpha.git
    - "git@github.com:example/bravo.git" # comment
- dir: go
  repos:
    - 'git@github.com:example/charlie.git'
    - git@github.com:example/delta.git
]]

local groups, err = parser.parse(sample)
assert(groups, err)
assert(#groups == 2 and groups[1].repos[1].name == "alpha")
assert(groups[1].repos[2].path == "rex/bravo")
assert(groups[2].repos[1].url == "git@github.com:example/charlie.git")
assert(not parser.parse(sample .. sample))
assert(not parser.parse(sample:gsub("dir: rex", "dir: ../escape")))
assert(not parser.parse(sample:gsub("git@github.com:example/alpha.git", "file:///tmp/alpha")))
assert(not parser.parse(sample:gsub("repos:", "repos: [unsupported]", 1)))
assert(not parser.parse(sample:gsub("  repos:", "  name: extra\n  repos:", 1)))

local files = { ["/workspace/rex"] = true, ["/workspace/go"] = true,
  ["/workspace/rex/alpha"] = true, ["/workspace/rex/bravo"] = true }
local actions, calls, steps, started, encoded = {}, {}, {}, nil, nil
local open = io.open
io.open = function(path, mode)
  if path == "/workspace/.umbrella.yaml" then
    return { read = function() return sample end, close = function() end }
  end
  return open(path, mode)
end
local run_command = function(_, argv, opts)
  calls[#calls + 1] = { argv = argv, opts = opts }
  if argv[1] == "test" then return { ok = files[argv[3]] == true, stdout = "", stderr = "" } end
  if argv[1] == "pwd" then return { ok = true, stdout = opts.cwd, stderr = "" } end
  if argv[1] == "git" and argv[2] == "symbolic-ref" then
    return { ok = true, stdout = "main\n", stderr = "" }
  end
  error("Unexpected command: " .. table.concat(argv, " "))
end
rex = {
  action = function(action) actions[action.name] = action end,
  bind = function(key, action) assert(key == "test-key" and action == "rex_umbrella") end,
  call = function() return { foreground = { cwd = "/workspace" } } end,
  exec = setmetatable({}, { __call = run_command }),
  json = { encode = function(value) encoded = value; return "{}" end },
  ui = { pick = function(options)
    local step = table.remove(steps, 1)
    assert(step, "unexpected picker")
    step.check(options)
    return step.choices, step.why
  end },
}
rex.exec.start = function(argv, opts) started = { argv = argv, opts = opts }; return {} end

local plugin = dofile("lua/rex_umbrella.lua")
plugin.setup({ key = "test-key" })
local action = actions.rex_umbrella.run
local context = { session_id = "session", block_id = "block" }
local function reset() calls, steps, started, encoded = {}, {}, nil, nil end
local function first(options)
  assert(options.multiple and #options.items == 4)
  assert(options.items[1].title == "rex/alpha" and options.items[1].subtitle == nil)
  assert(options.items[1].selected and options.items[1].detail == "main")
  assert(not options.items[3].selected and options.items[3].detail == nil)
end

-- Leaving the preselected repositories unchanged plans only their updates.
reset()
steps = { { check = first, choices = { "rex/alpha", "rex/bravo" } } }
action(context)
assert(started and #steps == 0 and #encoded.repos == 2)
assert(encoded.repos[1].operation == "pull" and encoded.repos[1].repo.path == "rex/alpha")
assert(encoded.repos[2].operation == "pull" and encoded.repos[2].repo.path == "rex/bravo")

-- Selecting a missing repository also updates the unchanged checkouts.
reset()
steps = { { check = first, choices = { "rex/alpha", "rex/bravo", "go/charlie" } } }
action(context)
assert(started and #steps == 0 and #encoded.repos == 3)
assert(encoded.repos[1].operation == "pull" and encoded.repos[1].repo.path == "rex/alpha")
assert(encoded.repos[2].operation == "pull" and encoded.repos[2].repo.path == "rex/bravo")
assert(encoded.repos[3].operation == "clone" and encoded.repos[3].repo.path == "go/charlie")

-- Changes from different groups appear together and can be individually declined.
reset()
steps = {
  { check = first, choices = { "rex/bravo", "go/charlie" } },
  { check = function(options)
      assert(options.multiple and #options.items == 3)
      assert(options.items[1].id == "rex/alpha" and options.items[1].detail == "Delete" and options.items[1].selected)
      assert(options.items[2].id == "rex/bravo" and options.items[2].detail == "Pull" and options.items[2].selected)
      assert(options.items[3].id == "go/charlie" and options.items[3].detail == "Clone" and options.items[3].selected)
    end, choices = { "rex/bravo", "go/charlie" } },
}
action(context)
assert(#steps == 0 and started and #encoded.repos == 2)
assert(encoded.repos[1].operation == "pull" and encoded.repos[1].repo.path == "rex/bravo")
assert(encoded.repos[2].operation == "clone" and encoded.repos[2].repo.path == "go/charlie")

-- Confirming an empty first selection plans deletion of every existing checkout.
reset()
steps = {
  { check = first, choices = {} },
  { check = function(options)
      assert(#options.items == 2 and options.items[1].id == "rex/alpha" and options.items[2].id == "rex/bravo")
      assert(options.items[1].detail == "Delete" and options.items[2].detail == "Delete")
    end, choices = { "rex/alpha", "rex/bravo" } },
}
action(context)
assert(started and #encoded.repos == 2 and encoded.repos[1].operation == "delete")

-- An empty selection is a no-op when no checkout exists.
reset()
files["/workspace/rex/alpha"], files["/workspace/rex/bravo"] = nil, nil
steps = { { check = function(options)
  for _, item in ipairs(options.items) do assert(not item.selected) end
end, choices = {} } }
action(context)
assert(not started and #steps == 0)
files["/workspace/rex/alpha"], files["/workspace/rex/bravo"] = true, true

-- Cancelling either picker or confirming an empty plan performs no actions.
for _, scenario in ipairs({
  { { check = first, why = "cancelled" } },
  { { check = first, choices = {} }, { check = function() end, why = "cancelled" } },
  { { check = first, choices = {} }, { check = function() end, choices = {} } },
}) do
  reset(); steps = scenario; action(context)
  assert(not started and #steps == 0)
end
assert(not pcall(action, { server = "remote" }))

io.open = open
print("Manifest and selection tests passed")
