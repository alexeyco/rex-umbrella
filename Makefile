LUA_IMAGE := akorn/lua:5.1-alpine
DOCKER_RUN = docker run --rm -v "$(CURDIR):/work" -w /work --entrypoint sh $(LUA_IMAGE) -c

.PHONY: help check test

help:
	@printf '%s\n' 'Targets:' '  help  Show this help.' '  check Check Lua syntax with Lua 5.1.' '  test  Run tests with Lua 5.1.'

check:
	$(DOCKER_RUN) 'luac -p lua/rex_umbrella.lua tests/test_rex_umbrella.lua'

test:
	$(DOCKER_RUN) 'lua tests/test_rex_umbrella.lua'
