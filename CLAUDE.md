# CLAUDE.md

Docker Compose setup for running WordPress locally on `https://<name>.localhost`. The repo holds only orchestration, config and helper scripts; `wordpress/`, `db/`, `certs/` and `.env` are gitignored and created on first run. README.md describes usage; this file covers what is needed to change the code.

## Architecture

- `caddy` (`caddy:2`) owns the network namespace: it publishes `HTTP_PORT`/`HTTPS_PORT`, and `wordpress` and `wpcli` join it with `network_mode: service:caddy`. Requests from PHP to its own `*.localhost` domains therefore reach Caddy on 127.0.0.1 (libcurl resolves `*.localhost` to loopback), which makes wp-cron, Site Health and other loopback requests work. Caddy passes PHP to `127.0.0.1:9000`. Do not move PHP back to a separate network or `wordpress:9000`; the loopback breaks.
- HTTPS uses a certificate from mkcert on the host (`certs/cert.pem`, `certs/key.pem`, `certs/hosts` lists its names). `scripts/start.sh` makes it for `SITE_HOST`, `*.SITE_HOST` and the other `wp_blogs` domains; `update_cert` in `scripts/lib.sh` remakes it when that list changes and reloads Caddy with `caddy reload --force`. The Caddyfile has one catch-all `https://` site plus rewrites for subdirectory multisite.
- `wordpress` and `wpcli` run as `WP_USER`, the owner of `./wordpress`, set by `scripts/lib.sh` (`.env` overrides it). The image generates `wp-config.php` only when it is missing.
- `wpcli` sits behind the `cli` profile: `docker compose run --rm wpcli wp <cmd>`. Always pass `wp` explicitly.
- Multisite constants live in a `// BEGIN docker-local` … `// END docker-local` block that `scripts/update-wp-config.sh` writes from `WP_MULTISITE`/`SITE_HOST`; it also deletes `WP_HOME`/`WP_SITEURL`, since the database holds the URLs.

## Scripts

- Every script starts with `source "$(dirname "$0")/lib.sh"`, which moves to the project root, so scripts run from any folder and use root-relative paths. `lib.sh` has no shebang and is never executed.
- Load `.env` with `load_env [hard|soft]` and check it with `require_vars`. Ask y/N questions with `confirm`, which takes `YES=1` when there is no terminal; never call `read` for a yes/no question directly. Reach MySQL through `db_mysql`/`db_query`, which keep the root password out of the process list.
- Status output uses one emoji per line (`✅`, `❌`, `⚠️`, `ℹ️`, …), as in the existing scripts.
- Under `set -e`, end an early exit from a function with `return 0`.
- `update-db-domains.sh` replaces domains with regex `search-replace`: `(?<![a-z0-9-])` and `(?![a-z0-9-])` bound the domain, and a lookahead for the new domain's suffix keeps a second run from changing anything. Keep both properties when changing the patterns, and test them with PHP's `preg_replace`, which WP-CLI uses.
- `import-db.sh` always empties the database before importing; importing on top of existing tables duplicates rows and leaves tables without primary keys.
