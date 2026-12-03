# Local Docker WordPress

WordPress (php-fpm), Caddy and MySQL for local development. Sites run on `*.localhost` domains over HTTPS. Browsers resolve these domains without `/etc/hosts` entries, and the certificate comes from mkcert, so browsers show no warning.

## Quick start

```bash
cp .env.example .env      # fill in credentials, PROJECT_NAME, SITE_HOST
./scripts/start.sh        # frees ports, makes the certificate, starts the stack, offers a setup wizard
```

Then open `https://<SITE_HOST>`. To bring an existing site: put its files into `wordpress/`, start, and let the wizard update `wp-config.php` and import the dump.

The scripts in `scripts/` run from any folder. Without a terminal, their y/N questions take `YES=1` as yes: `YES=1 ./scripts/import-db.sh dump.sql`.

## Requirements

[mkcert](https://github.com/FiloSottile/mkcert#installation) has to be installed, and `mkcert -install` run once per machine. Its CA then counts as trusted in the browsers.

## Containers

- `wordpress`: `wordpress:php8.2-fpm`. The image generates `wordpress/wp-config.php` from the `WORDPRESS_*` variables when it is missing. PHP runs as the owner of `./wordpress` (`WP_USER`), so it can write uploads, caches and `wp-config.php`. Upload and memory limits are in `php/uploads.ini`; after a change run `docker compose restart wordpress`.
- `caddy`: serves the files, passes PHP to php-fpm and terminates HTTPS with the certificate in `certs/`. HTTP redirects to HTTPS. `wordpress` and `wpcli` share its network, so WordPress reaches its own domains (wp-cron, Site Health, loopback requests).
- `db`: `mysql:5.7`, data in `./db`.
- `wpcli`: `wordpress:cli-php8.2`, only for one-off runs: `docker compose run --rm wpcli wp <command>`.

Caddy publishes `HTTP_PORT` (default 80) and `HTTPS_PORT` (default 443), the database `DB_PORT` (default 3306) for database tools. Only one project at a time can hold a port. If something else holds one (a local nginx, another project's container), `start.sh` asks whether to stop it and remembers it, so `remove-all.sh` can start it again. Say no and set other ports to run both. Multisite only works on 443.

Start the containers with `./scripts/start.sh`, not `docker compose up`: only the script checks the ports, sets `WP_USER` and makes the certificate.

## Scripts

| Script | Purpose |
| --- | --- |
| `start.sh [--no-wizard]` | Frees the ports, makes the certificate, starts the stack, checks the WordPress files with `scan-wp-files.sh` (stops the stack when core is incomplete), adds multisite domains to the certificate. In a terminal it then offers the wizard: `update-wp-config.sh`, then `import-db.sh`. |
| `import-db.sh [file.sql]` | Asks, empties the database, imports the dump (default `db.sql`), shows the import errors, then runs `update-db-domains.sh`. |
| `update-db-domains.sh [old [new]]` | Replaces domains in all tables, see below. |
| `update-wp-config.sh` | Writes the `.env` credentials, prefix, `DB_HOST=db:3306` and the multisite settings into an existing `wp-config.php` and removes `WP_HOME` and `WP_SITEURL`. Run it after every change to `.env`. |
| `scan-wp-files.sh [dir]` | Checks that WordPress core is complete (fatal), reports files that do not belong to a standard install and core files that fail `wp core verify-checksums`. Deletes nothing; the output also goes to `wp-scan-report.txt`. |
| `remove-all.sh [-y]` | Removes the containers, `./db` and `./certs`, asks separately about `./wordpress`, then offers to restart what `start.sh` stopped. `-y` removes everything without asking. |
| `reset-state.sh [-y]` | `remove-all.sh`, then `start.sh`. |

To stop without deleting anything: `docker compose down`.

A lone `wp-config-sample.php` checksum mismatch in `scan-wp-files.sh` is expected: the WordPress Docker image ships a modified sample file.

## Domains in the database

Without arguments, `update-db-domains.sh` reads the domains from the database. The main domain becomes `SITE_HOST`, together with its subdomains (`sub.live.de` becomes `sub.wpproject.localhost`). Every other domain of a multisite gets `.localhost` appended (`client.de.localhost`). `http://` becomes `https://`, also in JSON-escaped URLs. It uses WP-CLI's `search-replace`, which keeps serialized PHP data intact, unlike `sed`. A second run changes nothing. It lists tables without a primary key, since WP-CLI skips them, and updates the certificate.

Afterwards it lists files in `wp-content/` that still contain an old domain and offers to replace it there too (default no, `REPLACE_FILES=1` without a terminal).

`WORDPRESS_TABLE_PREFIX` must match the imported database exactly, or the script finds no domain.

## Multisite

New network, with WordPress installed as a single site and `WP_MULTISITE` still empty:

```bash
docker compose run --rm wpcli wp core multisite-convert --skip-config               # subdirectory
docker compose run --rm wpcli wp core multisite-convert --skip-config --subdomains  # subdomain
```

Then set `WP_MULTISITE` to `subdirectory` or `subdomain` and run `./scripts/update-wp-config.sh`.

Sites live at `wpproject.localhost/site/` or `site.wpproject.localhost`. A site can also get its own domain, e.g. `client.localhost`: Network Admin > Sites > Edit > Site Address, then run `./scripts/start.sh` again for the certificate. Logins are per domain.

## Checks

- Tools > Site Health shows no loopback or REST API error.
- `docker compose run --rm wpcli wp cron test` succeeds.
