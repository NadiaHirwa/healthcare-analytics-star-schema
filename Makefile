-include .env
export

MYSQL_CONTAINER := healthcare_analytics_db
MYSQL_EXEC      := docker exec -i $(MYSQL_CONTAINER) mysql -u root -p$(MYSQL_ROOT_PASSWORD) $(MYSQL_DATABASE)

.DEFAULT_GOAL := help

.PHONY: help env up down down-v restart ps logs shell mysql-shell \
        oltp volume queries star etl test load-all reset

help: ## Show this help
	@echo "Usage: make <target>"
	@echo ""
	@grep -hE '^[a-zA-Z_-]+:.*?## .*$$' $(MAKEFILE_LIST) | sort | awk 'BEGIN {FS = ":.*?## "}; {printf "  \033[36m%-14s\033[0m %s\n", $$1, $$2}'

env: ## Create .env from .env.example if it doesn't exist yet
	@test -f .env || cp .env.example .env

up: env ## Start MySQL + Adminer containers
	docker compose up -d

down: ## Stop containers, keep the data volume
	docker compose down

down-v: ## Stop containers and delete the data volume
	docker compose down -v

restart: down up ## Restart containers

ps: ## Show container status
	docker compose ps

logs: ## Tail container logs
	docker compose logs -f

shell: ## Open a bash shell inside the MySQL container
	docker exec -it $(MYSQL_CONTAINER) bash

mysql-shell: ## Open an interactive MySQL client shell
	docker exec -it $(MYSQL_CONTAINER) mysql -u root -p$(MYSQL_ROOT_PASSWORD) $(MYSQL_DATABASE)

oltp: ## Load the normalized OLTP schema + 4-row sample data
	$(MYSQL_EXEC) < sql/oltp_schema.sql

volume: ## Generate ~52,000 synthetic encounters on top of the sample data
	$(MYSQL_EXEC) < sql/generate_volume.sql

queries: ## Run the 4 business questions against the OLTP schema ("before")
	$(MYSQL_EXEC) < sql/query_analysis_queries.sql

star: ## Create the star schema tables
	$(MYSQL_EXEC) < sql/star_schema.sql

etl: ## Populate the star schema from the OLTP layer
	$(MYSQL_EXEC) < sql/etl_load.sql

test: ## Run parity checks: star schema vs OLTP source
	$(MYSQL_EXEC) < tests/parity_checks.sql

load-all: oltp volume queries star etl test ## Run the full pipeline in order: schema, volume, queries, star schema, ETL, parity checks

reset: down-v up ## Wipe the data volume and start fresh containers
