# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Added
- Adoção da norma GOST v3 (perfil Lilya) (#13): anatomia `.gost/`
  (`profile.toml` como SSOT), `VERSION`, este `CHANGELOG.md`,
  `LICENSE` GPL-3.0, `.editorconfig`, `.cccprc` e a vitrine `site/`.
- CI hermética da forja (#13) em `.forgejo/workflows/ci.yml`, arquivo
  único, sobre a imagem `gost-ci-shell`: portão normativo
  `cccp check --strict`, sintaxe `bash -n` de todos os scripts do
  repo e formatação `shfmt` da árvore própria do instrumento (o
  material herdado em `harnesses/` entra no portão de formatação
  quando a higiene do #2 pousar). A CI é a esteira de forma do repo;
  as rodadas reais de federação rodam no obizero bare, fora da CI.
- SPEC-001 (#1): protocolo E2E de federação ActivityPub — fundação
  do instrumento, em `docs/spec/SPEC-001-protocolo-e2e-federacao.md`.
- Importação inicial: harnesses de federação herdados, tickets
  transcritos do Codeberg e sessões de setembro/2026 em `docs/`.
