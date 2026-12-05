"""Exercise deletion against disposable local Git repositories."""

import subprocess
import tempfile
from pathlib import Path


def run(*argv, cwd=None):
    result = subprocess.run(argv, cwd=cwd, capture_output=True, text=True)
    if result.returncode:
        raise RuntimeError(result.stderr.strip())
    return result.stdout.strip()


def git(repo, *argv):
    return run("git", "-C", str(repo), *argv)


def commit(repo, message):
    git(repo, "add", "tracked")
    git(
        repo,
        "-c", "user.name=Integration Test",
        "-c", "user.email=integration@example.test",
        "commit", "-qm", message,
    )


LUA_DRIVER = r"""
local root, origin, module = ...
local function quote(value)
  return "'" .. value:gsub("'", "'\\''") .. "'"
end

rex = {
  exec = function(argv, opts)
    local parts = {}
    for _, value in ipairs(argv) do
      parts[#parts + 1] = quote(value)
    end
    local cwd = opts.cwd and ("cd " .. quote(opts.cwd) .. " && ") or ""
    local pipe = assert(io.popen(cwd .. table.concat(parts, " ")
      .. " 2>&1; printf '\\n__EXIT__%s\\n' \"$?\""))
    local output = pipe:read("*a")
    pipe:close()
    local text, code = output:match("^(.*)\n__EXIT__(%d+)\n$")
    assert(code, "Could not read command status")
    code = tonumber(code)
    return { ok = code == 0, code = code, stdout = text, stderr = text }
  end,
}

local Deletion = dofile(module)
local status, reason = Deletion.new(root, {
  dir = "group",
  path = "group/origin",
  url = origin,
}):remove()
print(status .. ":" .. (reason or ""))
"""


def main():
    project = Path.cwd().resolve()
    module = project / "lua" / "delete.lua"

    with tempfile.TemporaryDirectory(prefix=".integration-", dir=project) as temp:
        base = Path(temp).resolve()
        origin = base / "origin.git"
        seed = base / "seed"

        run("git", "-c", "init.defaultBranch=master", "init", "-q", "--bare", str(origin))
        run("git", "-c", "init.defaultBranch=master", "init", "-q", str(seed))
        (seed / "tracked").write_text("published\n", encoding="utf-8")
        commit(seed, "Published")
        git(seed, "remote", "add", "origin", str(origin))
        git(seed, "push", "-q", "-u", "origin", "master")

        driver = base / "driver.lua"
        driver.write_text(LUA_DRIVER, encoding="utf-8")

        for scenario in ("clean", "unpublished", "reflog", "ignored"):
            workspace = base / scenario
            checkout = workspace / "group" / "origin"
            checkout.parent.mkdir(parents=True)
            run("git", "clone", "-q", str(origin), str(checkout))

            if scenario in ("unpublished", "reflog"):
                (checkout / "tracked").write_text("local\n", encoding="utf-8")
                commit(checkout, "Local")
                if scenario == "reflog":
                    git(checkout, "reset", "--hard", "HEAD~1")
            elif scenario == "ignored":
                (checkout / ".git" / "info" / "exclude").write_text(
                    "ignored-file\n", encoding="utf-8"
                )
                (checkout / "ignored-file").write_text("local\n", encoding="utf-8")

            result = run("lua", str(driver), str(workspace), str(origin), str(module))
            expected = "Deleted:" if scenario == "clean" else "Skipped:"
            assert result.startswith(expected), f"{scenario}: {result}"
            assert checkout.exists() == (scenario != "clean"), scenario
            print(f"{scenario}: {result}")


if __name__ == "__main__":
    main()
