#!/usr/bin/env bash
# tests/provisionar-trama.sh — testes do
# provisionamento do SUT Trama
# (servidores/trama/provisionar.sh, ticket #6) sobre
# os stubs do docker e da API: a ordem estrutural
# (up → setup → token), o pino do commit do Trama
# conferido antes de subir qualquer contêiner, a
# classe de permissões da CA extraída (a régua do
# ticket #24), a idempotência do token e as sondas
# nomeadas da superfície do SUT. E as guardas do
# ticket #39: todo digest pinado nos composes do
# instrumento com formato válido, e os caminhos de
# dentro do contêiner conferidos contra a fixture do
# layout real do Dockerfile pinado
# (tests/fixtures/layout-trama.txt). E a guarda do
# ticket #41: a extração da CA sob a espera nomeada
# TRAMA_CA — a CA que aparece só na N-ésima tentativa
# provisiona verde, e a que nunca aparece morre
# ERR_PROVISIONAMENTO_CA depois de esgotada a espera.
# E a guarda do ticket #43: as buscas às superfícies
# AP do SUT (ator e outbox) declaram o Accept de
# ActivityPub, conferido pelo registro de cabeçalhos
# do stub — sem ele, a negociação de conteúdo do
# Trama responde 307 e a confirmação do ator morre.
# Sem contêiner e sem rede: a prova viva é a rodada
# no obizero (docs/trama.md).

set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
STUB_DOCKER=$RAIZ/tests/stubs/docker.sh
STUB_CURL=$RAIZ/tests/stubs/trama-curl.sh
PROV=$RAIZ/servidores/trama/provisionar.sh

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/rede" "$TMP/harness" "$TMP/trama-fake" \
  "$TMP/mk"
# a rede da bancada já existe: o harness do GoToSocial
# subiu antes (é ele o dono da rede selada)
touch "$TMP/rede/rede-bancada"
cp "$RAIZ/servidores/trama/"* "$TMP/harness/" 2>/dev/null || true
cp "$STUB_DOCKER" "$TMP/bin/docker"
chmod +x "$TMP/bin/docker"

# o checkout irmão de mentira: um git de um commit só,
# cujo hash é o pino que o .env declara
git -C "$TMP/trama-fake" init -q
printf 'trama de mentira\n' >"$TMP/trama-fake/README.md"
git -C "$TMP/trama-fake" add README.md
git -C "$TMP/trama-fake" -c user.email=t@t -c user.name=t \
  commit -qm 'commit pinado'
PINO=$(git -C "$TMP/trama-fake" rev-parse HEAD)

{
  printf 'E2E_TRAMA_SENHA_BIA=senha-de-teste\n'
  printf 'E2E_TRAMA_COMMIT=%s\n' "$PINO"
  printf 'E2E_TRAMA_TOKEN=\n'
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
  # aceites_de <log> <url>: imprime o Accept de cada
  # chamada registrada àquela URL, um por linha, na
  # ordem — o registro do stub pareia cada "url" com
  # o "accept" que a segue (guarda do ticket #43)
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
  # so_aceite_ap <log> <url>: sai 0 quando houve ao
  # menos uma chamada à URL e TODAS declararam
  # Accept: application/activity+json
  local lista
  lista=$(aceites_de "$1" "$2")
  [ -n "$lista" ] \
    && [ -z "$(printf '%s\n' "$lista" \
      | grep -vxF 'application/activity+json')" ]
}

roda_prov() {
  PATH="$TMP/bin:$PATH" \
    TMPDIR="$TMP/mk" \
    E2E_TRAMA_DIRETORIO="$TMP/harness" \
    E2E_TRAMA_REPO="$TMP/trama-fake" \
    E2E_TRAMA_STUB_REDE="$TMP/rede" \
    E2E_GTS_STUB_REDE="$TMP/rede" \
    E2E_CURL="$STUB_CURL" \
    E2E_RUN_ID=prov-trama \
    E2E_ESPERA_INTERVALO=0.2 \
    E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
    bash "$PROV" 2>"$TMP/prov.err"
}

OUT=$(roda_prov) && RC=0 || RC=$?
if [ "$RC" -eq 0 ] \
  && printf '%s' "$OUT" | grep -q 'PROVISIONAMENTO TRAMA: VERDE'; then
  ok "provisionamento verde sobre os stubs"
else
  falha "provisionamento (rc=$RC): $OUT / $(cat "$TMP/prov.err")"
fi

# a guarda do ticket #43: as buscas às superfícies AP
# do SUT (o ator e a outbox) declaram o Accept de
# ActivityPub — sem ele, a negociação de conteúdo do
# Trama responde 307 e a rodada viva morre na
# confirmação do ator
if so_aceite_ap "$TMP/rede/chamadas.log" \
  https://tested.local/ap/actor; then
  ok "toda busca do ator declara Accept: application/activity+json"
else
  falha "Accept na busca do ator: $(aceites_de "$TMP/rede/chamadas.log" https://tested.local/ap/actor | tr '\n' ' ')"
fi

if so_aceite_ap "$TMP/rede/chamadas.log" \
  https://tested.local/ap/outbox; then
  ok "a busca da outbox declara Accept: application/activity+json"
else
  falha "Accept na busca da outbox: $(aceites_de "$TMP/rede/chamadas.log" https://tested.local/ap/outbox | tr '\n' ' ')"
fi

# e o outro lado da régua do #43: as buscas FORA da
# classe AP (saúde e WebFinger) NÃO declaram o Accept
# de ActivityPub — cabeçalho nelas seria ruído, e a
# sobreaplicação também é regressão da correção
WF_ACEITES=$(aceites_de "$TMP/rede/chamadas.log" \
  'https://tested.local/.well-known/webfinger?resource=acct:bia@tested.local')
if [ -n "$WF_ACEITES" ] \
  && [ -z "$(printf '%s\n' "$WF_ACEITES" | grep -vxF -- -)" ]; then
  ok "a busca do WebFinger não declara Accept de ActivityPub (fora da classe)"
else
  falha "Accept no WebFinger: $(printf '%s' "$WF_ACEITES" | tr '\n' ' ')"
fi

if grep -q '^E2E_TRAMA_TOKEN=token-trama-1$' "$TMP/harness/.env"; then
  ok "o token da bia foi criado pela CLI e gravado no .env"
else
  falha "token no .env: $(grep TOKEN "$TMP/harness/.env" || true)"
fi

ORDEM=$(grep -n 'seq ' "$TMP/rede/docker.log" \
  | grep -E 'seq up$|trama-identity (setup|token-create)' \
  | sed 's/.*seq //' | tr '\n' ' ')
case $ORDEM in
  "up exec trama-identity setup exec trama-identity token-create "*)
    ok "ordem estrutural: up, setup, token-create"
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

# idempotência: rodar de novo não cria outro token
OUT=$(roda_prov) && RC=0 || RC=$?
NTOKENS=$(grep -c 'token-create' "$TMP/rede/docker.log" || true)
if [ "$RC" -eq 0 ] && [ "$NTOKENS" -eq 1 ] \
  && grep -q '^E2E_TRAMA_TOKEN=token-trama-1$' "$TMP/harness/.env"; then
  ok "segunda execução é idempotente (um token só)"
else
  falha "idempotência (rc=$RC, token-creates=$NTOKENS)"
fi

# pino divergente: morre nomeado, sem subir contêiner
NUPS=$(grep -c 'seq up$' "$TMP/rede/docker.log" || true)
OUT=$(E2E_TRAMA_COMMIT=0000000000000000000000000000000000000000 \
  roda_prov) && RC=0 || RC=$?
NUPS2=$(grep -c 'seq up$' "$TMP/rede/docker.log" || true)
if [ "$RC" -eq 2 ] && [ "$NUPS2" -eq "$NUPS" ] \
  && grep -q 'ERR_PROVISIONAMENTO_PINO' "$TMP/prov.err"; then
  ok "pino divergente é ERR_PROVISIONAMENTO_PINO antes do up"
else
  falha "pino divergente (rc=$RC, ups $NUPS→$NUPS2): $(cat "$TMP/prov.err")"
fi

# ================================================================
# Ticket #37: pino preenchido, rede canônica e wrapper em
# paridade (a preparação da rodada inaugural, tulipa-infra#378)
# ================================================================

# o pino do env.example VERSIONADO nasceu vazio no PR
# #35 e a preparação da rodada morreu nele: o exemplo
# que a rodada copia tem que trazer o pino preenchido,
# em SHA completo, e o caminho canônico do checkout
PINO_EX=$(sed -n 's/^E2E_TRAMA_COMMIT=//p' \
  "$RAIZ/servidores/trama/env.example" | tail -n 1)
if printf '%s' "$PINO_EX" | grep -qxE '[0-9a-f]{40}'; then
  ok "env.example traz o pino do Trama em SHA completo"
else
  falha "env.example: E2E_TRAMA_COMMIT='$PINO_EX' (esperado SHA de 40 hex)"
fi
REPO_EX=$(sed -n 's/^E2E_TRAMA_REPO=//p' \
  "$RAIZ/servidores/trama/env.example" | tail -n 1)
case $REPO_EX in
  /home/lumen/stacks/trama-bancada/trama)
    ok "env.example traz o caminho canônico do checkout irmão"
    ;;
  *)
    falha "env.example: E2E_TRAMA_REPO='$REPO_EX' (esperado o caminho da área da bancada)"
    ;;
esac

# a rede externa que o compose versionado declara é a
# canônica, a do dono (projeto bancada-gotosocial do
# harness do GoToSocial): o nome e2e-gotosocial_bancada
# da primeira versão nunca existiu ao vivo
if grep -q 'name: bancada-gotosocial_bancada' \
  "$RAIZ/servidores/trama/compose.yaml"; then
  ok "compose declara a rede externa canônica bancada-gotosocial_bancada"
else
  falha "compose: a rede externa não é a canônica"
fi

# o wrapper gerado tem paridade funcional com o do
# GoToSocial: profile da sonda, run efêmero sem
# dependências, as quatro montagens e o bundle da
# fiação conjunta como CA (o lado do Trama também
# consulta https://probe.local)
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
# as montagens de identidade de caminho: a raiz do repo,
# o tmp efêmero e o estado — os dois últimos criados
# pelo script com o modo conferido (régua do #24), nunca
# nascidos do daemon como root:root
ESTADO_T=$TMP/mk/e2e-trama-prov-trama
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

# e a rede divergente no compose DESTE harness morre
# nomeada no preflight, antes do up (a régua do #33,
# agora nos dois lados): o nome errado só apareceria no
# meio da rodada conjunta se ninguém conferisse
mkdir -p "$TMP/harness-div"
cp -r "$TMP/harness/." "$TMP/harness-div/"
sed -i 's|name: .*_bancada|name: bancada-errada_bancada|' \
  "$TMP/harness-div/compose.yaml"
NUPS=$(grep -c 'seq up$' "$TMP/rede/docker.log" || true)
OUT=$(PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_TRAMA_DIRETORIO="$TMP/harness-div" \
  E2E_TRAMA_REPO="$TMP/trama-fake" \
  E2E_TRAMA_STUB_REDE="$TMP/rede" \
  E2E_GTS_STUB_REDE="$TMP/rede" \
  E2E_CURL="$STUB_CURL" \
  E2E_RUN_ID=prov-trama \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
  bash "$PROV" 2>"$TMP/prov-div.err") && RC=0 || RC=$?
NUPS2=$(grep -c 'seq up$' "$TMP/rede/docker.log" || true)
if [ "$RC" -eq 2 ] && [ "$NUPS2" -eq "$NUPS" ] \
  && grep -q 'ERR_PROVISIONAMENTO_REDE' "$TMP/prov-div.err"; then
  ok "rede divergente no compose é ERR_PROVISIONAMENTO_REDE antes do up"
else
  falha "rede divergente (rc=$RC, ups $NUPS→$NUPS2): $(cat "$TMP/prov-div.err")"
fi

# ================================================================
# Ticket #39: digest válido, caminhos conferidos na
# fonte e a fixture do layout (a rodada inaugural
# redespachada, tulipa-infra#378)
# ================================================================

# --- guarda 1: TODO digest pinado nos composes do
# instrumento tem formato válido (sha256: + exatamente
# 64 hex). O digest do Caddy deste harness tinha 66
# hex e a rodada redespachada morreu no TRAMA_SOBE com
# "invalid checksum digest length" — typo em pino é
# classe, e a guarda é mecânica: varre os composes de
# servidores/ (são todos os do instrumento). A forma
# INTERPOLADA do pino parametrizado do Mastodon
# (ticket #68: @sha256:${VAR:-<digest>}) entra na
# guarda pela mesma régua: o que se confere é o
# PADRÃO da interpolação, que é o pino de repouso —
# 64 hex exatos, como o literal.
DIGESTS=$(grep -hoE '@sha256:[^[:space:]]+' \
  "$RAIZ"/servidores/*/compose.yaml | sort -u)
NDIGESTS=$(printf '%s\n' "$DIGESTS" | grep -c .)
if [ "$NDIGESTS" -ge 1 ]; then
  ok "há digests pinados nos composes pra guardar ($NDIGESTS únicos)"
else
  falha "nenhum digest pinado encontrado nos composes"
fi
MALFORMADOS=$(printf '%s\n' "$DIGESTS" \
  | grep -vE '^@sha256:[0-9a-f]{64}$' \
  | grep -vE '^@sha256:\$\{[A-Z0-9_]+:-[0-9a-f]{64}\}$' || true)
if [ -z "$MALFORMADOS" ]; then
  ok "todo digest pinado tem sha256: + 64 hex"
else
  falha "digest malformado nos composes: $(printf '%s' "$MALFORMADOS" | tr '\n' ' ')"
fi
# e o Caddy é a MESMA imagem pinada nos dois harnesses,
# com o MESMO digest (o válido mora no compose do
# GoToSocial, provado nas rodadas do tulipa-infra#303)
DIG_CADDY_T=$(grep -oE 'caddy:[^[:space:]]+' \
  "$RAIZ/servidores/trama/compose.yaml" | head -n 1)
DIG_CADDY_G=$(grep -oE 'caddy:[^[:space:]]+' \
  "$RAIZ/servidores/gotosocial/compose.yaml" | head -n 1)
if [ -n "$DIG_CADDY_T" ] && [ "$DIG_CADDY_T" = "$DIG_CADDY_G" ]; then
  ok "o Caddy dos dois harnesses é a mesma imagem, com o mesmo digest"
else
  falha "digest do Caddy diverge: trama='$DIG_CADDY_T' gotosocial='$DIG_CADDY_G'"
fi

# --- guarda 2: os caminhos que o provisionamento e o
# compose usam dentro do contêiner do SUT conferem com
# a fixture do layout real do Dockerfile pinado
# (tests/fixtures/layout-trama.txt). A primeira versão
# presumia /app/trama-identity — caminho que não existe
# na imagem; caminho de contêiner se confere na fonte,
# e a fixture é a conferência guardada.
FIXTURE=$RAIZ/tests/fixtures/layout-trama.txt
if [ -f "$FIXTURE" ] && grep -q '^binario=' "$FIXTURE"; then
  ok "a fixture do layout do Dockerfile pinado existe"
else
  falha "fixture do layout ausente ou vazia: $FIXTURE"
fi
# todo caminho de binário do Trama citado no
# provisionamento (e no compose) tem que ser um
# binario= da fixture — a varredura é sobre o CÓDIGO:
# linhas de comentário ficam fora (a prosa dos
# cabeçalhos registra o caminho errado histórico de
# propósito, como registro da classe)
CAM_DIVERGENTES=""
for arq in "$PROV" "$RAIZ/servidores/trama/compose.yaml"; do
  for caminho in $(grep -v '^[[:space:]]*#' "$arq" \
    | grep -oE '/[A-Za-z0-9_/.-]*trama-(identity|server)' \
    | sort -u); do
    if ! grep -qxF "binario=$caminho" "$FIXTURE"; then
      CAM_DIVERGENTES="$CAM_DIVERGENTES $caminho"
    fi
  done
done
if [ -z "$CAM_DIVERGENTES" ]; then
  ok "os caminhos de binário usados conferem com a fixture do layout"
else
  falha "caminho presumido fora do layout real:$CAM_DIVERGENTES"
fi
# os diretórios das variáveis TRAMA_* do compose moram
# sob um diretório que a imagem cria (diretorio= ou o
# workdir= da fixture)
DIR_DIVERGENTES=""
for valor in $(sed -n \
  's/^[[:space:]]*TRAMA_\(DB\|SECRETS_DIR\|MEDIA_DIR\):[[:space:]]*//p' \
  "$RAIZ/servidores/trama/compose.yaml"); do
  pai=$(dirname "$valor")
  if ! grep -qxF "diretorio=$pai" "$FIXTURE" \
    && ! grep -qxF "workdir=$pai" "$FIXTURE"; then
    DIR_DIVERGENTES="$DIR_DIVERGENTES $valor"
  fi
done
if [ -z "$DIR_DIVERGENTES" ]; then
  ok "os diretórios TRAMA_* do compose moram no layout da imagem"
else
  falha "diretório TRAMA_* fora do layout:$DIR_DIVERGENTES"
fi
# a porta é uma só: a do TRAMA_BIND, a do reverse_proxy
# do Caddyfile e a porta= da fixture (o EXPOSE do
# Dockerfile)
PORTA_FIX=$(sed -n 's/^porta=//p' "$FIXTURE" | tail -n 1)
PORTA_BIND=$(sed -n \
  's/^[[:space:]]*TRAMA_BIND:[[:space:]]*[^:]*://p' \
  "$RAIZ/servidores/trama/compose.yaml" | tail -n 1)
PORTA_CADDY=$(sed -n 's/.*reverse_proxy trama://p' \
  "$RAIZ/servidores/trama/Caddyfile" | tail -n 1)
if [ -n "$PORTA_FIX" ] && [ "$PORTA_BIND" = "$PORTA_FIX" ] \
  && [ "$PORTA_CADDY" = "$PORTA_FIX" ]; then
  ok "a porta do SUT é a do layout (bind, Caddyfile e fixture: $PORTA_FIX)"
else
  falha "portas divergentes: fixture='$PORTA_FIX' bind='$PORTA_BIND' caddy='$PORTA_CADDY'"
fi

# ================================================================
# Ticket #41: a extração da CA espera a PKI existir
# (a rodada inaugural na main 909c472, tulipa-infra#378)
# ================================================================
# A raiz da PKI local do Caddy (tls internal) nasce
# assíncrona ao up: a primeira versão extraía uma
# única vez, sem espera, e a rodada viva perdeu a
# corrida — root.crt ainda não existia e o
# provisionamento morreu ERR_PROVISIONAMENTO_CA com
# o SUT de pé. A extração ganha a espera nomeada
# TRAMA_CA, no molde do esperar GTS_CA extrai_ca do
# harness do GoToSocial. Os dois cenários rodam em
# mundo isolado (harness e rede próprios), com o
# stub do docker falhando o cp as primeiras vezes
# (E2E_STUB_CP_FALHA_ATE).

roda_prov_em() {
  # roda_prov_em <harness> <rede> <run_id> <err> <timeout_boot>
  PATH="$TMP/bin:$PATH" \
    TMPDIR="$TMP/mk" \
    E2E_TRAMA_DIRETORIO="$1" \
    E2E_TRAMA_REPO="$TMP/trama-fake" \
    E2E_TRAMA_STUB_REDE="$2" \
    E2E_GTS_STUB_REDE="$2" \
    E2E_CURL="$STUB_CURL" \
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
  cp "$RAIZ/servidores/trama/"* "$1/" 2>/dev/null || true
  touch "$2/rede-bancada"
  {
    printf 'E2E_TRAMA_SENHA_BIA=senha-de-teste\n'
    printf 'E2E_TRAMA_COMMIT=%s\n' "$PINO"
    printf 'E2E_TRAMA_TOKEN=\n'
  } >"$1/.env"
}

# --- a CA aparece só na 3ª tentativa: espera e extrai
prepara_cenario "$TMP/h41-tardia" "$TMP/rede41a"
OUT=$(E2E_STUB_CP_FALHA_ATE=2 \
  roda_prov_em "$TMP/h41-tardia" "$TMP/rede41a" \
  prov-trama-tardia "$TMP/prov41a.err" 10) && RC=0 || RC=$?
NFALHAS_CP=$(grep -c 'cp falhou' "$TMP/rede41a/docker.log" || true)
if [ "$RC" -eq 0 ] \
  && printf '%s' "$OUT" | grep -q 'PROVISIONAMENTO TRAMA: VERDE' \
  && [ "$NFALHAS_CP" -eq 2 ] \
  && grep -q '^cp destino=' "$TMP/rede41a/docker.log"; then
  ok "CA tardia: a espera nomeada TRAMA_CA espera e extrai (2 falhas de cp antes do acerto)"
else
  falha "CA tardia (rc=$RC, cp falhou ×$NFALHAS_CP): $OUT / $(cat "$TMP/prov41a.err")"
fi
if [ "$(stat -c %a "$TMP/h41-tardia/.bancada/ca-raiz.crt" 2>/dev/null)" = "644" ]; then
  ok "CA tardia: a raiz extraída nasce legível (644, régua do #24)"
else
  falha "CA tardia: modo da raiz: $(stat -c %a "$TMP/h41-tardia/.bancada/ca-raiz.crt" 2>/dev/null)"
fi

# --- a CA nunca aparece: morre nomeada, depois de
# esgotada a espera (mais de uma tentativa: esperou,
# não foi tiro único)
prepara_cenario "$TMP/h41-nunca" "$TMP/rede41b"
OUT=$(E2E_STUB_CP_FALHA_ATE=999 \
  roda_prov_em "$TMP/h41-nunca" "$TMP/rede41b" \
  prov-trama-nunca "$TMP/prov41b.err" 3) && RC=0 || RC=$?
NFALHAS_CP=$(grep -c 'cp falhou' "$TMP/rede41b/docker.log" || true)
if [ "$RC" -eq 2 ] \
  && grep -q 'ERR_PROVISIONAMENTO_CA' "$TMP/prov41b.err" \
  && [ "$NFALHAS_CP" -ge 3 ]; then
  ok "CA ausente: ERR_PROVISIONAMENTO_CA só depois de esgotada a espera ($NFALHAS_CP tentativas)"
else
  falha "CA ausente (rc=$RC, tentativas=$NFALHAS_CP): $(cat "$TMP/prov41b.err")"
fi

# --- o defeito derivado que a correção expôs: o
# harness COPIADO pra fora da árvore (o mundo do
# runner, que copia os dois harnesses pra área da
# rodada) derivava a raiz da árvore do próprio
# caminho — servidores/trama tem dois níveis, a
# cópia tem um — e a fonte da lib/esperar.sh falhava
# em silêncio: `esperar` não existia e as esperas
# sem guarda passavam por cima (no mundo instantâneo
# dos stubs, ninguém percebia). A correção do
# TRAMA_CA, primeira espera COM guarda do script,
# cobrou a função ausente e a suíte do runner
# quebrou nela. A âncora da árvore, no molde do
# E2E_GTS_DRIVER do harness do GoToSocial, é o
# E2E_TRAMA_DRIVER; sem árvore, a morte é nomeada
# ERR_PROVISIONAMENTO_ARVORE, antes de tudo.
prepara_cenario "$TMP/h41-copia" "$TMP/rede41c"
OUT=$(PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_TRAMA_DIRETORIO="$TMP/h41-copia" \
  E2E_TRAMA_REPO="$TMP/trama-fake" \
  E2E_TRAMA_STUB_REDE="$TMP/rede41c" \
  E2E_GTS_STUB_REDE="$TMP/rede41c" \
  E2E_CURL="$STUB_CURL" \
  E2E_RUN_ID=prov-trama-copia \
  E2E_ESPERA_INTERVALO=0.2 \
  E2E_TIMEOUT_BOOT=10 E2E_TIMEOUT_PROPAGACAO=10 \
  E2E_TRAMA_DRIVER="$RAIZ/drivers/trama/driver.sh" \
  bash "$TMP/h41-copia/provisionar.sh" \
  2>"$TMP/prov41c.err") && RC=0 || RC=$?
if [ "$RC" -eq 0 ] \
  && printf '%s' "$OUT" | grep -q 'PROVISIONAMENTO TRAMA: VERDE'; then
  ok "harness copiado: com E2E_TRAMA_DRIVER, a árvore se ancora e provisiona verde"
else
  falha "harness copiado com âncora (rc=$RC): $OUT / $(cat "$TMP/prov41c.err")"
fi

prepara_cenario "$TMP/h41-solto" "$TMP/rede41d"
OUT=$(PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_TRAMA_DIRETORIO="$TMP/h41-solto" \
  E2E_TRAMA_REPO="$TMP/trama-fake" \
  E2E_TRAMA_STUB_REDE="$TMP/rede41d" \
  E2E_GTS_STUB_REDE="$TMP/rede41d" \
  E2E_CURL="$STUB_CURL" \
  E2E_RUN_ID=prov-trama-solto \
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

printf '%s\n' '---'
printf 'verificações: %d, falhas: %d\n' "$TOTAL" "$FALHAS"
if [ "$FALHAS" -eq 0 ]; then
  printf 'TESTE PROVISIONAR TRAMA: VERDE\n'
  exit 0
fi
printf 'TESTE PROVISIONAR TRAMA: VERMELHO\n'
exit 1
