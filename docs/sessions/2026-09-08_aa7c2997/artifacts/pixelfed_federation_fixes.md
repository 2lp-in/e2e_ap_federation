# Fixes for Pixelfed Federation

I found three issues preventing Pixelfed from properly federating (following and being followed):

1. **Missing Domain Variables:** The script `data/pixelfed_follow.php` uses `env('MASTODON_DOMAIN')` and other domains to send follow requests, but these variables were not passed into the `pixelfed-web` or `pixelfed-worker` containers in `docker-compose.yml`. As a result, Pixelfed was trying to follow empty or malformed URLs.
2. **Missing Local SSL Certificates in Worker:** Background ActivityPub tasks in Pixelfed (like processing incoming follows or completing outgoing follows) are handled by the `pixelfed-worker` container. This container was not configured with the `caddy_data` volume, which contains the local SSL certificates needed to trust the other instances in the test environment.
3. **Missing Certificate Injection & Restart:** The `setup-federation.sh` script only injected the custom CA certificate and restarted `pixelfed-web`. It completely ignored `pixelfed-worker`, which is precisely the component that makes outgoing server-to-server requests and needs to validate the SSL certificates.

### Changes Made

I have edited the following files:
* `tests/federation/docker-compose.yml`:
  * Added `MASTODON_DOMAIN`, `MISSKEY_DOMAIN`, and `INDIEINABOX_DOMAIN` to both `pixelfed-web` and `pixelfed-worker`.
  * Mounted the `caddy_data` volume into `pixelfed-worker`.
* `tests/federation/setup-federation.sh`:
  * Added the certificate injection command for `pixelfed_worker` alongside `pixelfed_web`.
  * Added `pixelfed-worker` to the list of containers that are restarted to pick up the new local CA certificate.

To test these fixes, you can run the fresh start command.
