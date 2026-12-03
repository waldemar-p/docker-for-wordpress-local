# Local Docker setup

WordPress (php-fpm), Caddy and MySQL. Sites run on `*.localhost` domains over HTTPS. Browsers resolve these domains without `/etc/hosts` entries.

## Setup

1. `cp .env.example .env` and fill it in. Comments there explain the values beyond the database credentials.
2. Put WordPress into `wordpress/`.
3. `./fill-wp-config-creds.sh` writes the DB credentials and the multisite settings into `wordpress/wp-config.php` and removes `WP_HOME` and `WP_SITEURL`. Run it again after every change to `.env`.
4. `./start.sh` starts the containers and prints the URL, e.g. `https://wpproject.localhost`.

Caddy publishes `HTTP_PORT` (default 80, redirects to HTTPS) and `HTTPS_PORT` (default 443) on the host. Only one project at a time can hold a port. If something else holds one (a local nginx, another project's container), `start.sh` asks whether to stop it. Say no and set other ports to run both. Multisite only works on 443. The database is published on `DB_PORT` (default 3306) for database tools; a second project running at the same time needs another one.

Start the containers with `./start.sh`, not `docker compose up`: only the script checks the ports and makes the certificate. Run WP-CLI and the other scripts after it.

`./stop.sh` removes the containers and keeps the data. `./stop.sh --purge` asks, then also deletes the images, the database (`db/`) and the certificates (`certs/`). `./import-db.sh` brings the database back from a dump.

## HTTPS certificates

[mkcert](https://github.com/FiloSottile/mkcert#installation) has to be installed, and `mkcert -install` run once per machine. Its CA then counts as trusted in the browsers. `start.sh` makes a certificate in `certs/` for `WP_DOMAIN`, its subdomains and every other domain in the multisite database. `replace-domain.sh` updates it too. After adding a domain in WordPress, run `./start.sh` again.

## WP-CLI

```bash
docker compose run --rm wpcli <command>
```

## Database import

```bash
./import-db.sh dump.sql                          # replaces the database, then its domains
./replace-domain.sh                              # only the domains
./replace-domain.sh client.de client.localhost   # one domain by hand
```

`import-db.sh` asks before it deletes the database and shows the import's errors. Then it runs `replace-domain.sh`.

Without arguments, `replace-domain.sh` reads the domains from the database. The main domain becomes `WP_DOMAIN`, together with its subdomains (`sub.live.de` becomes `sub.wpproject.localhost`). Every other domain of a multisite gets `.localhost` appended (`client.de.localhost`). `http://` becomes `https://`. It uses WP-CLI's `search-replace`, which keeps serialized PHP data intact, unlike `sed`. A second run changes nothing. It lists tables without a primary key, since WP-CLI skips them.

Without a terminal, for example in scripts, the scripts' y/N questions take `YES=1` as yes: `YES=1 ./import-db.sh dump.sql`.

## Multisite

New network, with WordPress installed as a single site and `WP_MULTISITE` still empty:

```bash
docker compose run --rm wpcli core multisite-convert --skip-config            # subdirectory
docker compose run --rm wpcli core multisite-convert --skip-config --subdomains # subdomain
```

Then set `WP_MULTISITE` to `subdirectory` or `subdomain` and run `./fill-wp-config-creds.sh`.

Sites live at `wpproject.localhost/site/` or `site.wpproject.localhost`. A site can also get its own domain, e.g. `client.localhost`: Network Admin > Sites > Edit > Site Address. Logins are per domain.

## Checks

- Tools > Site Health shows no loopback or REST API error.
- `docker compose run --rm wpcli cron test` succeeds.
