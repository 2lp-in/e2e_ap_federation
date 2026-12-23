#!/usr/bin/env bash
# tests/provisionar-gotosocial.sh — fumaça offline do
# provisionamento do test server GoToSocial
# (servidores/gotosocial/provisionar.sh, ticket #5), sem
# contêiner e sem rede: o `docker` do PATH é o stub
# (tests/stubs/docker.sh) e toda a HTTP — a do
# provisionamento e a do driver que ele chama — é o stub da
# API (tests/stubs/gotosocial-curl.sh).
#
# O que se prova aqui: a sequência inteira roda sem passo
# manual e é repetível — boot, criação da alice pela CLI,
# dança OAuth até o token gravado no .env, perfil fixo, P1
# publicado pelo driver e as verificações do passo 1. Rodar
# o provisionamento DUAS vezes tem que dar verde nas duas
# (a segunda não duplica conta nem P1).
#
# E a correção do ticket #27 (pós-4ª rodada do
# tulipa-infra#303): a conta criada pela CLI fica fora da
# vista do daemon até o restart — o stub do docker marca
# o cache-sujo no create (e o stub da API responde 404 no
# WebFinger e no ator enquanto a marca existe), e registra
# a sequência de chamadas do compose em docker.log
# (linhas `seq ...`): a prova confere o restart DEPOIS do
# create e um só no total — as repetições, com a alice já
# visível, não recriam nem reiniciam. Sem o restart no
# provisionamento, a 1ª execução morre em GTS_USUARIA,
# como na rodada real.
#
# E a correção do ticket #29 (pós-5ª rodada do
# tulipa-infra#303): o bloco OAuth seguia um fluxo que o
# GoToSocial 0.22.6 real não tem — o stub da API agora
# simula o estado de sessão do lado do servidor (os
# parâmetros OAuth só são gravados na sessão quando o
# authorize ABRE o fluxo; login válido responde 302; a
# página de consentimento não tem input nomeado nenhum;
# o POST do consentimento responde 302 com o código no
# Location), e a prova confere a ordem das chamadas no
# registro de URLs (abertura antes do login, consentimento
# depois) e a simulação em si, num cenário direto contra
# o stub: a dança fora de ordem recebe o 500 real do
# servidor. Com o bloco antigo, a 1ª execução morre com o
# erro exato da 5ª rodada (ERR_PROVISIONAMENTO_OAUTH:
# login recusado (HTTP 302)).
#
# E a correção do ticket #24 (pós-3ª rodada do
# tulipa-infra#303): a classe de permissões dos artefatos
# montados na sonda (uid 100) — o stub do docker simula o
# `cp` preservando 0600 e registra modo/dono de cada
# origem montada (e a origem ausente, que o daemon real
# criaria como root); a prova confere CA legível, tmp e
# estado graváveis por todos, estado nascido do script e
# a morte nomeada ERR_PROVISIONAMENTO_PERMISSAO.
#
# E a correção do ticket #22 (pós-2ª rodada do
# tulipa-infra#303): NÃO há porta publicada — o stub do
# docker registra as invocações `compose run` da sonda e
# o stub da API registra os argumentos das chamadas: a
# prova confere que toda a HTTP passou pelo transporte
# novo (serviço sonda, --cacert /ca/ca-raiz.crt, URL
# https://probe.local sem porta) e que NENHUMA chamada
# usou --resolve ou loopback (o desenho do #20, morto
# pela causa raiz do Engine 29.2.1). O compose e o
# env.example não podem ter porta nem E2E_GTS_PORTA. No
# fim, o harness copiado SOZINHO (sem E2E_GTS_DRIVER) tem
# que morrer com ERR_PROVISIONAMENTO_ARVORE.
#
# A prova contra o GtS de verdade é a prova viva na área do
# obizero (docs/gotosocial.md, pendência nomeada do #5).

set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
STUB_CURL=$RAIZ/tests/stubs/gotosocial-curl.sh

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/rede" "$TMP/harness" "$TMP/estado" \
  "$TMP/host-tmp"
cp "$RAIZ/tests/stubs/docker.sh" "$TMP/bin/docker"
chmod +x "$TMP/bin/docker"
cp "$RAIZ/servidores/gotosocial/provisionar.sh" \
  "$RAIZ/servidores/gotosocial/compose.yaml" \
  "$RAIZ/servidores/gotosocial/env.example" \
  "$TMP/harness/"
# o .env da rodada de teste: só a senha da alice, por ora —
# o token o provisionamento acrescenta
printf 'E2E_GTS_SENHA_ALICE=senha-de-teste-da-bancada\n' \
  >"$TMP/harness/.env"

export PATH="$TMP/bin:$PATH"
export E2E_GTS_STUB_REDE=$TMP/rede
export E2E_CURL=$STUB_CURL
export E2E_GTS_CURL=$STUB_CURL
export E2E_GTS_DIRETORIO=$TMP/harness
export E2E_GTS_DRIVER=$RAIZ/drivers/gotosocial/driver.sh
export E2E_RUN_ID=provisionamento-teste
export E2E_ESPERA_INTERVALO=0.2
export E2E_TIMEOUT_BOOT=15
export E2E_TIMEOUT_PROPAGACAO=15
# TMPDIR controlado: é dele que o provisionamento deriva
# o tmp (mktemp) e o diretório de estado da rodada — a
# prova da classe de permissões (ticket #24) confere os
# dois caminhos pelo nome
export TMPDIR="$TMP/host-tmp"

FALHOU=0
confere() {
  # confere <nome> <comando...>
  local nome=$1
  shift
  if "$@" >/dev/null 2>&1; then
    printf 'ok - %s\n' "$nome"
  else
    printf 'FALHA - %s\n' "$nome"
    FALHOU=1
  fi
}

roda() {
  # roda <n>: uma execução do provisionamento, com a saída
  # guardada pro diagnóstico
  "$TMP/harness/provisionar.sh" >"$TMP/prov-$1.log" 2>&1
}

if roda 1; then
  printf 'ok - provisionamento (1ª vez) sai 0\n'
else
  printf 'FALHA - provisionamento (1ª vez):\n'
  cat "$TMP/prov-1.log"
  FALHOU=1
fi

confere ".env ganhou o E2E_GTS_TOKEN" \
  grep -q '^E2E_GTS_TOKEN=token-' "$TMP/harness/.env"

# o transporte do #22 foi exercitado de verdade: toda a
# HTTP (do provisionamento e do driver) passou pelo
# `compose run` da sonda, com o --cacert da raiz montada
# em /ca e a URL sem porta — e nenhuma chamada usou o
# desenho morto do #20 (--resolve pro loopback)
confere "transporte passou pelo compose run da sonda" \
  grep -q '^run servico=sonda$' \
  "$TMP/rede/docker.log"
confere "sonda montou a raiz da CA em /ca" \
  grep -q '^run volume=.*/\.bancada:/ca:ro$' \
  "$TMP/rede/docker.log"
confere "chamadas com --cacert /ca/ca-raiz.crt" \
  grep -q '^cacert /ca/ca-raiz\.crt$' \
  "$TMP/rede/chamadas.log"
confere "URL sem porta (https://probe.local/...)" \
  grep -q '^url https://probe\.local/' \
  "$TMP/rede/chamadas.log"
confere "nenhuma chamada com --resolve" \
  bash -c "! grep -q '^resolve ' '$TMP/rede/chamadas.log'"
confere "nenhuma chamada pro loopback do host" \
  bash -c "! grep -q '127\.0\.0\.1' '$TMP/rede/chamadas.log'"
confere "wrapper persistido em .bancada/ pro reuso da rodada" \
  test -x "$TMP/harness/.bancada/curl-bancada.sh"
confere "raiz da CA persistida em .bancada/" \
  grep -q 'raiz-de-ca-de-mentira-da-bancada' \
  "$TMP/harness/.bancada/ca-raiz.crt"

# a classe de permissões do ticket #24 (3ª rodada do
# tulipa-infra#303): a sonda roda como uid 100 e lê/escreve
# os artefatos montados — a prova é sobre o registro de
# modos/donos do stub do docker e sobre os artefatos em
# disco, não sobre os três pontos um a um
ESTADO_RODADA=$TMP/host-tmp/e2e-gotosocial-provisionamento-teste
modo_e() {
  # modo_e <caminho> <modo-esperado>
  [ "$(stat -c %a "$1")" = "$2" ]
}
volume_com_modo() {
  # volume_com_modo <trecho-da-origem> <modo>: alguma
  # montagem registrada com aquela origem e aquele modo
  grep '^run volume-modo ' "$TMP/rede/docker.log" \
    | grep -F "src=$1" | grep -q " modo=$2 "
}
confere "stub extraiu a CA com o 0600 preservado (como o daemon)" \
  grep -q '^cp destino=.* modo=600$' "$TMP/rede/docker.log"
confere "CA em .bancada legível por todos depois da extração (644)" \
  modo_e "$TMP/harness/.bancada/ca-raiz.crt" 644
confere "CA montada em /ca legível pela sonda (644 no registro)" \
  grep -q '^run volume-arquivo dst=/ca/ca-raiz.crt modo=644$' \
  "$TMP/rede/docker.log"
confere "montagem /ca com origem atravessável por todos (755)" \
  volume_com_modo "$TMP/harness/.bancada" 755
confere "tmp montado gravável pro uid da sonda (777 no registro)" \
  volume_com_modo "$TMP/host-tmp/tmp." 777
confere "estado montado gravável por todos (777 no registro)" \
  volume_com_modo "$ESTADO_RODADA" 777
confere "nenhuma montagem com origem ausente (nada nasce do daemon)" \
  bash -c "! grep -q '^run volume-ausente=' '$TMP/rede/docker.log'"
confere "estado da rodada criado pelo script (dono = quem roda)" \
  bash -c "[ -d '$ESTADO_RODADA' ] && [ \"\$(stat -c %u '$ESTADO_RODADA')\" = \"\$(id -u)\" ]"
confere "compose sem porta publicada e sem interpolação de porta" \
  bash -c "! grep -qE '^[[:space:]]+ports:|\\\$\\{E2E_GTS_PORTA' '$RAIZ/servidores/gotosocial/compose.yaml'"
confere "env.example sem a chave E2E_GTS_PORTA" \
  bash -c "! grep -q '^E2E_GTS_PORTA=' '$RAIZ/servidores/gotosocial/env.example'"

# a alice enxerga o próprio P1 pelo driver (o passo 1,
# confirmado pela superfície do instrumento)
TOKEN=$(sed -n 's/^E2E_GTS_TOKEN=//p' "$TMP/harness/.env")
confere "driver confirma o P1 da alice (curtidas P1 = 0)" \
  env E2E_USUARIA=alice@probe.local E2E_PAR=bia@tested.local \
  E2E_CORPUS_DIR="$RAIZ/corpus" E2E_GTS_TOKEN="$TOKEN" \
  E2E_GTS_ESTADO="$TMP/estado" \
  "$RAIZ/drivers/gotosocial/driver.sh" curtidas P1

if roda 2; then
  printf 'ok - provisionamento (2ª vez, repetição) sai 0\n'
else
  printf 'FALHA - provisionamento (2ª vez):\n'
  cat "$TMP/prov-2.log"
  FALHOU=1
fi

# a repetição não duplicou o P1: continua um post só da alice
# com o conteúdo do corpus (a rede do stub guarda os posts)
N_P1=$(grep -l '^corpus=P1$' "$TMP"/rede/posts/*.meta 2>/dev/null | wc -l)
if [ "$N_P1" -eq 1 ]; then
  printf 'ok - repetição não duplicou o P1 (1 post)\n'
else
  printf 'FALHA - posts P1 na rede: %s (esperado 1)\n' "$N_P1"
  FALHOU=1
fi

# terceira vez: o wrapper persistido em .bancada/ é
# regenerado sem erro e o transporte segue sendo a sonda
# (nenhuma regressão pro desenho de porta do #20)
if "$TMP/harness/provisionar.sh" >"$TMP/prov-3.log" 2>&1; then
  printf 'ok - provisionamento (3ª vez) sai 0\n'
else
  printf 'FALHA - provisionamento (3ª vez):\n'
  cat "$TMP/prov-3.log"
  FALHOU=1
fi
confere "3ª vez ainda sem --resolve nenhum" \
  bash -c "! grep -q '^resolve ' '$TMP/rede/chamadas.log'"

# a ordem do #27 na sequência registrada pelo stub do
# docker: o create existe, o restart existe, e o restart
# vem DEPOIS do create — e as repetições não multiplicam
# nenhum dos dois (a alice já visível não recria nem
# reinicia)
LINHA_CREATE=$(grep -n '^seq exec admin account create$' \
  "$TMP/rede/docker.log" | head -n 1 | cut -d: -f1)
LINHA_RESTART=$(grep -n '^seq restart gotosocial$' \
  "$TMP/rede/docker.log" | head -n 1 | cut -d: -f1)
confere "create registrado na sequência do compose" \
  test -n "$LINHA_CREATE"
confere "restart registrado na sequência do compose" \
  test -n "$LINHA_RESTART"
confere "restart DEPOIS do create (a ordem do #27)" \
  bash -c "[ -n '$LINHA_CREATE' ] && [ -n '$LINHA_RESTART' ] && [ '$LINHA_RESTART' -gt '$LINHA_CREATE' ]"
confere "um create só no total (repetição não recria)" \
  bash -c "[ \$(grep -c '^seq exec admin account create$' '$TMP/rede/docker.log') -eq 1 ]"
confere "um restart só no total (repetição não reinicia)" \
  bash -c "[ \$(grep -c '^seq restart gotosocial$' '$TMP/rede/docker.log') -eq 1 ]"
# e a espera de boot do restart é NOMEADA e rodou: o log
# da 1ª execução carrega a confirmação do GTS_REINICIO
# (é ela que separa "não voltou do restart" de "a usuária
# não apareceu" no diagnóstico da rodada real)
confere "espera GTS_REINICIO confirmada no log da 1ª execução" \
  grep -q 'GTS_REINICIO' "$TMP/prov-1.log"

# a ordem do #29 no registro de URLs do stub da API: a
# abertura no authorize (com os parâmetros) vem ANTES do
# login, e a leitura do consentimento (authorize puro,
# sem query — quem carrega os parâmetros é a sessão) vem
# DEPOIS; e cada rodada dança uma vez só (3 rodadas
# verdes até aqui, 3 logins)
LINHA_ABERTURA=$(grep -nF 'url https://probe.local/oauth/authorize?client_id=' \
  "$TMP/rede/chamadas.log" | head -n 1 | cut -d: -f1)
LINHA_LOGIN=$(grep -nF 'url https://probe.local/auth/sign_in' \
  "$TMP/rede/chamadas.log" | head -n 1 | cut -d: -f1)
LINHA_CONSENT=$(grep -n '^url https://probe\.local/oauth/authorize$' \
  "$TMP/rede/chamadas.log" | head -n 1 | cut -d: -f1)
confere "abertura no authorize registrada" \
  test -n "$LINHA_ABERTURA"
confere "login registrado" \
  test -n "$LINHA_LOGIN"
confere "leitura do consentimento registrada" \
  test -n "$LINHA_CONSENT"
confere "abertura ANTES do login (a ordem do #29)" \
  bash -c "[ -n '$LINHA_ABERTURA' ] && [ -n '$LINHA_LOGIN' ] && [ '$LINHA_ABERTURA' -lt '$LINHA_LOGIN' ]"
confere "consentimento DEPOIS do login (a ordem do #29)" \
  bash -c "[ -n '$LINHA_LOGIN' ] && [ -n '$LINHA_CONSENT' ] && [ '$LINHA_LOGIN' -lt '$LINHA_CONSENT' ]"
confere "um login só por rodada (3 no total)" \
  bash -c "[ \$(grep -cxF 'url https://probe.local/auth/sign_in' '$TMP/rede/chamadas.log') -eq 3 ]"
confere "uma abertura só por rodada (3 no total)" \
  bash -c "[ \$(grep -cF 'url https://probe.local/oauth/authorize?client_id=' '$TMP/rede/chamadas.log') -eq 3 ]"

# o harness copiado sozinho (a árvore sem drivers/, lib/
# e corpus/, e sem E2E_GTS_DRIVER pra salvá-lo) morre com
# o erro nomeado da árvore, antes de subir contêiner
mkdir -p "$TMP/so-harness"
cp "$RAIZ/servidores/gotosocial/provisionar.sh" \
  "$RAIZ/servidores/gotosocial/compose.yaml" \
  "$RAIZ/servidores/gotosocial/env.example" \
  "$TMP/so-harness/"
printf 'E2E_GTS_SENHA_ALICE=senha-de-teste-da-bancada\n' \
  >"$TMP/so-harness/.env"
if env -u E2E_GTS_DRIVER \
  E2E_GTS_DIRETORIO="$TMP/so-harness" \
  "$TMP/so-harness/provisionar.sh" >"$TMP/so.log" 2>&1; then
  printf 'FALHA - harness sozinho NÃO podia provisionar\n'
  FALHOU=1
elif grep -q 'ERR_PROVISIONAMENTO_ARVORE' "$TMP/so.log"; then
  printf 'ok - harness sozinho morre com ERR_PROVISIONAMENTO_ARVORE\n'
else
  printf 'FALHA - harness sozinho morreu sem o erro da árvore:\n'
  cat "$TMP/so.log"
  FALHOU=1
fi

# e a morte nomeada da classe: com o caminho do estado da
# rodada ocupado por um ARQUIVO, o diretório de estado não
# pode nascer do script — o provisionamento tem que morrer
# com ERR_PROVISIONAMENTO_PERMISSAO, nunca deixar o daemon
# (ou o improviso) decidir
mkdir -p "$TMP/host-tmp2"
: >"$TMP/host-tmp2/e2e-gotosocial-provisionamento-teste"
if TMPDIR="$TMP/host-tmp2" \
  "$TMP/harness/provisionar.sh" >"$TMP/perm.log" 2>&1; then
  printf 'FALHA - estado impossível NÃO podia provisionar\n'
  FALHOU=1
elif grep -q 'ERR_PROVISIONAMENTO_PERMISSAO' "$TMP/perm.log"; then
  printf 'ok - estado impossível morre com ERR_PROVISIONAMENTO_PERMISSAO\n'
else
  printf 'FALHA - estado impossível morreu sem o erro nomeado:\n'
  cat "$TMP/perm.log"
  FALHOU=1
fi

# e a conferência do garante_modo: um chmod que ACEITA o
# pedido mas NÃO aplica o modo (sistema de arquivos que
# ignora modo) não pode passar — quem garante é a
# conferência do modo resultante, e a morte é a nomeada.
# O cenário injeta um chmod de mentira no PATH que faz
# exatamente isso com a CA.
mkdir -p "$TMP/bin-mudo"
cat >"$TMP/bin-mudo/chmod" <<'EOF'
#!/usr/bin/env bash
# chmod de mentira do cenário: pro caminho da CA, finge
# sucesso sem aplicar modo nenhum; pro resto, o de verdade
for a in "$@"; do
  case $a in
    *ca-raiz.crt)
      exit 0
      ;;
  esac
done
exec /usr/bin/chmod "$@"
EOF
chmod +x "$TMP/bin-mudo/chmod"
# a CA persistida das rodadas anteriores já está em 644 —
# o cenário a devolve ao 600 do daemon, que é o estado de
# onde a garantia parte (o cp do stub preserva o modo do
# arquivo que já existe)
chmod 600 "$TMP/harness/.bancada/ca-raiz.crt"
if PATH="$TMP/bin-mudo:$PATH" \
  "$TMP/harness/provisionar.sh" >"$TMP/mudo.log" 2>&1; then
  printf 'FALHA - chmod que não aplica NÃO podia provisionar\n'
  FALHOU=1
elif grep -q 'ERR_PROVISIONAMENTO_PERMISSAO' "$TMP/mudo.log"; then
  printf 'ok - chmod que não aplica morre com ERR_PROVISIONAMENTO_PERMISSAO\n'
else
  printf 'FALHA - chmod que não aplica morreu sem o erro nomeado:\n'
  cat "$TMP/mudo.log"
  FALHOU=1
fi

# e a simulação do stub é a do servidor real (ticket
# #29), provada direto contra o stub da API: a dança FORA
# de ordem — login primeiro, authorize depois — recebe o
# 500 real do 0.22.6, com a mensagem dele; e a abertura
# do authorize numa sessão nova responde 303 pro sign_in
# gravando o cookie da sessão. (Este cenário roda DEPOIS
# das contagens de chamadas: ele também chama o stub e
# acrescentaria linhas ao chamadas.log.)
JAR_CEN=$TMP/jar-cenario
JAR_ABERT=$TMP/jar-abertura
CORPO_CEN=$TMP/corpo-cenario
chama_stub() {
  # chama_stub <metodo> <url> [args...]: imprime o código
  # HTTP; o corpo fica em $CORPO_CEN
  local metodo=$1 url=$2
  shift 2
  "$STUB_CURL" -sS -X "$metodo" "$url" \
    -o "$CORPO_CEN" -w '%{http_code}' "$@"
}
COD=$(chama_stub POST https://probe.local/auth/sign_in \
  -c "$JAR_CEN" \
  --data-urlencode "username=alice@probe.local" \
  --data-urlencode "password=senha-de-teste-da-bancada")
confere "cenário: login sem abertura responde 302" \
  test "$COD" = "302"
COD=$(chama_stub GET \
  "https://probe.local/oauth/authorize?client_id=app-cenario&redirect_uri=urn:ietf:wg:oauth:2.0:oob&response_type=code&scope=read+write" \
  -b "$JAR_CEN")
confere "cenário: authorize depois do login responde 500" \
  test "$COD" = "500"
confere "cenário: o 500 é o do servidor (redirect_uri fora da sessão)" \
  grep -q 'key redirect_uri not found in session' "$CORPO_CEN"
COD=$(chama_stub GET \
  "https://probe.local/oauth/authorize?client_id=app-cenario&redirect_uri=urn:ietf:wg:oauth:2.0:oob&response_type=code&scope=read+write" \
  -c "$JAR_ABERT")
confere "cenário: abertura do authorize responde 303" \
  test "$COD" = "303"
confere "cenário: abertura grava o cookie da sessão no jar" \
  grep -q 'gotosocial-probe.local=sessao-' "$JAR_ABERT"
# e a dança CERTA, dirigida à mão contra o stub, fecha o
# ciclo inteiro — é a fidelidade da simulação provada
# passo a passo, independente do provisionamento:
# abertura (303 + cookie) → login (302) → consentimento
# (200, formulário sem input nomeado, como a página real)
# → aprovação (302, código no Location) → token
JAR_DANCA=$TMP/jar-danca
CABEC_DANCA=$TMP/cabec-danca
COD=$(chama_stub GET \
  "https://probe.local/oauth/authorize?client_id=app-cenario&redirect_uri=urn:ietf:wg:oauth:2.0:oob&response_type=code&scope=read+write" \
  -c "$JAR_DANCA")
confere "cenário: abertura da dança responde 303" \
  test "$COD" = "303"
COD=$(chama_stub POST https://probe.local/auth/sign_in \
  -b "$JAR_DANCA" -c "$JAR_DANCA" \
  --data-urlencode "username=alice@probe.local" \
  --data-urlencode "password=senha-de-teste-da-bancada")
confere "cenário: login da dança responde 302" \
  test "$COD" = "302"
COD=$(chama_stub GET https://probe.local/oauth/authorize \
  -b "$JAR_DANCA")
confere "cenário: consentimento da dança responde 200" \
  test "$COD" = "200"
confere "cenário: página de consentimento tem o formulário" \
  grep -q 'action="/oauth/authorize"' "$CORPO_CEN"
confere "cenário: consentimento NÃO tem input nomeado (como a página real)" \
  bash -c "! grep -q 'name=\"' '$CORPO_CEN'"
COD=$(chama_stub POST https://probe.local/oauth/authorize \
  -b "$JAR_DANCA" -D "$CABEC_DANCA")
confere "cenário: aprovação da dança responde 302" \
  test "$COD" = "302"
CODIGO_CEN=$(sed -n 's/^[Ll]ocation: //p' "$CABEC_DANCA" \
  | tr -d '\r' \
  | sed -n 's/.*[?&]code=\([^&[:space:]]*\).*/\1/p' | head -n 1)
confere "cenário: código da dança veio no Location" \
  test -n "$CODIGO_CEN"
COD=$(chama_stub POST https://probe.local/oauth/token \
  --data "grant_type=authorization_code&code=$CODIGO_CEN&client_id=app-cenario&client_secret=segredo&redirect_uri=urn:ietf:wg:oauth:2.0:oob")
confere "cenário: troca pelo token responde 200" \
  test "$COD" = "200"
confere "cenário: token emitido na troca" \
  grep -q '"access_token": "token-' "$CORPO_CEN"

if [ "$FALHOU" -eq 0 ]; then
  printf 'TESTE PROVISIONAMENTO GOTOSOCIAL: VERDE\n'
  exit 0
fi
printf 'TESTE PROVISIONAMENTO GOTOSOCIAL: VERMELHO\n'
exit 1
