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
# E a correção do ticket #31 (pós-6ª rodada do
# tulipa-infra#303): a verificação do ator lia o
# documento sem HTTP Signature, e o GoToSocial 0.22.6
# impõe Authorized Fetch nesse endpoint — 401 com
# "http request wasn't signed..." por 120s, até a
# espera GTS_ATOR expirar sem publicKey à vista. O stub
# da API agora simula o Authorized Fetch (401 com o
# corpo exato sem assinatura válida; verificação
# CRIPTOGRÁFICA da assinatura contra a chave pública
# versionada da identidade-sonda), e a prova confere a
# busca assinada no registro de chamadas, a fiação nova
# do compose/Caddyfile, a consistência da identidade
# servida e a discriminação da simulação em cenário
# direto (sem assinatura → 401, chave errada → 401,
# keyId de outra identidade → 401, assinatura certa →
# 200 com publicKey). Sem a busca assinada no
# provisionamento, a 1ª execução morre com o erro exato
# da 6ª rodada (ERR_PROVISIONAMENTO_VERIFICACAO: ator
# da alice sem publicKey).
#
# E a correção do ticket #33 (pós-7ª rodada do
# tulipa-infra#303): a busca assinada do #31 aconteceu,
# mas o httpclient do GoToSocial 0.22.6 bloqueou a
# desreferência da chave da sonda — sonda.local resolve
# pro IP privado da rede da bancada e a proteção SSRF
# dele recusa discar pra faixa privada/reservada
# ("dial within blocked / reserved IP range"), então o
# daemon respondeu 401 à busca assinada e a espera
# GTS_ATOR expirou sem a publicKey que ele não pôde ir
# buscar. A correção é fiação declarada: a knob da
# versão pinada (http-client.allow-ips, flag
# --http-client-allow-ips conferida no --help do
# binário) entra no compose como
# GTS_HTTP_CLIENT_ALLOW_IPS com a sub-rede exata da
# bancada — a mesma do ipam e do trusted-proxies —, e o
# provisionamento ganha um preflight de coerência de
# rede, antes do boot: subnet do compose, allow-ips e
# trusted-proxies têm que ser o mesmo CIDR, senão a
# morte é ERR_PROVISIONAMENTO_REDE, antes de qualquer
# `up`. O que se prova AQUI é a fiação (a allowlist
# presente, com o CIDR certo, e a coerência dos três
# lugares conferida do compose) e a morte nomeada da
# divergência; o comportamento do httpclient real — a
# desreferência aceita — stub nenhum simula: é a
# rodada viva do #303 pós-merge, pendência nomeada do
# ticket. Sem o preflight, os cenários de divergência
# abaixo provisionam verdes contra os stubs (a fiação
# errada passaria em silêncio até a rodada viva).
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
# E a correção do ticket #62 (da investigação do #59,
# decisão da Lumen): a alice nasce LOCKED por desenho do
# GoToSocial 0.22.6 — o create via admin não preenche o
# campo e o modelo o declara default:true — e o
# provisionamento nunca a destravava, então todo Follow
# pra ela estacionava como FollowRequest em silêncio (a
# 3ª tentativa da rodada viva do archelon, tulipa-infra#406,
# mediu; o #59 identificou o mecanismo na fonte). O stub
# da API agora modela o default medido (conta nasce
# locked=true, registro sem o campo vale true, o
# update_credentials com locked=false grava o destrave e
# o verify_credentials devolve o campo), o stub do docker
# grava locked=true no create, e a prova confere o
# destrave no registro da alice, um por rodada, ANTES da
# publicação do P1 — e a morte nomeada
# ERR_PROVISIONAMENTO_DESTRAVE no cenário do knob
# E2E_GTS_STUB_SEM_DESTRAVE=1, em que o update_credentials
# ignora o campo: destrave que não pegou não pode deixar o
# provisionamento declarar o test server pronto. Sem o
# passo do destrave no provisionamento, a alice fica
# locked=true no registro e a prova fica vermelha pelo
# mecanismo do #59, não por acaso.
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
# o harness inteiro (provisionar.sh, compose, Caddyfile,
# env.example e a identidade-sonda de sonda/, que o
# provisionamento lê pra assinar a busca do ator — #31)
cp -r "$RAIZ/servidores/gotosocial/." "$TMP/harness/"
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

# o destrave do #62, já na 1ª execução: a alice nasceu
# locked=true no create do stub do docker (o default
# medido) e o provisionamento a destravou — o registro
# dela guarda locked=false, que é o estado que a rodada
# consome (sem ele, o Follow do passo 2 estaciona)
confere "alice destravada no registro (locked=false, ticket #62)" \
  grep -q '^locked=false$' "$TMP/rede/contas/alice@probe.local"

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

# o destrave do #62 no registro de chamadas: um por
# rodada (3 rodadas verdes até aqui, 3 destraves), e o
# primeiro ANTES da primeira leitura das postagens da
# alice (a observação do P1, na seção 5) — destravar
# depois de publicar seria destravar depois de a
# coreografia já ter consumido a conta
LINHA_DESTRAVE=$(grep -n '^update_credentials locked=false$' \
  "$TMP/rede/chamadas.log" | head -n 1 | cut -d: -f1)
LINHA_P1=$(grep -n '^url https://probe\.local/api/v1/accounts/[^ ]*/statuses' \
  "$TMP/rede/chamadas.log" | head -n 1 | cut -d: -f1)
confere "destrave registrado no update_credentials" \
  test -n "$LINHA_DESTRAVE"
confere "um destrave só por rodada (3 no total, ticket #62)" \
  bash -c "[ \$(grep -c '^update_credentials locked=false$' '$TMP/rede/chamadas.log') -eq 3 ]"
confere "destrave ANTES da observação do P1 (ticket #62)" \
  bash -c "[ -n '$LINHA_DESTRAVE' ] && [ -n '$LINHA_P1' ] && [ '$LINHA_DESTRAVE' -lt '$LINHA_P1' ]"

# a busca assinada do #31, no registro de chamadas do
# stub da API e na sequência do stub do docker: a busca
# do ator foi assinada com o keyId da identidade-sonda,
# e o .bancada (origem das montagens /ca e /ca-bancada)
# já existia em TODO up — nasceu do script, antes do
# contêiner, nunca do daemon
confere "busca do ator assinada com a identidade-sonda" \
  grep -q '^assinatura keyId=https://sonda\.local/users/sonda#main-key$' \
  "$TMP/rede/chamadas.log"
# e TODA busca do ator foi assinada: 3 rodadas verdes até
# aqui, uma busca por rodada (a sonda acerta de primeira
# contra o stub), 3 assinaturas da sonda — uma busca
# anônima no meio (assinar só às vezes, cache de
# assinatura, sonda que assina uma vez só) aparece na
# contagem antes de virar a próxima rodada viva perdida
confere "toda busca do ator foi assinada (3 buscas, 3 assinaturas)" \
  bash -c "[ \$(grep -cxF 'url https://probe.local/users/alice' '$TMP/rede/chamadas.log') -eq 3 ] && [ \$(grep -c '^assinatura keyId=https://sonda\.local/users/sonda#main-key\$' '$TMP/rede/chamadas.log') -eq 3 ]"
# e toda busca do ator declarou o Accept de
# ActivityPub (guarda do ticket #43): é a metade da
# negociação de conteúdo que o outro harness perdeu
# — aqui ela sempre esteve certa, e a guarda a fixa
confere "toda busca do ator declara Accept: application/activity+json (ticket #43)" \
  so_aceite_ap "$TMP/rede/chamadas.log" \
  https://probe.local/users/alice
confere ".bancada existia antes do up (nasce do script)" \
  grep -q '^seq up bancada=presente$' \
  "$TMP/rede/docker.log"
confere "nenhum up com .bancada ausente" \
  bash -c "! grep -q '^seq up bancada=ausente$' '$TMP/rede/docker.log'"
# a fiação da identidade-sonda no compose e no Caddyfile
# (a prova ao vivo é a rodada; aqui, a fiação declarada):
# o daemon com a CA da bancada na loja, o Caddy servindo
# a identidade no nome dela
confere "compose: gotosocial com SSL_CERT_FILE da CA da bancada" \
  grep -q 'SSL_CERT_FILE: /ca-bancada/ca-raiz\.crt' \
  "$RAIZ/servidores/gotosocial/compose.yaml"
confere "compose: gotosocial monta o diretório .bancada" \
  grep -q '\./\.bancada:/ca-bancada:ro' \
  "$RAIZ/servidores/gotosocial/compose.yaml"
confere "compose: caddy com o alias sonda.local" \
  grep -q -- '- sonda\.local' \
  "$RAIZ/servidores/gotosocial/compose.yaml"
confere "compose: caddy monta a raiz estática da sonda" \
  grep -q '\./sonda/www:/srv/sonda:ro' \
  "$RAIZ/servidores/gotosocial/compose.yaml"
confere "Caddyfile: bloco sonda.local de pé" \
  grep -q '^sonda\.local {' \
  "$RAIZ/servidores/gotosocial/Caddyfile"
# e a identidade servida é a identidade versionada: o
# publicKeyPem do documento do ator é, byte a byte, a
# chave pública de sonda/chaves/ — documento e chave não
# podem derivar um do outro em silêncio
confere "ator da sonda carrega a chave pública versionada" \
  bash -c "jq -r '.publicKey.publicKeyPem' '$RAIZ/servidores/gotosocial/sonda/www/users/sonda' | diff -q - '$RAIZ/servidores/gotosocial/sonda/chaves/sonda.pub.pem' >/dev/null"
confere "keyId do ator da sonda é o da identidade" \
  bash -c "[ \"\$(jq -r '.publicKey.id' '$RAIZ/servidores/gotosocial/sonda/www/users/sonda')\" = 'https://sonda.local/users/sonda#main-key' ]"
confere "WebFinger da sonda aponta o self pro ator" \
  bash -c "jq -e '.subject == \"acct:sonda@sonda.local\" and ([.links[] | select(.rel == \"self\") | .href] == [\"https://sonda.local/users/sonda\"])' '$RAIZ/servidores/gotosocial/sonda/www/.well-known/webfinger' >/dev/null"
# a fiação da allowlist SSRF do #33 (a prova ao vivo é a
# rodada; aqui, a fiação declarada): a sub-rede da
# bancada está fixada no ipam, e o allow-ips do cliente
# HTTP do daemon declara exatamente ela — o mesmo CIDR
# que o trusted-proxies já declarava. Os três lugares
# coerentes é o que o preflight de rede do
# provisionamento confere a cada rodada; aqui a prova
# fixa o valor de hoje, pra troca de sub-rede ser
# emenda deliberada dos três lugares, nunca deriva.
confere "compose: sub-rede da bancada fixada no ipam" \
  grep -q 'subnet: 172\.30\.10\.0/24' \
  "$RAIZ/servidores/gotosocial/compose.yaml"
confere "compose: gotosocial com allow-ips da sub-rede da bancada" \
  grep -q 'GTS_HTTP_CLIENT_ALLOW_IPS: "172\.30\.10\.0/24"' \
  "$RAIZ/servidores/gotosocial/compose.yaml"
confere "compose: trusted-proxies com o mesmo CIDR da allowlist" \
  grep -q 'GTS_TRUSTED_PROXIES: 172\.30\.10\.0/24' \
  "$RAIZ/servidores/gotosocial/compose.yaml"
# e o nome do projeto (ticket #37): é DESTE compose que
# sai a rede bancada-gotosocial_bancada que o harness do
# SUT consome como externa na rodada conjunta — o nome
# canônico é do dono da rede, e a troca dele é emenda
# deliberada dos dois harnesses, nunca deriva de um lado
confere "compose: o projeto declara o nome canônico da rede" \
  grep -q '^name: bancada-gotosocial$' \
  "$RAIZ/servidores/gotosocial/compose.yaml"

# o harness copiado sozinho (a árvore sem drivers/, lib/
# e corpus/, e sem E2E_GTS_DRIVER pra salvá-lo) morre com
# o erro nomeado da árvore, antes de subir contêiner
mkdir -p "$TMP/so-harness"
cp -r "$RAIZ/servidores/gotosocial/." "$TMP/so-harness/"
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

# e a ferramenta da assinatura quebrada morre NOMEADA
# antes do boot (ticket #31): sem a chave privada da
# identidade-sonda no harness, o provisionamento não
# sobe contêiner nenhum esperando uma busca que nunca
# vai assinar — o preflight morre com
# ERR_PROVISIONAMENTO_ASSINATURA
mkdir -p "$TMP/sem-chave"
cp -r "$RAIZ/servidores/gotosocial/." "$TMP/sem-chave/"
rm "$TMP/sem-chave/sonda/chaves/sonda.priv.pem"
printf 'E2E_GTS_SENHA_ALICE=senha-de-teste-da-bancada\n' \
  >"$TMP/sem-chave/.env"
if E2E_GTS_DIRETORIO="$TMP/sem-chave" \
  "$TMP/sem-chave/provisionar.sh" >"$TMP/sem-chave.log" 2>&1; then
  printf 'FALHA - harness sem a chave da sonda NÃO podia provisionar\n'
  FALHOU=1
elif grep -q 'ERR_PROVISIONAMENTO_ASSINATURA' "$TMP/sem-chave.log"; then
  printf 'ok - sem a chave da sonda morre com ERR_PROVISIONAMENTO_ASSINATURA\n'
else
  printf 'FALHA - sem a chave da sonda morreu sem o erro nomeado:\n'
  cat "$TMP/sem-chave.log"
  FALHOU=1
fi

# e a fiação de rede divergente morre NOMEADA antes do
# boot (ticket #33): sem a allowlist no compose, o
# daemon real se recusaria a desreferenciar a
# identidade-sonda e a rodada viva morreria no passo 6
# — aqui, o provisionamento tem que morrer com
# ERR_PROVISIONAMENTO_REDE no preflight, sem subir
# contêiner nenhum (a contagem de `seq up` do stub do
# docker não se move)
UPS_ANTES=$(grep -c '^seq up' "$TMP/rede/docker.log")
mkdir -p "$TMP/sem-allowlist"
cp -r "$RAIZ/servidores/gotosocial/." "$TMP/sem-allowlist/"
sed -i '/GTS_HTTP_CLIENT_ALLOW_IPS/d' \
  "$TMP/sem-allowlist/compose.yaml"
printf 'E2E_GTS_SENHA_ALICE=senha-de-teste-da-bancada\n' \
  >"$TMP/sem-allowlist/.env"
if E2E_GTS_DIRETORIO="$TMP/sem-allowlist" \
  "$TMP/sem-allowlist/provisionar.sh" >"$TMP/sem-allowlist.log" 2>&1; then
  printf 'FALHA - harness sem allowlist NÃO podia provisionar\n'
  FALHOU=1
elif grep -q 'ERR_PROVISIONAMENTO_REDE' "$TMP/sem-allowlist.log"; then
  printf 'ok - sem allowlist morre com ERR_PROVISIONAMENTO_REDE\n'
else
  printf 'FALHA - sem allowlist morreu sem o erro nomeado:\n'
  cat "$TMP/sem-allowlist.log"
  FALHOU=1
fi
confere "sem allowlist: nenhum up aconteceu (morte no preflight)" \
  bash -c "[ \$(grep -c '^seq up' '$TMP/rede/docker.log') -eq $UPS_ANTES ]"
# e a allowlist presente mas DIVERGENTE da sub-rede
# declarada (o CIDR trocado num lugar só) morre do
# mesmo jeito: a coerência é dos três lugares, não a
# presença de uma linha qualquer
mkdir -p "$TMP/allowlist-divergente"
cp -r "$RAIZ/servidores/gotosocial/." "$TMP/allowlist-divergente/"
sed -i 's|GTS_HTTP_CLIENT_ALLOW_IPS: "45.148.10.0/24"|GTS_HTTP_CLIENT_ALLOW_IPS: "45.148.99.0/24"|' \
  "$TMP/allowlist-divergente/compose.yaml"
printf 'E2E_GTS_SENHA_ALICE=senha-de-teste-da-bancada\n' \
  >"$TMP/allowlist-divergente/.env"
if E2E_GTS_DIRETORIO="$TMP/allowlist-divergente" \
  "$TMP/allowlist-divergente/provisionar.sh" >"$TMP/divergente.log" 2>&1; then
  printf 'FALHA - allowlist divergente NÃO podia provisionar\n'
  FALHOU=1
elif grep -q 'ERR_PROVISIONAMENTO_REDE' "$TMP/divergente.log"; then
  printf 'ok - allowlist divergente morre com ERR_PROVISIONAMENTO_REDE\n'
else
  printf 'FALHA - allowlist divergente morreu sem o erro nomeado:\n'
  cat "$TMP/divergente.log"
  FALHOU=1
fi
confere "allowlist divergente: nenhum up aconteceu (morte no preflight)" \
  bash -c "[ \$(grep -c '^seq up' '$TMP/rede/docker.log') -eq $UPS_ANTES ]"
# e o terceiro lugar da coerência, o trusted-proxies
# divergente (reforço da ph7: a mutação cobriu subnet e
# allowlist; a comparação é dos TRÊS lugares, e o
# cenário do proxies é a perna que faltava) — mesma
# morte nomeada, mesmo preflight
mkdir -p "$TMP/proxies-divergente"
cp -r "$RAIZ/servidores/gotosocial/." "$TMP/proxies-divergente/"
sed -i 's|GTS_TRUSTED_PROXIES: 45.148.10.0/24|GTS_TRUSTED_PROXIES: 45.148.99.0/24|' \
  "$TMP/proxies-divergente/compose.yaml"
printf 'E2E_GTS_SENHA_ALICE=senha-de-teste-da-bancada\n' \
  >"$TMP/proxies-divergente/.env"
if E2E_GTS_DIRETORIO="$TMP/proxies-divergente" \
  "$TMP/proxies-divergente/provisionar.sh" >"$TMP/proxies.log" 2>&1; then
  printf 'FALHA - trusted-proxies divergente NÃO podia provisionar\n'
  FALHOU=1
elif grep -q 'ERR_PROVISIONAMENTO_REDE' "$TMP/proxies.log"; then
  printf 'ok - trusted-proxies divergente morre com ERR_PROVISIONAMENTO_REDE\n'
else
  printf 'FALHA - trusted-proxies divergente morreu sem o erro nomeado:\n'
  cat "$TMP/proxies.log"
  FALHOU=1
fi
confere "trusted-proxies divergente: nenhum up aconteceu (morte no preflight)" \
  bash -c "[ \$(grep -c '^seq up' '$TMP/rede/docker.log') -eq $UPS_ANTES ]"
# e a faixa canônica em si (tickets #84/#86): a
# coerência dos três lugares não basta — dono e knobs
# podem derivar JUNTOS pra outra faixa privada numa
# troca futura e a barreira do Pixelfed (o validateUrl
# julga o IP resolvido, sem knob) reabriria em
# silêncio. O valor é afirmado contra o compose REAL
# do dono: os três lugares dizem 45.148.10.0/24, a
# faixa global da decisão do #84 — renumerar de novo
# é trocar a faixa E esta guarda, nomeado, nunca
# derivar calado
confere "a subnet do dono é a faixa global canônica do #84 (45.148.10.0/24)" \
  grep -qF 'subnet: 45.148.10.0/24' \
  "$RAIZ/servidores/gotosocial/compose.yaml"
confere "GTS_HTTP_CLIENT_ALLOW_IPS diz a faixa canônica do #84" \
  grep -qF 'GTS_HTTP_CLIENT_ALLOW_IPS: "45.148.10.0/24"' \
  "$RAIZ/servidores/gotosocial/compose.yaml"
confere "GTS_TRUSTED_PROXIES diz a faixa canônica do #84" \
  grep -qF 'GTS_TRUSTED_PROXIES: 45.148.10.0/24' \
  "$RAIZ/servidores/gotosocial/compose.yaml"
# e o quarto lugar da coerência (ticket #37): o NOME do
# projeto divergente — a rede nasceria com outro nome e
# o harness do SUT, que a consome como externa por
# bancada-gotosocial_bancada, morreria no preflight dele
# no meio da rodada conjunta (foi o que a preparação da
# rodada inaugural achou, tulipa-infra#378, com os lados
# trocados). Aqui o dono confere o próprio nome antes do
# boot: mesma morte nomeada, mesmo preflight
mkdir -p "$TMP/nome-divergente"
cp -r "$RAIZ/servidores/gotosocial/." "$TMP/nome-divergente/"
sed -i 's|^name: bancada-gotosocial$|name: bancada-outra|' \
  "$TMP/nome-divergente/compose.yaml"
printf 'E2E_GTS_SENHA_ALICE=senha-de-teste-da-bancada\n' \
  >"$TMP/nome-divergente/.env"
if E2E_GTS_DIRETORIO="$TMP/nome-divergente" \
  "$TMP/nome-divergente/provisionar.sh" >"$TMP/nome.log" 2>&1; then
  printf 'FALHA - nome do projeto divergente NÃO podia provisionar\n'
  FALHOU=1
elif grep -q 'ERR_PROVISIONAMENTO_REDE' "$TMP/nome.log"; then
  printf 'ok - nome do projeto divergente morre com ERR_PROVISIONAMENTO_REDE\n'
else
  printf 'FALHA - nome divergente morreu sem o erro nomeado:\n'
  cat "$TMP/nome.log"
  FALHOU=1
fi
confere "nome divergente: nenhum up aconteceu (morte no preflight)" \
  bash -c "[ \$(grep -c '^seq up' '$TMP/rede/docker.log') -eq $UPS_ANTES ]"

# e o destrave que NÃO pega morre NOMEADO (ticket #62):
# sob o knob E2E_GTS_STUB_SEM_DESTRAVE=1, o stub ignora o
# campo locked do update_credentials — o provisionamento
# manda destravar, o servidor não aplica, e a afirmação
# por verify_credentials é quem separa "destravada" de
# "seguindo trancada em silêncio": a morte tem que ser
# ERR_PROVISIONAMENTO_DESTRAVE, nunca um provisionamento
# verde com a alice locked (que é o retrato exato da
# rodada viva que o #59 dissecou). Mundo e harness
# frescos: a rede e o estado são outros, pra alice nascer
# do create neste cenário.
mkdir -p "$TMP/rede2" "$TMP/host-tmp3" "$TMP/sem-destrave"
cp -r "$RAIZ/servidores/gotosocial/." "$TMP/sem-destrave/"
printf 'E2E_GTS_SENHA_ALICE=senha-de-teste-da-bancada\n' \
  >"$TMP/sem-destrave/.env"
if E2E_GTS_STUB_REDE="$TMP/rede2" \
  E2E_GTS_STUB_SEM_DESTRAVE=1 \
  TMPDIR="$TMP/host-tmp3" \
  E2E_GTS_DIRETORIO="$TMP/sem-destrave" \
  "$TMP/sem-destrave/provisionar.sh" >"$TMP/sem-destrave.log" 2>&1; then
  printf 'FALHA - destrave que não pega NÃO podia provisionar\n'
  FALHOU=1
elif grep -q 'ERR_PROVISIONAMENTO_DESTRAVE' "$TMP/sem-destrave.log"; then
  printf 'ok - destrave que não pega morre com ERR_PROVISIONAMENTO_DESTRAVE\n'
else
  printf 'FALHA - destrave que não pega morreu sem o erro nomeado:\n'
  cat "$TMP/sem-destrave.log"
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

# e a simulação do Authorized Fetch é a do servidor
# real (ticket #31), provada direto contra o stub da
# API: a busca do ator sem assinatura recebe o 401 real,
# com o corpo dele; a assinatura de uma chave qualquer
# ou com o keyId de outra identidade recebe o mesmo
# 401; e a busca assinada com a chave versionada da
# identidade-sonda recebe o documento, com publicKey —
# é a discriminação que a 6ª rodada exigiu e a sonda
# antiga não tinha como passar
assina_cen() {
  # assina_cen <chave-privada> <keyid>: monta DATA_CEN e
  # SIG_CEN (o cabeçalho Signature inteiro) pra um
  # GET /users/alice, como um par remoto assinaria
  local string
  DATA_CEN=$(date -u '+%a, %d %b %Y %H:%M:%S GMT')
  string="(request-target): get /users/alice
host: probe.local
date: $DATA_CEN"
  SIG_CEN="Signature: keyId=\"$2\",algorithm=\"rsa-sha256\",headers=\"(request-target) host date\",signature=\"$(printf '%s' "$string" | openssl dgst -sha256 -sign "$1" | openssl base64 -A)\""
}
COD=$(chama_stub GET https://probe.local/users/alice \
  -H 'Accept: application/activity+json')
confere "cenário: ator sem assinatura responde 401" \
  test "$COD" = "401"
confere "cenário: o 401 é o do Authorized Fetch real" \
  grep -q "http request wasn't signed or http signature was invalid: (verifier)" \
  "$CORPO_CEN"
openssl genpkey -algorithm RSA -pkeyopt rsa_keygen_bits:2048 \
  -out "$TMP/chave-errada.pem" 2>/dev/null
assina_cen "$TMP/chave-errada.pem" \
  "https://sonda.local/users/sonda#main-key"
COD=$(chama_stub GET https://probe.local/users/alice \
  -H "Date: $DATA_CEN" -H "$SIG_CEN")
confere "cenário: assinatura de chave errada responde 401" \
  test "$COD" = "401"
assina_cen "$RAIZ/servidores/gotosocial/sonda/chaves/sonda.priv.pem" \
  "https://probe.local/users/alice#main-key"
COD=$(chama_stub GET https://probe.local/users/alice \
  -H "Date: $DATA_CEN" -H "$SIG_CEN")
confere "cenário: keyId de outra identidade responde 401" \
  test "$COD" = "401"
assina_cen "$RAIZ/servidores/gotosocial/sonda/chaves/sonda.priv.pem" \
  "https://sonda.local/users/sonda#main-key"
COD=$(chama_stub GET https://probe.local/users/alice \
  -H "Date: $DATA_CEN" -H "$SIG_CEN")
confere "cenário: busca assinada da sonda responde 200" \
  test "$COD" = "200"
confere "cenário: documento do ator tem publicKey" \
  grep -q 'publicKey' "$CORPO_CEN"

# e a simulação do locked é a do servidor real (ticket
# #62), provada direto contra o stub da API: a conta NOVA
# nasce locked=true no verify_credentials (o default
# medido do #59 — o token é semeado, o registro nasce no
# primeiro uso autenticado); o update_credentials com
# locked=false destrava a dona do token e o verify o
# mostra; e o campo volta a true quando mandado — é a
# semântica inteira que o provisionamento consome, sem
# atalho (estes cenários rodam DEPOIS das contagens de
# chamadas: eles também chamam o stub)
printf 'nova@probe.local\n' >"$TMP/rede/tokens/token-nova"
COD=$(chama_stub GET \
  https://probe.local/api/v1/accounts/verify_credentials \
  -H "Authorization: Bearer token-nova")
confere "cenário: conta nova responde 200 no verify" \
  test "$COD" = "200"
confere "cenário: conta nova nasce locked=true (o default medido)" \
  grep -q '"locked": true' "$CORPO_CEN"
COD=$(chama_stub PATCH \
  https://probe.local/api/v1/accounts/update_credentials \
  -H "Authorization: Bearer token-nova" -F "locked=false")
confere "cenário: update_credentials com locked=false responde 200" \
  test "$COD" = "200"
confere "cenário: a resposta do destrave já mostra locked=false" \
  grep -q '"locked": false' "$CORPO_CEN"
COD=$(chama_stub GET \
  https://probe.local/api/v1/accounts/verify_credentials \
  -H "Authorization: Bearer token-nova")
confere "cenário: verify confirma a conta destravada" \
  grep -q '"locked": false' "$CORPO_CEN"
printf 'username=semcampo\ndomain=probe.local\n' \
  >"$TMP/rede/contas/semcampo@probe.local"
printf 'semcampo@probe.local\n' >"$TMP/rede/tokens/token-semcampo"
COD=$(chama_stub GET \
  https://probe.local/api/v1/accounts/verify_credentials \
  -H "Authorization: Bearer token-semcampo")
confere "cenário: registro sem o campo locked responde 200" \
  test "$COD" = "200"
confere "cenário: registro sem o campo vale locked=true (o default do modelo)" \
  grep -q '"locked": true' "$CORPO_CEN"
COD=$(chama_stub PATCH \
  https://probe.local/api/v1/accounts/update_credentials \
  -H "Authorization: Bearer token-nova" -F "locked=true")
confere "cenário: update_credentials com locked=true responde 200" \
  test "$COD" = "200"
COD=$(chama_stub GET \
  https://probe.local/api/v1/accounts/verify_credentials \
  -H "Authorization: Bearer token-nova")
confere "cenário: verify mostra a conta travada de volta" \
  grep -q '"locked": true' "$CORPO_CEN"

if [ "$FALHOU" -eq 0 ]; then
  printf 'TESTE PROVISIONAMENTO GOTOSOCIAL: VERDE\n'
  exit 0
fi
printf 'TESTE PROVISIONAMENTO GOTOSOCIAL: VERMELHO\n'
exit 1
