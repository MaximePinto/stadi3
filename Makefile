.PHONY: help build install up down restart shell composer console test phpstan tailwind tailwind-watch migration migrate fixtures logs

help: ## Affiche les commandes disponibles
	@grep -E '^[a-zA-Z_-]+:.*?## ' $(MAKEFILE_LIST) | awk 'BEGIN {FS = ":.*?## "}; {printf "\033[32m%-16s\033[0m %s\n", $$1, $$2}'

build: ## Construit l'image Docker de l'app
	docker compose build

install: ## Installe les dépendances PHP
	docker compose run --rm app composer install

up: ## Démarre les services en arrière-plan
	docker compose up -d

down: ## Arrête les services
	docker compose down

restart: ## Redémarre les services
	docker compose restart

shell: ## Ouvre un shell dans le container app
	docker compose run --rm app bash

composer: ## Lance Composer: make composer CMD="require twig"
	docker compose run --rm app composer $(CMD)

console: ## Lance bin/console: make console CMD="debug:router"
	docker compose run --rm app php bin/console $(CMD)

test: ## Lance PHPUnit
	docker compose run --rm app php bin/phpunit

phpstan: ## Lance PHPStan
	docker compose run --rm app vendor/bin/phpstan analyse

tailwind: ## Compile le CSS Tailwind
	docker compose run --rm app php bin/console tailwind:build

tailwind-watch: ## Compile Tailwind en mode watch
	docker compose run --rm app php bin/console tailwind:build --watch

migration: ## Génère une migration Doctrine
	docker compose run --rm app php bin/console make:migration

migrate: ## Exécute les migrations Doctrine
	docker compose run --rm app php bin/console doctrine:migrations:migrate --no-interaction

fixtures: ## Charge les fixtures Doctrine
	docker compose run --rm app php bin/console doctrine:fixtures:load --no-interaction

logs: ## Affiche les logs Docker
	docker compose logs -f
