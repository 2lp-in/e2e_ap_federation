# e2e_ap_federation

Repositório dedicado aos testes E2E e harnesses de interoperabilidade ActivityPub / IndieWeb originalmente prototipados no repositório `indieinabox` (`tests/federation/`).

## Estrutura

- `harnesses/` — Cópia integral (sem `data/` e `.env` locais) de `tests/federation/` do `indieinabox`:
  - Stack integrada na raiz de `harnesses/` (`docker-compose.yml`, `Caddyfile`, `setup-federation.sh`, `init-dbs.sql`, scripts auxiliares).
  - Harnesses isolados por plataforma (`mastodon/`, `misskey/`, `pixelfed/`, `pleroma/`, `lemmy/`, `bookwyrm/`, `wordpress/`, `yarns/`, `bridgy/`, `aperture/`, `indigenous/`).
- `docs/tickets/` — Transcrição dos tickets `#17`–`#19` (camadas de compatibilidade) e `#25`–`#35` (harnesses Docker de interoperabilidade) exportados do Codeberg (`indieinabox/indieinabox`).
- `docs/sessions/` — Transcrições e artefatos em Markdown das sessões anteriores:
  - `2026-09-08_aa7c2997/` — Setup e depuração da stack integrada (Mastodon, Misskey, Pixelfed).
  - `2026-09-22_e59cd98c/` — Criação dos harnesses isolados (`#25`–`#35`).
