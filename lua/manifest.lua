local M = {}

-- Parse a single plain or quoted scalar; unsupported YAML is rejected.
local function scalar(value)
  value = value:match("^%s*(.-)%s*$")
  local first = value:sub(1, 1)
  local result
  if first == "'" or first == '"' then
    local out, i, closed = {}, 2, false
    while i <= #value do
      local char = value:sub(i, i)
      if char == first then
        if first == "'" and value:sub(i + 1, i + 1) == "'" then
          out[#out + 1] = "'"
          i = i + 1
        else
          closed = true
          break
        end
      elseif first == '"' and char == "\\" then
        i = i + 1
        local escaped = value:sub(i, i)
        if escaped ~= '"' and escaped ~= "\\" then
          return nil, "Unsupported escape"
        end
        out[#out + 1] = escaped
      else
        out[#out + 1] = char
      end
      i = i + 1
    end
    if not closed then
      return nil, "Unterminated quoted string"
    end
    local rest = value:sub(i + 1):match("^%s*(.-)%s*$")
    if rest ~= "" and rest:sub(1, 1) ~= "#" then
      return nil, "Unexpected text after string"
    end
    result = table.concat(out)
  else
    value = value:gsub("%s+#.*$", ""):match("^(.-)%s*$")
    if value:match("^[%[%]{},&*!|>@`%%#?'\"]") or value:find(":%s") or value:find("%s$")
      or value == "null" or value == "true" or value == "false" or value == "~" or tonumber(value) then
      return nil, "Unsupported plain string; quote it"
    end
    result = value
  end
  if not result or result == "" or result:find("[%c]") then
    return nil, "Expected a non-empty single-line string"
  end
  return result
end

local function safe_name(name)
  return name and name:match("^[%w_][%w_.%-]*$") and name ~= "." and name ~= ".."
end

-- Validate the parsed groups and derive a unique checkout path from each URL.
local function validate_groups(groups)
  local seen = {}
  if #groups == 0 then
    return nil, "No groups"
  end
  for _, item in ipairs(groups) do
    if not safe_name(item.dir) or not item.has_repos or #item.repos == 0 then
      return nil, "Each group needs a safe dir and non-empty repos list"
    end
    if seen[item.dir] then
      return nil, "Duplicate group directory: " .. item.dir
    end
    seen[item.dir] = true
    item.has_repos = nil
    for _, entry in ipairs(item.repos) do
      entry.dir = item.dir
      if not entry.url then
        return nil, "Each repository needs a URL"
      end
      if not (entry.url:match("^git@[^%s:]+:[^%s]+$") or entry.url:match("^https://[^%s]+$")
        or entry.url:match("^ssh://[^%s]+$")) then return nil, "Unsupported repository URL" end
      local name = entry.url:match("([^/:]+)$")
      name = name and name:gsub("%.git$", "")
      if not safe_name(name) then
        return nil, "Invalid repository name in URL"
      end
      entry.name = name
      entry.path = item.dir .. "/" .. name
      if seen[entry.path] then
        return nil, "Duplicate repository path: " .. entry.path
      end
      seen[entry.path] = true
    end
  end
  return groups
end

-- Parse the documented block-list subset of YAML into groups, or return an error.
function M.parse(text)
  local groups, group = {}, nil
  local function fail(line, message) return nil, "line " .. line .. ": " .. message end
  local function set(object, key, value, line)
    if object[key] ~= nil then
      return fail(line, "Duplicate " .. key)
    end
    local parsed, err = scalar(value)
    if not parsed then
      return fail(line, err)
    end
    object[key] = parsed
    return true
  end
  local line_number = 0
  for raw_line in (text .. "\n"):gmatch("(.-)\n") do
    line_number = line_number + 1
    local line = raw_line:gsub("\r$", "")
    if line:find("\t") then
      return fail(line_number, "Tabs are not supported")
    end
    if not line:match("^%s*$") and not line:match("^%s*#") then
      local indent, body = line:match("^( *)(.*)$")
      local n = #indent
      local key, value
      if n == 0 then
        key, value = body:match("^%- ([%w_]+):%s*(.*)$")
        if key ~= "dir" then
          return fail(line_number, "Expected a group directory")
        end
        group = { repos = {} }
        groups[#groups + 1] = group
        local ok, err = set(group, key, value, line_number)
        if not ok then
          return nil, err
        end
      elseif n == 2 and group then
        key, value = body:match("^([%w_]+):%s*(.*)$")
        if key == "repos" then
          if group.has_repos or (value ~= "" and not value:match("^#")) then
            return fail(line_number, "Expected repos list")
          end
          group.has_repos = true
        elseif key == "dir" then
          local ok, err = set(group, key, value, line_number)
          if not ok then
            return nil, err
          end
        else return fail(line_number, "Unknown group field") end
      elseif n == 4 and group and group.has_repos then
        value = body:match("^%- (.+)$")
        if not value then
          return fail(line_number, "Expected a repository URL")
        end
        local repo = { dir = group.dir }
        group.repos[#group.repos + 1] = repo
        local ok, err = set(repo, "url", value, line_number)
        if not ok then
          return nil, err
        end
      else return fail(line_number, "Unsupported structure or indentation") end
    end
  end
  return validate_groups(groups)

end

return M
