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
