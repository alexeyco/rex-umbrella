LUA_IMAGE := akorn/lua:5.1-alpine
DOCKER_RUN = docker run --rm -v "$(CURDIR):/work" -w /work --entrypoint sh $(LUA_IMAGE) -c

.PHONY: help
help: ## Show this help.
	@awk 'BEGIN {FS = ":.*## "} /^[a-zA-Z0-9_-]+:.*## / {printf "  \033[38;5;111m%-12s\033[0m %s\n", $$1, $$2} END {print ""}' $(MAKEFILE_LIST)

.PHONY: check
check: ## Check Lua 5.1 syntax.
	$(DOCKER_RUN) 'luac -p lua/*.lua tests/*.lua'

.PHONY: test
test: ## Run scenarios with Lua 5.1.
	$(DOCKER_RUN) 'for test in tests/test_*.lua; do lua "$$test" || exit; done'

.PHONY: integration
integration: ## Run local Git integration tests.
	python3 tests/integration_git.py
