#!/usr/bin/env bash
# tests/provisionar-archelon.sh — testes do
# provisionamento do SUT archelon
# (servidores/archelon/provisionar.sh, ticket #49)
# sobre os stubs do docker e da API: a ordem
# estrutural (download conferido → Caddy/CA →
# prepara → init → up → token), o pino da release
# (versão + sha256) conferido antes de subir o
# serviço, a classe de permissões da CA extraída (a
# régua do ticket #24), a idempotência do init e do
# token, e as sondas nomeadas da superfície do SUT.
# E as guardas herdadas do molde do Trama: digest
# com formato válido (#39), caminhos de dentro do
# contêiner conferidos contra a fixture do layout
# oficial (tests/fixtures/layout-archelon.txt), a
# extração da CA sob a espera nomeada ARCHELON_CA
# (#41) e o Accept de ActivityPub nas buscas AP com
# o WebFinger fora da classe (#43).
#
# O download da release é simulado por um curl falso
# no PATH, que serve um tarball de mentira: o pino
# do mundo de teste é o sha256 DESTE tarball, e o
# pino do env.example versionado (o da release
# oficial) é conferido por FORMATO — a igualdade com
# a release de verdade é fato da fonte oficial,
# registrado no mapa do ticket #19, não desta suíte.
# O tarball de mentira reproduz o LAYOUT REAL da
# release oficial (ticket #53): tudo dentro do
# subdiretório de topo da release, o binário dentro
# dele — a fixture plana escondeu o defeito que a
# rodada viva do tulipa-infra#406 mediu. E o aborto
# depois do download não deixa o temporário órfão
# (a limpeza é por trap, guarda do mesmo ticket).
# Sem contêiner e sem rede de verdade: a prova viva
# é a rodada no obizero (docs/archelon.md).

set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
STUB_DOCKER=$RAIZ/tests/stubs/docker.sh
STUB_CURL=$RAIZ/tests/stubs/archelon-curl.sh
PROV=$RAIZ/servidores/archelon/provisionar.sh

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/rede" "$TMP/harness" "$TMP/mk" \
  "$TMP/pkg"
# a rede da bancada já existe: o harness do GoToSocial
# subiu antes (é ele o dono da rede selada)
touch "$TMP/rede/rede-bancada"
cp "$RAIZ/servidores/archelon/"* "$TMP/harness/" 2>/dev/null || true
cp "$STUB_DOCKER" "$TMP/bin/docker"
chmod +x "$TMP/bin/docker"

# o tarball de mentira da release, no layout real:
# o subdiretório de topo archelon-<versão>-linux-amd64
# com o binário falso dentro dele (ticket #53)
mkdir -p "$TMP/pkg/archelon-26.12.9-linux-amd64"
printf '#!/bin/sh\n# archelon de mentira\n' \
  >"$TMP/pkg/archelon-26.12.9-linux-amd64/archelon"
chmod +x "$TMP/pkg/archelon-26.12.9-linux-amd64/archelon"
tar -czf "$TMP/archelon-release.tar.gz" -C "$TMP/pkg" \
  archelon-26.12.9-linux-amd64
PINO=$(sha256sum "$TMP/archelon-release.tar.gz" | cut -d' ' -f1)

# o curl falso: serve o tarball de mentira quando a
# URL é a da release pinada, registra a chamada e
# recusa qualquer outra URL (download fora do pino
# é defeito, não atalho)
cat >"$TMP/bin/curl" <<EOF
#!/usr/bin/env bash
destino=""
url=""
while [ \$# -gt 0 ]; do
  case \$1 in
    -o) destino=\$2; shift 2 ;;
    http://*|https://*) url=\$1; shift ;;
    *) shift ;;
  esac
done
printf 'download %s\n' "\$url" >>"$TMP/curl.log"
case \$url in
  *archelon-*-linux-amd64.tar.gz)
    cp "$TMP/archelon-release.tar.gz" "\$destino"
    exit 0
    ;;
esac
printf 'curl falso: URL fora do pino: %s\n' "\$url" >&2
exit 1
EOF
chmod +x "$TMP/bin/curl"

{
  printf 'E2E_ARCHELON_VERSAO=26.12.9\n'
  printf 'E2E_ARCHELON_SHA256=%s\n' "$PINO"
  printf 'E2E_ARCHELON_TOKEN=\n'
} >"$TMP/harness/.env"

TOTAL=0
FALHAS=0
ok() {
  TOTAL=$((TOTAL + 1))
  printf 'ok %d - %s\n' "$TOTAL" "$1"
}
falha() {
  TOTAL=$((TOTAL + 1))
  FALHAS=$((FALHAS + 1))
  printf 'FALHA %d - %s\n' "$TOTAL" "$1"
}

aceites_de() {
  # aceites_de <log> <url>: o Accept de cada chamada
  # registrada àquela URL (guarda do ticket #43)
  local log=$1 alvo=$2 linha url_atual=""
  while IFS= read -r linha; do
    case $linha in
      "url "*) url_atual=${linha#url } ;;
      "accept "*)
        if [ "$url_atual" = "$alvo" ]; then
          printf '%s\n' "${linha#accept }"
        fi
        ;;
    esac
  done <"$log"
}

so_aceite_ap() {
  local lista
  lista=$(aceites_de "$1" "$2")
  [ -n "$lista" ] \
    && [ -z "$(printf '%s\n' "$lista" \
      | grep -vxF 'application/activity+json')" ]
}

roda_prov() {
  PATH="$TMP/bin:$PATH" \
    TMPDIR="$TMP/mk" \
    E2E_ARCHELON_DIRETORIO="$TMP/harness" \
    E2E_ARCHELON_STUB_REDE="$TMP/rede" \
    E2E_ARCHELON_STUB_DIR="$TMP/harness" \
    E2E_ARCHELON_STUB_CURL="$STUB_CURL" \
    E2E_GTS_STUB_REDE="$TMP/rede" \
    E2E_RUN_ID=prov-archelon \
    E2E_ESPERA_INTERVALO=0.2 \
    E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
    bash "$PROV" 2>"$TMP/prov.err"
}

OUT=$(roda_prov) && RC=0 || RC=$?
if [ "$RC" -eq 0 ] \
  && printf '%s' "$OUT" | grep -q 'PROVISIONAMENTO ARCHELON: VERDE'; then
  ok "provisionamento verde sobre os stubs"
else
  falha "provisionamento (rc=$RC): $OUT / $(cat "$TMP/prov.err")"
fi

# o binário do tarball com o layout real pousa em
# bin/archelon, executável (ticket #53)
if [ -x "$TMP/harness/bin/archelon" ]; then
  ok "o binário extraído do tarball com layout real pousa em bin/archelon"
else
  falha "binário extraído ausente em bin/: $(ls "$TMP/harness/bin" 2>/dev/null | tr '\n' ' ')"
fi

# a guarda do ticket #43: ator e outbox com o Accept
# de ActivityPub; o WebFinger, fora da classe
if so_aceite_ap "$TMP/rede/chamadas.log" \
  https://tested.local/@bia; then
  ok "toda busca do ator declara Accept: application/activity+json"
else
  falha "Accept na busca do ator: $(aceites_de "$TMP/rede/chamadas.log" https://tested.local/@bia | tr '\n' ' ')"
fi

if so_aceite_ap "$TMP/rede/chamadas.log" \
  https://tested.local/@bia/outbox; then
  ok "a busca da outbox declara Accept: application/activity+json"
else
  falha "Accept na busca da outbox: $(aceites_de "$TMP/rede/chamadas.log" https://tested.local/@bia/outbox | tr '\n' ' ')"
fi

WF_ACEITES=$(aceites_de "$TMP/rede/chamadas.log" \
  'https://tested.local/.well-known/webfinger?resource=acct:bia@tested.local')
if [ -n "$WF_ACEITES" ] \
  && [ -z "$(printf '%s\n' "$WF_ACEITES" | grep -vxF -- -)" ]; then
  ok "a busca do WebFinger não declara Accept de ActivityPub (fora da classe)"
else
  falha "Accept no WebFinger: $(printf '%s' "$WF_ACEITES" | tr '\n' ' ')"
fi

if grep -q '^E2E_ARCHELON_TOKEN=token-archelon-1$' "$TMP/harness/.env"; then
  ok "o token da bia foi criado pela CLI e gravado no .env"
else
  falha "token no .env: $(grep TOKEN "$TMP/harness/.env" || true)"
fi

ORDEM=$(grep 'seq ' "$TMP/rede/docker.log" \
  | grep -E 'seq up$|seq run prepara|seq run archelon init|seq exec archelon token create' \
  | sed 's/.*seq //' | tr '\n' ' ')
case $ORDEM in
  "up run prepara run archelon init up exec archelon token create "*)
    ok "ordem estrutural: up (caddy), prepara, init, up (archelon), token create"
    ;;
  *)
    falha "ordem estrutural: $ORDEM"
    ;;
esac

if [ "$(stat -c %a "$TMP/harness/.bancada/ca-raiz.crt")" = "644" ]; then
  ok "a raiz da CA extraída nasce legível (644, régua do #24)"
else
  falha "modo da CA: $(stat -c %a "$TMP/harness/.bancada/ca-raiz.crt")"
fi

# o download foi o da release pinada, uma vez
if [ "$(grep -c 'download ' "$TMP/curl.log")" -eq 1 ] \
  && grep -q 'archelon-26.12.9-linux-amd64.tar.gz' "$TMP/curl.log"; then
  ok "o download é o tarball da release pinada (26.12.9), uma vez"
else
  falha "downloads: $(cat "$TMP/curl.log" 2>/dev/null | tr '\n' ' ')"
fi

# idempotência: rodar de novo não roda o init de
# novo (o binário real RECUSARIA) nem cria outro
# token — e o download também não se repete (o
# binário extraído já confere com o pino)
OUT=$(roda_prov) && RC=0 || RC=$?
NINITS=$(grep -c 'run archelon init' "$TMP/rede/docker.log" || true)
NTOKENS=$(grep -c 'token create' "$TMP/rede/docker.log" || true)
NDL=$(grep -c 'download ' "$TMP/curl.log" || true)
if [ "$RC" -eq 0 ] && [ "$NINITS" -eq 1 ] && [ "$NTOKENS" -eq 1 ] \
  && [ "$NDL" -eq 1 ] \
  && grep -q '^E2E_ARCHELON_TOKEN=token-archelon-1$' "$TMP/harness/.env"; then
  ok "segunda execução é idempotente (um init, um token, um download)"
else
  falha "idempotência (rc=$RC, inits=$NINITS, token-creates=$NTOKENS, downloads=$NDL)"
fi

# ================================================================
# Pinos: o env.example versionado e as recusas nomeadas
# ================================================================

VERSAO_EX=$(sed -n 's/^E2E_ARCHELON_VERSAO=//p' \
  "$RAIZ/servidores/archelon/env.example" | tail -n 1)
if [ "$VERSAO_EX" = "26.12.9" ]; then
  ok "env.example traz a versão pinada da release (26.12.9)"
else
  falha "env.example: E2E_ARCHELON_VERSAO='$VERSAO_EX'"
fi
SHA_EX=$(sed -n 's/^E2E_ARCHELON_SHA256=//p' \
  "$RAIZ/servidores/archelon/env.example" | tail -n 1)
if printf '%s' "$SHA_EX" | grep -qxE '[0-9a-f]{64}'; then
  ok "env.example traz o sha256 da release em 64 hex"
else
  falha "env.example: E2E_ARCHELON_SHA256='$SHA_EX' (esperado 64 hex)"
fi

# sha divergente: baixa, confere e morre nomeado
# ANTES de subir qualquer contêiner (mundo isolado)
mkdir -p "$TMP/h-div" "$TMP/rede-div"
touch "$TMP/rede-div/rede-bancada"
cp "$RAIZ/servidores/archelon/"* "$TMP/h-div/" 2>/dev/null || true
{
  printf 'E2E_ARCHELON_VERSAO=26.12.9\n'
  printf 'E2E_ARCHELON_SHA256=0000000000000000000000000000000000000000000000000000000000000000\n'
  printf 'E2E_ARCHELON_TOKEN=\n'
} >"$TMP/h-div/.env"
OUT=$(PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_ARCHELON_DIRETORIO="$TMP/h-div" \
  E2E_ARCHELON_STUB_REDE="$TMP/rede-div" \
  E2E_ARCHELON_STUB_DIR="$TMP/h-div" \
  E2E_ARCHELON_STUB_CURL="$STUB_CURL" \
  E2E_GTS_STUB_REDE="$TMP/rede-div" \
  E2E_RUN_ID=prov-archelon-div \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
  bash "$PROV" 2>"$TMP/prov-div.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_PINO' "$TMP/prov-div.err" \
  && [ ! -f "$TMP/rede-div/docker.log" ]; then
  ok "sha divergente é ERR_PROVISIONAMENTO_PINO antes de qualquer contêiner"
else
  falha "sha divergente (rc=$RC): $(cat "$TMP/prov-div.err")"
fi

# pino malformado: morre no preflight, sem download
NDL=$(grep -c 'download ' "$TMP/curl.log" || true)
OUT=$(E2E_ARCHELON_SHA256=abc123 roda_prov) && RC=0 || RC=$?
NDL2=$(grep -c 'download ' "$TMP/curl.log" || true)
if [ "$RC" -eq 2 ] && [ "$NDL2" -eq "$NDL" ] \
  && grep -q 'ERR_PROVISIONAMENTO_PINO' "$TMP/prov.err"; then
  ok "sha malformado é ERR_PROVISIONAMENTO_PINO no preflight, sem download"
else
  falha "sha malformado (rc=$RC, downloads $NDL→$NDL2): $(cat "$TMP/prov.err")"
fi

# a rede externa que o compose versionado declara é
# a canônica, a do dono (projeto bancada-gotosocial)
if grep -q 'name: bancada-gotosocial_bancada' \
  "$RAIZ/servidores/archelon/compose.yaml"; then
  ok "compose declara a rede externa canônica bancada-gotosocial_bancada"
else
  falha "compose: a rede externa não é a canônica"
fi

# rede divergente no compose DESTE harness morre
# nomeada no preflight, antes do up (a régua do #33)
mkdir -p "$TMP/harness-div"
cp -r "$TMP/harness/." "$TMP/harness-div/"
sed -i 's|name: .*_bancada|name: bancada-errada_bancada|' \
  "$TMP/harness-div/compose.yaml"
NUPS=$(grep -c 'seq up$' "$TMP/rede/docker.log" || true)
OUT=$(PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_ARCHELON_DIRETORIO="$TMP/harness-div" \
  E2E_ARCHELON_STUB_REDE="$TMP/rede" \
  E2E_ARCHELON_STUB_DIR="$TMP/harness-div" \
  E2E_ARCHELON_STUB_CURL="$STUB_CURL" \
  E2E_GTS_STUB_REDE="$TMP/rede" \
  E2E_RUN_ID=prov-archelon \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
  bash "$PROV" 2>"$TMP/prov-rdiv.err") && RC=0 || RC=$?
NUPS2=$(grep -c 'seq up$' "$TMP/rede/docker.log" || true)
if [ "$RC" -eq 2 ] && [ "$NUPS2" -eq "$NUPS" ] \
  && grep -q 'ERR_PROVISIONAMENTO_REDE' "$TMP/prov-rdiv.err"; then
  ok "rede divergente no compose é ERR_PROVISIONAMENTO_REDE antes do up"
else
  falha "rede divergente (rc=$RC, ups $NUPS→$NUPS2): $(cat "$TMP/prov-rdiv.err")"
fi

# rede ausente (o dono não subiu): morre nomeada,
# não espera em silêncio nem cria rede por fora
mkdir -p "$TMP/h-semrede" "$TMP/rede-semrede"
cp "$RAIZ/servidores/archelon/"* "$TMP/h-semrede/" 2>/dev/null || true
{
  printf 'E2E_ARCHELON_VERSAO=26.12.9\n'
  printf 'E2E_ARCHELON_SHA256=%s\n' "$PINO"
  printf 'E2E_ARCHELON_TOKEN=\n'
} >"$TMP/h-semrede/.env"
OUT=$(PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_ARCHELON_DIRETORIO="$TMP/h-semrede" \
  E2E_ARCHELON_STUB_REDE="$TMP/rede-semrede" \
  E2E_ARCHELON_STUB_DIR="$TMP/h-semrede" \
  E2E_ARCHELON_STUB_CURL="$STUB_CURL" \
  E2E_GTS_STUB_REDE="$TMP/rede-semrede" \
  E2E_RUN_ID=prov-archelon-semrede \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
  bash "$PROV" 2>"$TMP/prov-semrede.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_REDE' "$TMP/prov-semrede.err"; then
  ok "rede da bancada ausente é ERR_PROVISIONAMENTO_REDE nomeado"
else
  falha "rede ausente (rc=$RC): $(cat "$TMP/prov-semrede.err")"
fi

# ================================================================
# O wrapper da sonda em paridade (molde dos #37/#41)
# ================================================================

WRAPPER_T=$TMP/harness/.bancada/curl-bancada.sh
if [ -f "$WRAPPER_T" ] \
  && grep -q -- '--profile sonda' "$WRAPPER_T" \
  && grep -q -- '--no-deps' "$WRAPPER_T" \
  && grep -q -- '-T' "$WRAPPER_T"; then
  ok "wrapper roda a sonda com --profile sonda, -T e --no-deps"
else
  falha "wrapper sem a forma do run da sonda: $(cat "$WRAPPER_T" 2>/dev/null)"
fi
if [ -f "$WRAPPER_T" ] \
  && grep -q -- '--cacert /ca/ca-bundle.crt' "$WRAPPER_T"; then
  ok "wrapper valida o TLS pelo bundle da fiação conjunta"
else
  falha "wrapper não usa /ca/ca-bundle.crt"
fi
if [ -f "$WRAPPER_T" ] \
  && grep -q ':/ca:ro' "$WRAPPER_T" \
  && grep -q "$TMP/harness/.bancada:/ca:ro" "$WRAPPER_T"; then
  ok "wrapper monta .bancada em /ca (só leitura)"
else
  falha "wrapper sem a montagem de /ca"
fi
ESTADO_T=$TMP/mk/e2e-archelon-prov-archelon
if grep -q "^run volume-modo src=$ESTADO_T dst=$ESTADO_T modo=777" \
  "$TMP/rede/docker.log"; then
  ok "o estado do driver é montado em identidade de caminho, modo 777"
else
  falha "estado não montado com 777: $(grep 'volume' "$TMP/rede/docker.log" | tail -n 5)"
fi
if grep -E "^run volume-modo src=$TMP/mk/tmp\.[^ ]+ dst=$TMP/mk/tmp\.[^ ]+ modo=777" \
  "$TMP/rede/docker.log" >/dev/null; then
  ok "o tmp efêmero é montado em identidade de caminho, modo 777"
else
  falha "tmp não montado com 777"
fi
if grep -q '^run volume-ausente=' "$TMP/rede/docker.log"; then
  falha "há montagem cuja origem não existia no run (nasceria root:root)"
else
  ok "nenhuma montagem nasce do daemon (sem volume-ausente)"
fi
if grep '^run comando=' "$TMP/rede/docker.log" \
  | grep -q -- '--cacert /ca/ca-bundle.crt'; then
  ok "as chamadas da sonda usam o bundle como CA"
else
  falha "as chamadas da sonda não usam o bundle"
fi

# ================================================================
# Ticket #39: digest válido e o layout contra a fixture
# ================================================================

DIGESTS=$(grep -hoE '@sha256:[^[:space:]]+' \
  "$RAIZ/servidores/archelon/compose.yaml" \
  "$RAIZ/servidores/archelon/Dockerfile" 2>/dev/null | sort -u)
# a mesma régua da guarda do #39 na suíte do Trama,
# incluindo a forma interpolada do pino
# parametrizado (ticket #68): o padrão da
# interpolação é o pino de repouso, 64 hex exatos
MALFORMADOS=$(printf '%s\n' "$DIGESTS" \
  | grep -vE '^@sha256:[0-9a-f]{64}$' \
  | grep -vE '^@sha256:\$\{[A-Z0-9_]+:-[0-9a-f]{64}\}$' || true)
if [ -n "$DIGESTS" ] && [ -z "$MALFORMADOS" ]; then
  ok "todo digest pinado do harness (base e Caddy) tem sha256: + 64 hex"
else
  falha "digest malformado no harness: $(printf '%s' "$MALFORMADOS" | tr '\n' ' ')"
fi
DIG_CADDY_A=$(grep -oE 'caddy:[^[:space:]]+' \
  "$RAIZ/servidores/archelon/compose.yaml" | head -n 1)
DIG_CADDY_G=$(grep -oE 'caddy:[^[:space:]]+' \
  "$RAIZ/servidores/gotosocial/compose.yaml" | head -n 1)
if [ -n "$DIG_CADDY_A" ] && [ "$DIG_CADDY_A" = "$DIG_CADDY_G" ]; then
  ok "o Caddy deste harness é a mesma imagem pinada do GoToSocial"
else
  falha "digest do Caddy diverge: archelon='$DIG_CADDY_A' gotosocial='$DIG_CADDY_G'"
fi

FIXTURE=$RAIZ/tests/fixtures/layout-archelon.txt
if [ -f "$FIXTURE" ] && grep -q '^binario=' "$FIXTURE"; then
  ok "a fixture do layout oficial existe"
else
  falha "fixture do layout ausente ou vazia: $FIXTURE"
fi
CAM_DIVERGENTES=""
for arq in "$PROV" "$RAIZ/servidores/archelon/compose.yaml"; do
  for caminho in $(grep -v '^[[:space:]]*#' "$arq" \
    | grep -v 'archelon.toml' \
    | grep -oE '/(usr|data)/[A-Za-z0-9_/.-]*archelon' \
    | sort -u); do
    case $caminho in
      */archelon)
        if ! grep -qxF "binario=$caminho" "$FIXTURE"; then
          CAM_DIVERGENTES="$CAM_DIVERGENTES $caminho"
        fi
        ;;
    esac
  done
done
if [ -z "$CAM_DIVERGENTES" ]; then
  ok "os caminhos de binário usados conferem com a fixture do layout"
else
  falha "caminho presumido fora do layout oficial:$CAM_DIVERGENTES"
fi
# o config mora sob um diretório da fixture, e o dono
# do volume é o uid dela
CFG=$(sed -n \
  's/^[[:space:]]*ARCHELON_CONFIG:[[:space:]]*//p' \
  "$RAIZ/servidores/archelon/compose.yaml" | tail -n 1)
PAI_CFG=$(dirname "${CFG:-/nada}")
if grep -qxF "diretorio=$PAI_CFG" "$FIXTURE"; then
  ok "o ARCHELON_CONFIG mora no layout da imagem ($CFG)"
else
  falha "ARCHELON_CONFIG fora do layout: $CFG"
fi
UID_FIX=$(sed -n 's/^uid=//p' "$FIXTURE" | tail -n 1)
if [ -n "$UID_FIX" ] \
  && grep -q "$UID_FIX:$UID_FIX" "$RAIZ/servidores/archelon/compose.yaml"; then
  ok "o preparo do volume usa o uid da fixture ($UID_FIX)"
else
  falha "o preparo não usa o uid da fixture ($UID_FIX)"
fi
PORTA_FIX=$(sed -n 's/^porta=//p' "$FIXTURE" | tail -n 1)
PORTA_BIND=$(sed -n \
  's/^[[:space:]]*ARCHELON_SERVER__BIND:[[:space:]]*[^:]*://p' \
  "$RAIZ/servidores/archelon/compose.yaml" | tail -n 1)
PORTA_CADDY=$(sed -n 's/.*reverse_proxy archelon://p' \
  "$RAIZ/servidores/archelon/Caddyfile" | tail -n 1)
if [ -n "$PORTA_FIX" ] && [ "$PORTA_BIND" = "$PORTA_FIX" ] \
  && [ "$PORTA_CADDY" = "$PORTA_FIX" ]; then
  ok "a porta do SUT é a do layout (bind, Caddyfile e fixture: $PORTA_FIX)"
else
  falha "portas divergentes: fixture='$PORTA_FIX' bind='$PORTA_BIND' caddy='$PORTA_CADDY'"
fi

# ================================================================
# Ticket #41: a extração da CA sob a espera nomeada
# ARCHELON_CA, e a âncora de árvore do harness copiado
# ================================================================

roda_prov_em() {
  # roda_prov_em <harness> <rede> <run_id> <err> <timeout_boot>
  PATH="$TMP/bin:$PATH" \
    TMPDIR="$TMP/mk" \
    E2E_ARCHELON_DIRETORIO="$1" \
    E2E_ARCHELON_STUB_REDE="$2" \
    E2E_ARCHELON_STUB_DIR="$1" \
    E2E_ARCHELON_STUB_CURL="$STUB_CURL" \
    E2E_GTS_STUB_REDE="$2" \
    E2E_RUN_ID="$3" \
    E2E_ESPERA_INTERVALO=0.2 \
    E2E_TIMEOUT_BOOT="$5" E2E_TIMEOUT_PROPAGACAO=10 \
    bash "$PROV" 2>"$4"
}

prepara_cenario() {
  # prepara_cenario <harness> <rede>: a cópia do
  # harness com o .env da rodada e a marca da rede
  # da bancada já de pé (o GtS subiu antes, é o dono)
  mkdir -p "$1" "$2"
  cp "$RAIZ/servidores/archelon/"* "$1/" 2>/dev/null || true
  touch "$2/rede-bancada"
  {
    printf 'E2E_ARCHELON_VERSAO=26.12.9\n'
    printf 'E2E_ARCHELON_SHA256=%s\n' "$PINO"
    printf 'E2E_ARCHELON_TOKEN=\n'
  } >"$1/.env"
}

# --- a CA aparece só na 3ª tentativa: espera e extrai
prepara_cenario "$TMP/h41-tardia" "$TMP/rede41a"
OUT=$(E2E_STUB_CP_FALHA_ATE=2 \
  roda_prov_em "$TMP/h41-tardia" "$TMP/rede41a" \
  prov-archelon-tardia "$TMP/prov41a.err" 10) && RC=0 || RC=$?
NFALHAS_CP=$(grep -c 'cp falhou' "$TMP/rede41a/docker.log" || true)
if [ "$RC" -eq 0 ] \
  && printf '%s' "$OUT" | grep -q 'PROVISIONAMENTO ARCHELON: VERDE' \
  && [ "$NFALHAS_CP" -eq 2 ] \
  && grep -q '^cp destino=' "$TMP/rede41a/docker.log"; then
  ok "CA tardia: a espera nomeada ARCHELON_CA espera e extrai (2 falhas de cp antes do acerto)"
else
  falha "CA tardia (rc=$RC, cp falhou ×$NFALHAS_CP): $OUT / $(cat "$TMP/prov41a.err")"
fi
if [ "$(stat -c %a "$TMP/h41-tardia/.bancada/ca-raiz.crt" 2>/dev/null)" = "644" ]; then
  ok "CA tardia: a raiz extraída nasce legível (644, régua do #24)"
else
  falha "CA tardia: modo da raiz: $(stat -c %a "$TMP/h41-tardia/.bancada/ca-raiz.crt" 2>/dev/null)"
fi

# --- a CA nunca aparece: morre nomeada, depois de
# esgotada a espera
prepara_cenario "$TMP/h41-nunca" "$TMP/rede41b"
OUT=$(E2E_STUB_CP_FALHA_ATE=999 \
  roda_prov_em "$TMP/h41-nunca" "$TMP/rede41b" \
  prov-archelon-nunca "$TMP/prov41b.err" 3) && RC=0 || RC=$?
NFALHAS_CP=$(grep -c 'cp falhou' "$TMP/rede41b/docker.log" || true)
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_CA' "$TMP/prov41b.err" \
  && [ "$NFALHAS_CP" -ge 3 ]; then
  ok "CA ausente: ERR_PROVISIONAMENTO_CA só depois de esgotada a espera ($NFALHAS_CP tentativas)"
else
  falha "CA ausente (rc=$RC, tentativas=$NFALHAS_CP): $(cat "$TMP/prov41b.err")"
fi

# --- o harness COPIADO pra fora da árvore (o mundo
# do runner): a âncora é o E2E_ARCHELON_DRIVER; sem
# ela, a morte é nomeada ERR_PROVISIONAMENTO_ARVORE,
# antes de tudo (a lição do #41)
prepara_cenario "$TMP/h41-copia" "$TMP/rede41c"
OUT=$(PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_ARCHELON_DIRETORIO="$TMP/h41-copia" \
  E2E_ARCHELON_STUB_REDE="$TMP/rede41c" \
  E2E_ARCHELON_STUB_DIR="$TMP/h41-copia" \
  E2E_ARCHELON_STUB_CURL="$STUB_CURL" \
  E2E_GTS_STUB_REDE="$TMP/rede41c" \
  E2E_RUN_ID=prov-archelon-copia \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
  E2E_ARCHELON_DRIVER="$RAIZ/drivers/archelon/driver.sh" \
  bash "$TMP/h41-copia/provisionar.sh" \
  2>"$TMP/prov41c.err") && RC=0 || RC=$?
if [ "$RC" -eq 0 ] \
  && printf '%s' "$OUT" | grep -q 'PROVISIONAMENTO ARCHELON: VERDE'; then
  ok "harness copiado: com E2E_ARCHELON_DRIVER, a árvore se ancora e provisiona verde"
else
  falha "harness copiado com âncora (rc=$RC): $OUT / $(cat "$TMP/prov41c.err")"
fi

prepara_cenario "$TMP/h41-solto" "$TMP/rede41d"
OUT=$(PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_ARCHELON_DIRETORIO="$TMP/h41-solto" \
  E2E_ARCHELON_STUB_REDE="$TMP/rede41d" \
  E2E_ARCHELON_STUB_DIR="$TMP/h41-solto" \
  E2E_ARCHELON_STUB_CURL="$STUB_CURL" \
  E2E_GTS_STUB_REDE="$TMP/rede41d" \
  E2E_RUN_ID=prov-archelon-solto \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
  bash "$TMP/h41-solto/provisionar.sh" \
  2>"$TMP/prov41d.err") && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_ARVORE' "$TMP/prov41d.err" \
  && [ ! -f "$TMP/rede41d/docker.log" ]; then
  ok "harness copiado sem âncora: ERR_PROVISIONAMENTO_ARVORE antes de qualquer chamada ao docker"
else
  falha "harness copiado sem âncora (rc=$RC): $(cat "$TMP/prov41d.err")"
fi

# ================================================================
# Ticket #53: o aborto depois do download (a checagem
# do binário) não deixa o temporário de download órfão
# — a limpeza é estrutural (trap), não o rm do
# caminho feliz
# ================================================================

# um tarball com o layout real, mas SEM o binário: a
# checagem nomeada aborta depois do download e da
# extração — o mundo onde o temporário nascia órfão
mkdir -p "$TMP/pkg-orfao/archelon-26.12.9-linux-amd64" \
  "$TMP/bin-orfao"
printf 'release sem binário\n' \
  >"$TMP/pkg-orfao/archelon-26.12.9-linux-amd64/LEIAME.txt"
tar -czf "$TMP/archelon-sembin.tar.gz" -C "$TMP/pkg-orfao" \
  archelon-26.12.9-linux-amd64
PINO_ORFAO=$(sha256sum "$TMP/archelon-sembin.tar.gz" | cut -d' ' -f1)
cat >"$TMP/bin-orfao/curl" <<EOF
#!/usr/bin/env bash
destino=""
url=""
while [ \$# -gt 0 ]; do
  case \$1 in
    -o) destino=\$2; shift 2 ;;
    http://*|https://*) url=\$1; shift ;;
    *) shift ;;
  esac
done
case \$url in
  *archelon-*-linux-amd64.tar.gz)
    cp "$TMP/archelon-sembin.tar.gz" "\$destino"
    exit 0
    ;;
esac
exit 1
EOF
chmod +x "$TMP/bin-orfao/curl"

mkdir -p "$TMP/h-orfao" "$TMP/rede-orfao" "$TMP/mk-orfao"
cp "$RAIZ/servidores/archelon/"* "$TMP/h-orfao/" 2>/dev/null || true
touch "$TMP/rede-orfao/rede-bancada"
{
  printf 'E2E_ARCHELON_VERSAO=26.12.9\n'
  printf 'E2E_ARCHELON_SHA256=%s\n' "$PINO_ORFAO"
  printf 'E2E_ARCHELON_TOKEN=\n'
} >"$TMP/h-orfao/.env"
OUT=$(PATH="$TMP/bin-orfao:$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk-orfao" \
  E2E_ARCHELON_DIRETORIO="$TMP/h-orfao" \
  E2E_ARCHELON_STUB_REDE="$TMP/rede-orfao" \
  E2E_ARCHELON_STUB_DIR="$TMP/h-orfao" \
  E2E_ARCHELON_STUB_CURL="$STUB_CURL" \
  E2E_GTS_STUB_REDE="$TMP/rede-orfao" \
  E2E_RUN_ID=prov-archelon-orfao \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
  bash "$PROV" 2>"$TMP/prov-orfao.err") && RC=0 || RC=$?
SOBRAS=$(ls -A "$TMP/mk-orfao")
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_PINO' "$TMP/prov-orfao.err" \
  && [ -z "$SOBRAS" ]; then
  ok "aborto na checagem do binário: ERR_PROVISIONAMENTO_PINO e nenhum temporário de download órfão"
else
  falha "temporário órfão (rc=$RC, sobras em TMPDIR: '$SOBRAS'): $(cat "$TMP/prov-orfao.err")"
fi

# o outro aborto depois do download: o sha divergente
# (o tarball bom, o pino errado) — o mesmo trap limpa
mkdir -p "$TMP/h-orfao2" "$TMP/rede-orfao2" "$TMP/mk-orfao2"
cp "$RAIZ/servidores/archelon/"* "$TMP/h-orfao2/" 2>/dev/null || true
touch "$TMP/rede-orfao2/rede-bancada"
{
  printf 'E2E_ARCHELON_VERSAO=26.12.9\n'
  printf 'E2E_ARCHELON_SHA256=0000000000000000000000000000000000000000000000000000000000000000\n'
  printf 'E2E_ARCHELON_TOKEN=\n'
} >"$TMP/h-orfao2/.env"
OUT=$(PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk-orfao2" \
  E2E_ARCHELON_DIRETORIO="$TMP/h-orfao2" \
  E2E_ARCHELON_STUB_REDE="$TMP/rede-orfao2" \
  E2E_ARCHELON_STUB_DIR="$TMP/h-orfao2" \
  E2E_ARCHELON_STUB_CURL="$STUB_CURL" \
  E2E_GTS_STUB_REDE="$TMP/rede-orfao2" \
  E2E_RUN_ID=prov-archelon-orfao2 \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
  bash "$PROV" 2>"$TMP/prov-orfao2.err") && RC=0 || RC=$?
SOBRAS2=$(ls -A "$TMP/mk-orfao2")
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_PINO' "$TMP/prov-orfao2.err" \
  && [ -z "$SOBRAS2" ]; then
  ok "aborto no sha divergente: ERR_PROVISIONAMENTO_PINO e nenhum temporário de download órfão"
else
  falha "temporário órfão no sha (rc=$RC, sobras em TMPDIR: '$SOBRAS2'): $(cat "$TMP/prov-orfao2.err")"
fi

printf '%s\n' '---'
printf 'verificações: %d, falhas: %d\n' "$TOTAL" "$FALHAS"
if [ "$FALHAS" -eq 0 ]; then
  printf 'TESTE PROVISIONAR ARCHELON: VERDE\n'
  exit 0
fi
printf 'TESTE PROVISIONAR ARCHELON: VERMELHO\n'
exit 1
