# Developer entry point. Run `make help` to list commands.

COMPOSE := docker compose -f infrastructure/docker/compose.yaml
EMULATOR := $(HOME)/Library/Android/sdk/emulator/emulator
AVD      ?= FishTactix_API_31
ADB     := $(if $(wildcard $(HOME)/Library/Android/sdk/platform-tools/adb),$(HOME)/Library/Android/sdk/platform-tools/adb,adb)
# Flutter SDK: the copy in ./flutter if present, otherwise the one on PATH.
FLUTTER := $(if $(wildcard flutter/bin/flutter),$(CURDIR)/flutter/bin/flutter,flutter)
DART    := $(if $(wildcard flutter/bin/dart),$(CURDIR)/flutter/bin/dart,dart)
RESEARCH_PYTHON ?= python3
EXEC    := $(COMPOSE) exec app
export HOST_UID := $(shell id -u)
export HOST_GID := $(shell id -g)

.DEFAULT_GOAL := help
.PHONY: help setup up down restart logs sh composer artisan migrate fresh test lint fix analyse check openapi hooks mobile-get mobile-gen mobile-check mobile-aab mobile-run mobile-run-device mobile-emulator admin-npm admin-check research-check geodata-check

help: ## Show available commands
	@grep -E '^[a-z-]+:.*## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*## "}; {printf "  \033[36m%-10s\033[0m %s\n", $$1, $$2}'

setup: hooks ## First-time setup: build images, install dependencies, migrate
	$(COMPOSE) build --pull
	$(COMPOSE) up -d
	test -f backend/.env || cp backend/.env.example backend/.env
	$(EXEC) composer install
	$(EXEC) php artisan key:generate
	$(EXEC) php artisan migrate

up: ## Start the environment
	$(COMPOSE) up -d

down: ## Stop the environment
	$(COMPOSE) down

restart: ## Restart all services
	$(COMPOSE) restart

logs: ## Follow logs of all services
	$(COMPOSE) logs -f

sh: ## Shell inside the PHP container
	$(EXEC) bash

composer: ## Run Composer: make composer c="require foo/bar"
	$(EXEC) composer $(c)

artisan: ## Run Artisan: make artisan c="route:list"
	$(EXEC) php artisan $(c)

migrate: ## Apply database migrations
	$(EXEC) php artisan migrate

fresh: ## Recreate the database from scratch
	$(EXEC) php artisan migrate:fresh --seed

test: ## Run the test suite
	$(EXEC) composer test

lint: ## Check code style
	$(EXEC) composer lint

fix: ## Fix code style
	$(EXEC) composer fix

analyse: ## Run static analysis
	$(EXEC) composer analyse

check: ## Run everything CI runs: style, static analysis, tests
	$(EXEC) composer check

openapi: ## Regenerate public and admin OpenAPI documents from the code
	$(EXEC) composer openapi

mobile-get: ## Mobile: fetch dependencies and generate localizations
	cd mobile && $(FLUTTER) pub get

mobile-gen: ## Mobile: regenerate code (Drift) after changing tables
	cd mobile && $(DART) run build_runner build --delete-conflicting-outputs

mobile-check: ## Mobile: everything CI runs (format, analysis, tests)
	cd mobile && $(DART) format --output=none --set-exit-if-changed lib test integration_test
	cd mobile && $(FLUTTER) analyze
	cd mobile && $(FLUTTER) test

mobile-aab: ## Mobile: release AAB for staging (unsigned without android/key.properties)
	cd mobile && $(FLUTTER) build appbundle --release --dart-define-from-file=config/staging.json

mobile-emulator: ## Mobile: start the Android emulator (AVD, default FishTactix_API_31)
	$(EMULATOR) -avd $(AVD) -no-boot-anim >/dev/null 2>&1 &
	$(ADB) wait-for-device shell 'while [ "$$(getprop sys.boot_completed)" != 1 ]; do sleep 1; done'

mobile-run: ## Mobile: run the dev build on an emulator (API at 10.0.2.2)
	cd mobile && $(FLUTTER) run --dart-define-from-file=config/dev.json

mobile-run-device: ## Mobile: run the dev build on a USB phone (API via adb reverse)
	$(ADB) reverse tcp:8080 tcp:8080
	cd mobile && $(FLUTTER) run --dart-define-from-file=config/dev-device.json

admin-npm: ## Admin: run npm in the container: make admin-npm c="install foo"
	$(COMPOSE) run --rm --no-deps admin npm $(c)

admin-check: ## Admin: everything CI runs (format, lint, types, tests, build)
	$(COMPOSE) run --rm --no-deps admin sh -c "npm install --no-audit --no-fund && npm run format:check && npm run lint && npm run type-check && npm run test:unit && npm run build-only"

hooks: ## Install git hooks
	git config core.hooksPath .githooks

research-check: ## Research: lint, format and offline tests (install tools/bite_research/requirements-dev.txt first)
	$(RESEARCH_PYTHON) -m ruff check tools/bite_research
	$(RESEARCH_PYTHON) -m ruff format --check tools/bite_research
	$(RESEARCH_PYTHON) -m unittest discover -s tools/bite_research/tests -v

geodata-check: ## Geodata tools: lint, format and offline tests
	$(RESEARCH_PYTHON) -m ruff check tools/geodata
	$(RESEARCH_PYTHON) -m ruff format --check tools/geodata
	$(RESEARCH_PYTHON) -m unittest discover -s tools/geodata/tests -v
