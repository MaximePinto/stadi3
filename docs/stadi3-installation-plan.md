# Stadi3 Installation Plan

> **Objectif :** créer le socle technique de Stadi3, une application Symfony 7 server-rendered pour la création de builds Overwatch 2 Stadium.
>
> Ce document est un plan d'installation. Il ne décrit pas encore les fonctionnalités métier.

## Besoin recadré

Décisions structurantes validées qui orientent tout le plan :

- **Tout dans Docker, host minimal.** PHP 8.4 et Composer tournent dans des conteneurs. Le host WSL n'a besoin que de **Docker** (plus besoin d'installer PHP ni Composer en WSL).
- **Serveur : FrankenPHP** (Caddy + PHP). Proche de la prod, routing Symfony correct, excellent avec Turbo (et Mercure intégré plus tard).
- **Front : 100 % Symfony UX, sans Node/npm.** AssetMapper sert le JS via importmap (pas de bundler), Stimulus gère l'interactivité, Turbo la navigation, LiveComponents les composants réactifs, et Tailwind est compilé via `symfonycasts/tailwind-bundle` (binaire standalone, aucune dépendance Node).
- **OverFast API** sera consommée à distance plus tard, pas installée localement.

### Front : de quoi on a réellement besoin

| Besoin | Outil | Node requis |
| --- | --- | --- |
| Servir JS/CSS sans bundler | AssetMapper (importmap) | non |
| Interactivité légère | Stimulus (`symfony/stimulus-bundle`) | non |
| Navigation SPA-like + frames | Turbo (`symfony/ux-turbo`) | non |
| Composants réactifs (éditeur de build) | LiveComponents (`symfony/ux-live-component`) | non |
| CSS utilitaire | Tailwind (`symfonycasts/tailwind-bundle`) | non |

→ Conséquence : **pas de `package.json`, pas de `node_modules`, pas de `tailwind.config.js`** (Tailwind v4 se configure en CSS).

LiveComponents est installé dès le bootstrap : c'est le cœur de l'éditeur de build, et le valider tout de suite prouve que la stack front fonctionne de bout en bout.

## Stack validée

```text
Symfony 7 skeleton
Twig
AssetMapper
Stimulus (symfony/stimulus-bundle)
Symfony UX Turbo
Symfony UX LiveComponent
Tailwind CSS (symfonycasts/tailwind-bundle, sans Node)
Doctrine ORM
MariaDB 11.4
FrankenPHP (PHP 8.4)
Docker + Docker Compose
MailDev
Makefile
PHPUnit
PHPStan (+ phpstan-symfony)
```

Contraintes validées :

- pas de DDEV ;
- pas de `docker-compose`, uniquement `docker compose` ;
- pas de `webapp`, installation explicite des packages ;
- pas de frontend Vue/Nuxt séparé ;
- pas de Node/npm : build du front via AssetMapper + `tailwind-bundle` ;
- Makefile, pas Justfile ;
- OverFast API sera consommée à distance plus tard.

---

## 1. Préparer l'environnement

Comme tout est buildé dans Docker, le seul prérequis host est Docker.

```bash
docker --version
docker compose version
```

Constat / prérequis à corriger avant exécution :

- activer Docker Desktop **WSL integration** ;
- vérifier que `docker compose` (v2, sous-commande) fonctionne ;
- PHP et Composer côté host **ne sont pas nécessaires** : le skeleton se crée via un conteneur `composer`, et tout le reste tourne dans l'image FrankenPHP (PHP 8.4).

---

## 2. Structure cible

Projet cible :

```text
/home/mpinto/projet/stadi3/stadi3/
├── .git/
├── .env
├── .env.local
├── Dockerfile
├── Caddyfile
├── compose.yaml
├── Makefile
├── composer.json
├── composer.lock
├── importmap.php
├── config/
├── migrations/
├── public/
├── src/
├── templates/
├── assets/
│   ├── app.js
│   ├── controllers/
│   └── styles/
│       └── app.css
├── tests/
└── phpstan.dist.neon
```

Notes :

- pas de `package.json` ni de `node_modules` ;
- `importmap.php` est généré par AssetMapper ;
- Le dossier existe déjà et ne contient que `.git`, donc Symfony peut être initialisé directement dedans.

---

## 3. Créer le skeleton Symfony (via conteneur, sans Composer host)

Depuis `/home/mpinto/projet/stadi3/stadi3` :

```bash
docker run --rm -v "$(pwd):/app" -w /app composer:2 \
  create-project symfony/skeleton:"7.*" .
```

Si Composer refuse car le dossier n'est pas vide (présence de `.git`), créer dans un sous-dossier temporaire puis remonter le contenu :

```bash
docker run --rm -v "$(pwd):/app" -w /app composer:2 \
  create-project symfony/skeleton:"7.*" tmp_skeleton
# déplacer le contenu de tmp_skeleton/ (y compris les fichiers cachés) à la racine, puis :
rm -rf tmp_skeleton
```

Commandes volontairement évitées :

```bash
symfony new . --webapp
composer require webapp
```

Raison : contrôler exactement les dépendances installées.

---

## 4. Infrastructure Docker d'abord, puis packages

Les `composer require` doivent tourner dans l'image **app** (PHP 8.4 + extensions) pour que les checks de plateforme soient corrects. On crée donc d'abord le `Dockerfile`, le `Caddyfile`, le `compose.yaml` et le `Makefile` (sections 5 à 9), puis on construit l'image :

```bash
make build
```

Packages applicatifs (lancés dans le conteneur via `make composer`) :

```bash
make composer CMD="require twig"
make composer CMD="require symfony/asset-mapper"
make composer CMD="require symfony/stimulus-bundle"
make composer CMD="require symfony/ux-turbo"
make composer CMD="require symfony/ux-live-component"
make composer CMD="require symfony/orm-pack"
make composer CMD="require symfony/form"
make composer CMD="require symfony/validator"
make composer CMD="require symfony/security-bundle"
make composer CMD="require symfony/mailer"
make composer CMD="require symfonycasts/tailwind-bundle"
```

Packages de développement :

```bash
make composer CMD="require --dev symfony/maker-bundle"
make composer CMD="require --dev doctrine/doctrine-fixtures-bundle"
make composer CMD="require --dev symfony/test-pack"
make composer CMD="require --dev phpstan/phpstan"
make composer CMD="require --dev phpstan/phpstan-symfony"
make composer CMD="require --dev phpstan/extension-installer"
```

Notes :

- `symfony/ux-live-component` tire automatiquement `symfony/ux-twig-component` (Twig Components).
- `symfony/test-pack` tire déjà `phpunit/phpunit` : pas besoin de le requérir séparément.
- `phpstan/phpstan-symfony` + `phpstan/extension-installer` sont nécessaires pour que PHPStan comprenne le container Symfony (sinon faux positifs dès le niveau 8).

---

## 5. Dockerfile (FrankenPHP)

Créer `Dockerfile`.

Responsabilités :

- image FrankenPHP basée sur PHP 8.4 ;
- extensions nécessaires à Symfony et Doctrine ;
- Composer ;
- configuration serveur via `Caddyfile`.

Contenu cible :

```dockerfile
FROM dunglas/frankenphp:1-php8.4

# Extensions PHP nécessaires à Symfony + Doctrine
RUN install-php-extensions \
    intl \
    pdo_mysql \
    zip \
    opcache \
    mbstring

# Composer (depuis l'image officielle)
COPY --from=composer:2 /usr/bin/composer /usr/bin/composer

WORKDIR /app

# FrankenPHP lit sa config depuis le Caddyfile
COPY Caddyfile /etc/caddy/Caddyfile
```

Notes :

- `install-php-extensions` est fourni dans les images FrankenPHP (inclut le bon mode de compilation, dont `mbstring`).
- PHP 8.4 est fixé par le tag d'image, indépendamment du host.

---

## 6. Caddyfile (config FrankenPHP)

Créer `Caddyfile`. La directive `php_server` gère le routing Symfony (fallback vers `public/index.php`), ce qui corrige le problème du serveur PHP intégré qui renvoyait 404 sur les routes autres que `/`.

```caddyfile
{
	frankenphp
	auto_https off
}

:8000 {
	root * public/
	encode zstd gzip
	php_server
}
```

Notes :

- `auto_https off` + écoute en `:8000` → HTTP simple, pas de gestion de certificat en dev.
- `php_server` applique automatiquement le `try_files … index.php` attendu par Symfony.

---

## 7. Docker Compose

Créer `compose.yaml` (nom de fichier recommandé par la spec Compose actuelle).

Services :

- `app` : FrankenPHP / PHP 8.4 ;
- `database` : MariaDB 11.4 (avec healthcheck) ;
- `maildev` : serveur mail local.

Contenu cible :

```yaml
services:
  app:
    build:
      context: .
      dockerfile: Dockerfile
    container_name: stadi3-app
    working_dir: /app
    ports:
      - "8000:8000"
    volumes:
      - .:/app
    environment:
      APP_ENV: dev
      DATABASE_URL: "mysql://stadi:stadi@database:3306/stadi3?serverVersion=mariadb-11.4.0&charset=utf8mb4"
      MAILER_DSN: smtp://maildev:1025
    depends_on:
      database:
        condition: service_healthy
      maildev:
        condition: service_started

  database:
    image: mariadb:11.4
    container_name: stadi3-database
    ports:
      - "3306:3306"
    environment:
      MARIADB_DATABASE: stadi3
      MARIADB_USER: stadi
      MARIADB_PASSWORD: stadi
      MARIADB_ROOT_PASSWORD: root
    volumes:
      - database-data:/var/lib/mysql
    healthcheck:
      test: ["CMD", "healthcheck.sh", "--connect", "--innodb_initialized"]
      interval: 5s
      timeout: 5s
      retries: 10

  maildev:
    image: maildev/maildev
    container_name: stadi3-maildev
    ports:
      - "1080:1080"
      - "1025:1025"

volumes:
  database-data:
```

Le `condition: service_healthy` garantit que `app` (et les migrations) n'attaquent la base qu'une fois MariaDB réellement prête.

URLs prévues :

- Symfony : `http://localhost:8000` ;
- MailDev : `http://localhost:1080` ;
- MariaDB : `localhost:3306`.

---

## 8. Variables d'environnement

Dans `.env` ou `.env.local` :

```env
APP_ENV=dev
APP_SECRET=change_me
DATABASE_URL="mysql://stadi:stadi@database:3306/stadi3?serverVersion=mariadb-11.4.0&charset=utf8mb4"
MAILER_DSN=smtp://maildev:1025
```

`APP_SECRET` devra être généré proprement au moment de l'installation.

---

## 9. Makefile

Créer `Makefile`. Objectif : centraliser les commandes de développement.

Contenu cible :

```makefile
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
```

Note : `up` démarre en arrière-plan (`-d`) et `restart` utilise `docker compose restart` — plus de blocage dû à un service lancé en premier plan.

---

## 10. Tailwind CSS (sans Node)

`symfonycasts/tailwind-bundle` télécharge un binaire Tailwind **standalone** (v4) et le branche sur AssetMapper. Aucune dépendance npm/Node.

Initialisation (après `make composer CMD="require symfonycasts/tailwind-bundle"`) :

```bash
make console CMD="tailwind:init"
```

Cela crée `assets/styles/app.css` avec, en v4, une config **CSS-first** :

```css
@import "tailwindcss";

/* Personnalisation éventuelle via @theme { ... } */
```

Build du CSS :

```bash
make tailwind          # build unique
make tailwind-watch    # mode watch
```

Dans `templates/base.html.twig`, le CSS compilé est servi par AssetMapper (le bundle réécrit `app.css` vers sa version compilée). Pas de `tailwind.config.js` : la config v4 se fait dans le CSS.

---

## 11. Première page Symfony

Créer une page d'accueil minimale qui valide **toute** la stack front : Twig + AssetMapper + Stimulus + Turbo + LiveComponent.

Fichiers concernés :

```text
src/Controller/HomeController.php
src/Twig/Components/Counter.php        # LiveComponent de démonstration
templates/base.html.twig
templates/home/index.html.twig
templates/components/Counter.html.twig
```

Route prévue :

```text
GET /
```

Objectifs :

- afficher une page Stadi 3 ;
- vérifier que Twig fonctionne ;
- vérifier que les assets sont chargés via `importmap` ;
- vérifier qu'un contrôleur Stimulus s'initialise ;
- vérifier que Turbo est actif (chargé automatiquement par `ux-turbo`) ;
- vérifier qu'un **LiveComponent** réactif fonctionne (un simple compteur incrémenté côté serveur sans rechargement de page) — preuve de bout en bout de la stack UX.

---

## 12. Doctrine et MariaDB

Après installation de Doctrine :

```bash
make console CMD="doctrine:database:create --if-not-exists"
make migration
make migrate
```

Note : sans entité métier au démarrage, `make migration` répondra « No changes detected » et `make migrate` n'aura rien à appliquer — c'est attendu. Les premières entités viendront dans une phase suivante :

```text
User
Hero
Patch
Power
Item
Build
BuildPower
BuildItem
Vote
Comment
```

Elles ne font pas partie du bootstrap initial.

---

## 13. MailDev

Configuration Symfony :

```env
MAILER_DSN=smtp://maildev:1025
```

Vérification :

- démarrer Docker Compose ;
- ouvrir `http://localhost:1080` ;
- plus tard, envoyer un mail depuis Symfony pour valider.

MailDev servira pour :

- inscription ;
- reset password ;
- validation email ;
- notifications futures.

---

## 14. PHPStan

Créer `phpstan.dist.neon`. Grâce à `phpstan/extension-installer`, l'extension Symfony est enregistrée automatiquement ; il suffit de pointer le container compilé :

```neon
parameters:
    level: 8
    paths:
        - src
        - tests
    symfony:
        containerXmlPath: var/cache/dev/App_KernelDevDebugContainer.xml
```

Le container doit être compilé au préalable (au moins un `bin/console cache:warmup` en env dev). On pourra viser le niveau 9 ensuite ; le niveau 8 est plus réaliste au démarrage.

Commande :

```bash
make phpstan
```

---

## 15. PHPUnit

`symfony/test-pack` génère la base (et fournit `phpunit/phpunit`).

Commande :

```bash
make test
```

Objectifs initiaux :

- vérifier que PHPUnit démarre ;
- ajouter ensuite un premier test fonctionnel sur `/`.

---

## 16. Vérifications finales

Checks attendus après exécution du plan :

```bash
docker compose config
make build
make install
make up
make console CMD="about"
make console CMD="doctrine:query:sql 'SELECT 1'"
make tailwind
make test
make phpstan
```

Vérifications navigateur :

- `http://localhost:8000` affiche la page Symfony/Stadi (servie par FrankenPHP, routing OK sur toutes les routes) et le compteur LiveComponent réagit sans rechargement ;
- `http://localhost:1080` affiche MailDev.

---

## 17. Suite après installation

Une fois le socle validé, le prochain plan concernera le domaine métier.

Phase 1 : modèle de données Stadium :

```text
Hero
Ability
StadiumPower
StadiumItem
Patch
Build
BuildPower
BuildItem
```

Phase 2 : import OverFast :

```text
client HTTP OverFast
commande app:import:overfast-heroes
mapping vers Doctrine
fixtures locales si l'API est indisponible
```

Phase 3 : interface Turbo + LiveComponents :

```text
liste des héros
détail héros
création de build
aperçu dynamique du build (LiveComponent)
```

Note : la stack réactive (LiveComponents) est déjà en place depuis le bootstrap ; la phase métier la branche sur l'éditeur de build. FrankenPHP embarque par ailleurs un hub **Mercure**, utile plus tard pour du temps réel (votes, notifications) sans service supplémentaire.

Ce plan d'installation est uniquement le socle technique. Il ne crée pas encore les fonctionnalités métier Stadi.
