#!/bin/sh
# Cria as usuárias e os bancos da stack integrada a partir do
# ambiente da rodada (chaves em harnesses/.env.example; valores
# no .env não versionado). Substitui o init-dbs.sql, removido
# na higiene do ticket #2 por trazer as senhas literais. O
# entrypoint do postgres executa este script na primeira
# subida do volume, com o ambiente do serviço federation-db.
set -eu

: "${MASTODON_DB_PASSWORD:?defina MASTODON_DB_PASSWORD no .env da rodada}"
: "${MISSKEY_DB_PASSWORD:?defina MISSKEY_DB_PASSWORD no .env da rodada}"
: "${PIXELFED_DB_PASSWORD:?defina PIXELFED_DB_PASSWORD no .env da rodada}"

psql -v ON_ERROR_STOP=1 --username "$POSTGRES_USER" --dbname "$POSTGRES_DB" <<-EOSQL
  CREATE USER mastodon WITH PASSWORD '$MASTODON_DB_PASSWORD';
  CREATE DATABASE mastodon OWNER mastodon;
  CREATE USER misskey WITH PASSWORD '$MISSKEY_DB_PASSWORD';
  CREATE DATABASE misskey OWNER misskey;
  CREATE USER pixelfed WITH PASSWORD '$PIXELFED_DB_PASSWORD';
  CREATE DATABASE pixelfed OWNER pixelfed;
EOSQL
