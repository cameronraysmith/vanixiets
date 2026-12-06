.DEFAULT_GOAL := verify
TOOLS:=nix
CACHE::=none

.PHONY: bootstrap
bootstrap: ## Install the tools
	@bash scripts/bootstrap/bootstrap.sh

verify: ## Check the installation
	@bash scripts/bootstrap/verify.sh

%:
	@:
