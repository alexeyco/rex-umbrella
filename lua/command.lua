local M = {}

-- Run Git without interactive credential or host-key prompts.
-- Returns trimmed stdout, or nil and an error message.
function M.run(argv, cwd, timeout)
  local result, err = rex.exec(argv, {
    cwd = cwd,
    timeout = timeout or 10,
    env = { GIT_TERMINAL_PROMPT = "0", GIT_SSH_COMMAND = "ssh -oBatchMode=yes" },
  })

  if not result then
    return nil, tostring(err or "Could not run command")
  end

  if not result.ok then
    local message = result.stderr ~= "" and result.stderr or "Command failed"
    return nil, (message:gsub("%s+$", ""))
  end

  return ((result.stdout or ""):gsub("%s+$", ""))
end

-- Include broken symlinks: they still occupy the destination path.
function M.exists(path)
  local result = rex.exec({ "test", "-e", path }, { timeout = 1 })
  if result and result.ok then
    return true
  end

  local link = rex.exec({ "test", "-L", path }, { timeout = 1 })
  return link ~= nil and link.ok
end

return M
