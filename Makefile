# Short names for the scripts. "make" alone lists them.
.DEFAULT_GOAL := help
IMAGE ?= $(shell cat state/current-image 2>/dev/null)
COMPOSE = APP_IMAGE="$(IMAGE)" docker compose

.PHONY: help up status logs backup drill rollback lint test test-addon scan down

help: ## Show this list
	@awk -F ':.*## ' '/^[a-z-]+:.*## / { printf "  make %-12s %s\n", $$1, $$2 }' $(MAKEFILE_LIST)

up: ## Get FleetOps, build it and start everything
	./scripts/setup.sh
	./scripts/fetch-source.sh
	image="$$(./scripts/build.sh)" && ./scripts/deploy.sh "$$image"

status: ## Show the running containers
	@$(COMPOSE) ps --format 'table {{.Service}}\t{{.Status}}\t{{.Ports}}'

logs: ## Follow the Odoo and proxy logs
	$(COMPOSE) logs --tail 100 --follow odoo caddy

backup: ## Back up now
	./scripts/backup.sh

drill: ## Prove that the newest backup can be restored
	./scripts/restore-drill.sh

rollback: ## Go back to the version before the last release
	./scripts/rollback.sh

lint: ## Check all files
	./scripts/lint.sh

test: ## Test the scripts
	./scripts/test-scripts.sh

test-addon: ## Run the FleetOps tests in the current image
	./scripts/test-addon.sh "$(IMAGE)"

scan: ## Scan the current image for known security holes
	./scripts/scan.sh "$(IMAGE)"

down: ## Stop everything. The data stays
	$(COMPOSE) down
