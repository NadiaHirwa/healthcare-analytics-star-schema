-include .env
export

MYSQL_CONTAINER := healthcare_analytics_db
MYSQL_ENV       := -e MYSQL_PWD=$(MYSQL_ROOT_PASSWORD)
MYSQL_EXEC      := docker exec -i $(MYSQL_ENV) $(MYSQL_CONTAINER) mysql -u root $(MYSQL_DATABASE)

.DEFAULT_GOAL := help

.PHONY: help env up oltp volume queries star etl test parity load-all \
        mysql-shell shell ps logs restart down down-v reset star-queries

help: ## Show this help
	@echo "Usage: make <target>"
	@echo ""
	@grep -hE '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

env: ## Create .env from .env.example if it doesn't exist yet
	@test -f .env || cp .env.example .env

up: env ## Start MySQL + Adminer containers
	docker compose up -d

oltp: ## Load the normalized OLTP schema + 4-row sample data
	$(MYSQL_EXEC) < sql/oltp_schema.sql

volume: ## Generate ~52,000 synthetic encounters on top of the sample data
	$(MYSQL_EXEC) < sql/generate_volume.sql

queries: ## Run the 4 business questions against the OLTP schema, timed in ms, saved to output/q1.txt..q4.txt
	@bash scripts/run_queries.sh

star: ## Create the star schema tables
	$(MYSQL_EXEC) < sql/star_schema.sql

etl: ## Populate the star schema from the OLTP layer
	$(MYSQL_EXEC) < sql/etl_load.sql

load-all: oltp volume queries star etl test ## Run the full pipeline in order: schema, volume, queries, star schema, ETL, parity checks

mysql-shell: ## Open an interactive MySQL client shell
	docker exec -it $(MYSQL_ENV) $(MYSQL_CONTAINER) mysql -u root $(MYSQL_DATABASE)

shell: ## Open a bash shell inside the MySQL container
	docker exec -it $(MYSQL_CONTAINER) bash

ps: ## Show container status
	docker compose ps

logs: ## Tail container logs
	docker compose logs -f

restart: down up ## Restart containers

down: ## Stop containers, keep the data volume
	docker compose down

down-v: ## Stop containers and delete the data volume
	docker compose down -v

reset: down-v up ## Wipe the data volume and start fresh containers

test: ## Run parity checks: star schema vs OLTP source
	$(MYSQL_EXEC) < tests/parity_checks.sql

parity: ## Run all 4 rigorous parity tests (tests/parity/q*.sql)
	@for f in tests/parity/*.sql; do \
		echo ">> $$f"; \
		$(MYSQL_EXEC) < $$f; \
		echo ""; \
	done

star-queries: ## Run the 4 star schema queries, timed in ms, saved to output/sq1.txt..sq4.txt
	@bash scripts/run_star_queries.sh