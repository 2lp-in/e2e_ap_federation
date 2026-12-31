#!/usr/bin/env bash
# Suíte do provisionamento do Lemmy (ticket #130):
# roda servidores/lemmy/provisionar.sh contra os
# stubs de docker e de curl (o mundo é o do stub
# da API do Lemmy), sem docker de verdade — como
# as suítes de provisionamento dos outros
# harnesses. Prova o que o mapa do #126 manda, na
# forma conferida na fonte da tag 0.19.22
# (docs/lemmy.md):
#
#   - a ORDEM estrutural: segredos e a config
#     gerada no host antes do up, o Caddy e a CA
#     antes da composição, o one-off prepara ANTES
#     do up inteiro, o boot afirmado pelo
#     /api/v3/site, o admin pelo LOGIN (a senha do
#     bloco setup da config), as duas chaves do R1
#     corrigidas pelo EditSite e LIDAS DE VOLTA
#     pelo /api/v3/site, a comunidade fixa criada e
#     lida de volta, a bia pelo register com o JWT
#     na resposta, as afirmações públicas dos DOIS
#     atores (a bia Person e a comunidade Group) —
#     e, no contexto conjunto, a colheita ANTES da
#     afirmação e a afirmação pela resolução da
#     alice (o resolve_object, o caminho do
#     driver).
#   - as CORREÇÕES AO MAPA que a fonte impôs: o
#     bloco setup tem SÓ quatro campos (não há
#     open_registration nele) e NÃO há chave de
#     federação na config — federation_enabled e
#     registration_mode são ESTADO DO SITE. A
#     suíte pina as duas leituras de volta com os
#     knobs do stub: o EditSite que responde
#     sucesso sem colar (SITE_TRAVADO) morre
#     ERR_PROVISIONAMENTO_FEDERACAO; o que aplica
#     a federação mas não o modo
#     (REGISTRO_TRAVADO) morre
#     ERR_PROVISIONAMENTO_REGISTRO. Corrigir sem
#     ler de volta é presumir.
#   - a CHAMADA DO SITE NA FORMA MEDIDA (o ticket
#     #136): a edição é o PUT /api/v3/site com o
#     objeto COMPLETO do EditSite projetado do
#     site lido — o stub grava o corpo recebido
#     (editsite-corpo) e a suíte afirma os 44
#     campos do formulário presentes, o name lido
#     (o do bloco setup), as duas chaves aplicadas
#     e valores lidos carregados no corpo (não
#     constantes); e a forma antiga (o POST com o
#     corpo parcial de duas chaves) é exercitada
#     contra o stub e morre no 400 medido ao
#     vivo: missing field `name`, porque a rota
#     do POST é o CreateSite, não a edição.
#   - o MÉTODO DO RESOLVE_OBJECT (o ticket #139):
#     a tabela de rotas da tag registra a rota só
#     como GET, com o {q} lido da query — o POST
#     que a afirmação da federação fazia respondeu
#     HTTP 405 ao vivo (tentativa 3). A suíte pina
#     a superfície nos dois sentidos, direto
#     contra o stub: o POST no resolve_object
#     morre no 405 medido; o GET com o q
#     codificado resolve a alice; e o POST num
#     outro caminho modelado só-GET (a lista de
#     posts) também morre no 405 — a resposta é
#     da classe (caminho modelado, método
#     errado), não desta rota. (Mutação da ph7
#     do #139: a afirmação de volta ao POST
#     morre na corrida feliz, com a morte
#     nomeada pendurada no 405.)
#   - a TERCEIRA CHAVE DO R1 (o ticket #141): o
#     federation_signed_fetch — sem ela, o fetch de
#     resolução do produto sai SEM ASSINATURA e
#     morre no Authorized Fetch da contraparte (o
#     HTTP 401 da tentativa 4 da rodada viva). A
#     fonte da tag decidiu o desfecho: o fetcher da
#     crate pinada assina quando a config carrega o
#     ator de assinatura, o Lemmy o liga na partida
#     com o ATOR DO SITE quando o estado do site o
#     diz, a chave nasce false e NÃO há setter de
#     API nem de config nesta versão (o EditSite
#     nem tem o campo). O provisionamento a grava
#     no estado persistido, no banco da própria
#     composição (o exec do psql), REINICIA o
#     backend (a config de federação nasce na
#     partida) e a LÊ DE VOLTA pelo /api/v3/site.
#     A suíte pina: a ordem no log (o exec do
#     UPDATE antes do restart do backend); o mundo
#     ao fim com a chave true no ESTADO e na
#     PARTIDA; a deriva do knob
#     E2E_LEMMY_STUB_ASSINACAO_TRAVADA (a gravação
#     responde sucesso sem colar) morrendo
#     ERR_PROVISIONAMENTO_FEDERACAO na leitura de
#     volta — no contexto SOLO, onde a afirmação
#     nem roda: a morte é da leitura, não da
#     resolução; a idempotência (a segunda corrida
#     não grava nem reinicia de novo); e as guardas
#     diretas contra o stub: o site NASCE com a
#     chave false (o padrão medido da migração); o
#     campo no corpo do EditSite NÃO a vira (não é
#     campo do formulário — seria ignorado em
#     silêncio no produto); e a resolução do ator
#     remoto sem o fetch assinado vigente morre
#     couldnt_find_object (a forma da tentativa 4),
#     com o estado gravado SEM a partida também
#     morre (quem governa é a partida), e resolve
#     com ele vigente.
#   - a COMUNIDADE RESTRITA morre nomeada: com o
#     knob COMUNIDADE_RESTRITA, ela nasce
#     posting_restricted_to_mods=true e a leitura
#     de volta morre
#     ERR_PROVISIONAMENTO_COMUNIDADE.
#   - os PREFLIGHTS nomeados, todos antes de
#     qualquer contêiner: pino malformado (versão e
#     digests), compose sem o pino do .env, rede
#     divergente no compose, rede da bancada
#     ausente, harness sem o molde e harness
#     copiado sem a âncora da árvore.
#   - o PINO COMO DADO: o compose carrega os pinos
#     literais (a versão e os digests das três
#     imagens — backend, pgautoupgrade e pictrs) e
#     o env.example documenta os mesmos valores.
#   - os TETOS da classe pesada como dado afirmado:
#     backend 1024 MiB/1.0 CPU, Postgres
#     512 MiB/0.5, pictrs 256 MiB/0.25 — a soma
#     (1792 MiB, 1.75 CPU) cabe no envelope pesado
#     (3072 MiB/2 CPU) e NÃO cabe no leve.
#   - o PONTO DE MONTAGEM do volume do banco
#     contra a MAJOR pinada do Postgres (a classe
#     do ticket #118): o pgautoupgrade é 19, e da
#     18 em diante os dados moram em
#     /var/lib/postgresql — o volume cobre esse
#     ponto, nunca o .../data antigo. Pino e ponto
#     leem da MESMA fonte (o compose).
#   - o MODO DOS ARTEFATOS GERADOS (a classe do
#     #120): a config gerada é MONTADA :ro no
#     backend e lida pelo uid 1000 dele — nasce
#     644, e o diretório .config em 755; o que NÃO
#     é montado (o .env do harness, o docker.env e
#     o pictrs.env, lidos pelo compose no host via
#     env_file) segue 600. A assimetria é o
#     desenho.
#   - a GRAVAÇÃO EM VOLUME NOMEADO MONTADO (a
#     classe do #122): o volume do pictrs nasce
#     root:root do daemon e o processo dele é o
#     uid 991:991 da imagem — o serviço prepara
#     declara o chown do volume no mesmo destino,
#     fora do up por profile, E a corrida do
#     prepara consta do log ANTES do up inteiro:
#     declaração sem corrida, ou corrida sem
#     declaração, é vermelho.
#   - as SENHAS: a do banco, a do admin e a chave
#     do pictrs são segredos DA INSTÂNCIA e pousam
#     no .env (600); a senha da BIA não pousa em
#     arquivo nenhum — serve ao register e é
#     descartada; a conta governa pelo JWT, que
#     pousa no .env. A config gerada carrega os
#     marcadores substituídos, sem sobra.
#   - o TOKEN MORTO é a fragilidade nomeada: JWT
#     do .env que não autentica, com a conta já
#     existente, morre ERR_PROVISIONAMENTO_TOKEN
#     (a senha foi descartada por desenho; a saída
#     é derrubar os volumes e provisionar do
#     zero).
#   - a IDEMPOTÊNCIA: a segunda corrida reaproveita
#     segredos e o token, sem register novo e sem
#     reiniciar o par de novo (a presença pula a
#     colheita).
#   - a COLHEITA CONJUNTA ANTES DA AFIRMAÇÃO (o
#     molde do #106): a CA extra é entregue NA
#     FORMA MEDIDA — um harness do GtS de mentira,
#     com a raiz em .bancada/ca-raiz.crt, o compose
#     e o wrapper da sonda despachando pro stub da
#     API do GtS — e a suíte afirma: a raiz do SUT
#     consta do arquivo do par ao fim da corrida, o
#     restart PRECEDE a afirmação, e a segunda
#     corrida não reinicia de novo. O par MUDO (o
#     wrapper nunca devolve 200) morre
#     ERR_PROVISIONAMENTO_CONFIANCA com a raiz JÁ
#     anexada e a afirmação sem rodar; a FORMA NÃO
#     CANÔNICA (a CA extra como arquivo plano)
#     morre o mesmo nomeado, SEM append e SEM
#     restart.
#   - FORA do contexto conjunto, a afirmação não
#     roda e o provisionamento segue verde: SUT
#     sozinho não federa com ninguém.
#   - a CA chega ao processo do backend pelo
#     SSL_CERT_FILE apontando pro bundle conjunto
#     (a loja do sistema, a forma do ecossistema
#     Rust), pinado no compose — o risco R9 do
#     mapa, como dado.
#   - o WRAPPER da sonda em paridade de forma com
#     o dos outros harnesses, e a função
#     garante_modo idêntica à do harness do
#     archelon (a régua do ticket #24 é uma só).
#
# A mutação da ph7 do #136 (manual, sobre o
# servidores/lemmy/provisionar.sh e o stub do
# lemmy): 3/3 mortos — a chamada do site de volta
# ao POST parcial de duas chaves (12 falhas: o
# provisionamento morre ERR_PROVISIONAMENTO_
# FEDERACAO no HTTP 400 medido, missing field
# `name` at line 1 column 54, a assinatura exata
# do vermelho da ph4); um campo fora da projeção
# do corpo de edição (o description removido: 1
# falha — a afirmação de completude nomeia o
# campo que falta); e o stub sem a recusa do POST
# parcial (1 falha — a forma antiga deixa de
# morrer no 400 medido e cai noutro erro: o caso
# negativo é quem morre). Controle verde: esta
# suíte verde e a regressão completa das 25
# suítes verde (o runner com 373 verificações e
# 0 falhas).
#
# A mutação da ph7 do #139 (manual, sobre o
# provisionar.sh, o driver e o stub do lemmy):
# 3/3 mortos — o resolve_ref do driver de volta
# ao POST (1 falha no lemmy-driver: a fronteira
# morre ERR_DRIVER_ALVO com HTTP 405 em vez do
# couldnt_find_object do produto); a afirmação
# da federação de volta ao POST (2 falhas nesta
# suíte: a corrida feliz e a idempotente morrem
# ERR_PROVISIONAMENTO_FEDERACAO no 405 medido —
# a assinatura do vermelho da ph4 e da
# tentativa 3 ao vivo); e o stub sem o
# resolve_object na camada de 405 ao método
# errado (1 falha em cada suíte: a guarda
# direta do POST no resolve_object deixa de
# morrer no 405 medido). Controle verde: esta
# suíte verde, o driver verde e a regressão
# completa das 25 suítes verde.
#
# A mutação da ph7 do #141 (manual, sobre o
# bloco da terceira chave no provisionar.sh):
# 3/3 mortos — a gravação gravando false no
# UPDATE do local_site (a suíte vermelha com a
# terceira chave nomeada: estado ausente e
# partida false, a ordem exec/restart zerada
# e a resolução morta no couldnt_find_object);
# o restart do backend virado no-op (5 falhas:
# a divergência nomeada na forma da
# meia-correção do desenho — estado true,
# partida false — e a resolução sem assinatura
# vigente morta); e a afirmação da leitura de
# volta vacuizada (1 falha, cirúrgica: o caso
# da assinatura travada sai rc=0 em vez de
# morrer ERR_PROVISIONAMENTO_FEDERACAO na
# leitura). Controle verde: esta suíte verde
# na árvore restaurada.
#
# Uso: tests/provisionar-lemmy.sh (exit 0 = ok).
set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
PROV=$RAIZ/servidores/lemmy/provisionar.sh
COMPOSE=$RAIZ/servidores/lemmy/compose.yaml
ENV_EX=$RAIZ/servidores/lemmy/env.example
MOLDE=$RAIZ/servidores/lemmy/config.hjson.molde
STUB_DOCKER=$RAIZ/tests/stubs/docker.sh
STUB_CURL=$RAIZ/tests/stubs/lemmy-curl.sh

FALHAS=0
ok() { printf 'ok %s\n' "$1"; }
falha() {
  printf 'FALHA %s\n' "$1" >&2
  FALHAS=$((FALHAS + 1))
}

DIGEST_LEM=313babf09eff312200e5e21db77a80e090adacb9a34cbb478b53fff558f95716
DIGEST_PG=830a3a68b44ea68ed62cf4410a1dfee3f52e24367e57ca5cfe089a0dcfe5e3bf
DIGEST_PICTRS=6c64d7d282b67931716861b92bce48392791b57b571f5b7bbe132a10b4f0c39e

TMP=$(mktemp -d "${TMPDIR:-/tmp}/e2e-prov-lemmy.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/mk"
ln -s "$STUB_DOCKER" "$TMP/bin/docker"
ln -s "$STUB_CURL" "$TMP/bin/curl"
# a CA extra da fiação conjunta como arquivo plano
# solto: é a forma que esconde o elo da colheita
# (dela não se deriva harness nenhum do par). Fica
# como o mundo da deriva de forma, abaixo.
{
  printf -- '-----BEGIN CERTIFICATE-----\n'
  printf 'CAEXTRA\n'
  printf -- '-----END CERTIFICATE-----\n'
} >"$TMP/ca-extra.crt"

# o harness do par (o GoToSocial) de mentira, na
# forma canônica que o runner entrega (o molde do
# #106): a CA extra É o arquivo de confiança do
# daemon, na posição dele — <harness>/.bancada/
# ca-raiz.crt —, com o compose e o wrapper da sonda
# ao lado. O wrapper de mentira tem o contrato do
# real despachando pro stub da API do GoToSocial.
GTS_FALSO=$TMP/gts
mkdir -p "$GTS_FALSO/.bancada"
{
  printf -- '-----BEGIN CERTIFICATE-----\n'
  printf 'raiz-de-ca-de-mentira-da-bancada-gts\n'
  printf -- '-----END CERTIFICATE-----\n'
} >"$GTS_FALSO/.bancada/ca-raiz.crt"
printf '# compose de mentira do harness do par (o stub do docker só registra a invocação)\nname: bancada-gotosocial\n' \
  >"$GTS_FALSO/compose.yaml"
cat >"$GTS_FALSO/.bancada/curl-bancada.sh" <<EOF
#!/usr/bin/env bash
exec bash "$RAIZ/tests/stubs/gotosocial-curl.sh" --cacert /ca/ca-raiz.crt "\$@"
EOF
chmod +x "$GTS_FALSO/.bancada/curl-bancada.sh"
CA_EXTRA_T=$GTS_FALSO/.bancada/ca-raiz.crt

# o par MUDO: a mesma forma canônica, mas o wrapper
# da sonda nunca devolve 200 (o daemon não volta do
# restart) — a colheita tem que morrer nomeada com
# a raiz já anexada
GTS_MUDO=$TMP/gts-mudo
mkdir -p "$GTS_MUDO/.bancada"
{
  printf -- '-----BEGIN CERTIFICATE-----\n'
  printf 'raiz-de-ca-de-mentira-da-bancada-gts\n'
  printf -- '-----END CERTIFICATE-----\n'
} >"$GTS_MUDO/.bancada/ca-raiz.crt"
printf '# compose de mentira do harness do par mudo\nname: bancada-gotosocial\n' \
  >"$GTS_MUDO/compose.yaml"
cat >"$GTS_MUDO/.bancada/curl-bancada.sh" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
chmod +x "$GTS_MUDO/.bancada/curl-bancada.sh"
CA_EXTRA_MUDO=$GTS_MUDO/.bancada/ca-raiz.crt

novo_mundo() {
  # novo_mundo <nome>: uma rede fresca (a marca do
  # dono + a conta da alice, que é do mundo do GtS)
  # e uma cópia fresca do harness com o .env de
  # pinos — imprime "<rede> <harness>"
  local nome=$1 rede harness
  rede=$TMP/$nome-rede
  harness=$TMP/$nome-harness
  mkdir -p "$rede/contas" "$rede/tokens" "$harness"
  touch "$rede/rede-bancada"
  printf 'alice@probe.local\n' >"$rede/tokens/token-alice"
  printf 'username=alice\ndomain=probe.local\nlocked=false\n' \
    >"$rede/contas/alice@probe.local"
  cp -r "$RAIZ/servidores/lemmy/." "$harness/"
  {
    printf 'E2E_LEMMY_VERSAO=0.19.22\n'
    printf 'E2E_LEMMY_DIGEST=%s\n' "$DIGEST_LEM"
    printf 'E2E_LEMMY_DIGEST_POSTGRES=%s\n' "$DIGEST_PG"
    printf 'E2E_LEMMY_DIGEST_PICTRS=%s\n' "$DIGEST_PICTRS"
    printf 'E2E_LEMMY_TOKEN=\n'
  } >"$harness/.env"
  printf '%s %s\n' "$rede" "$harness"
}

roda_prov() {
  # roda_prov <rede> <harness> [env extra...]: o
  # provisionamento sobre a cópia, com os stubs no
  # PATH e o mundo do stub da API na cópia
  local rede=$1 harness=$2
  shift 2
  env PATH="$TMP/bin:$PATH" \
    TMPDIR="$TMP/mk" \
    E2E_LEMMY_DIRETORIO="$harness" \
    E2E_LEMMY_STUB_DIR="$harness" \
    E2E_LEMMY_STUB_CURL="$STUB_CURL" \
    E2E_LEMMY_STUB_REDE="$rede" \
    E2E_LEMMY_DRIVER="$RAIZ/drivers/lemmy/driver.sh" \
    E2E_GTS_STUB_REDE="$rede" \
    E2E_RUN_ID="prov-lemmy-$rede" \
    E2E_ESPERA_INTERVALO=0.2 \
    E2E_TIMEOUT_BOOT=30 E2E_TIMEOUT_PROPAGACAO=30 \
    "$@" bash "$PROV"
}

linha() {
  # linha <arquivo> <padrão> [n]: a linha da
  # n-ésima ocorrência do padrão (0 se nenhuma)
  local n=${3:-1}
  grep -n "$2" "$1" 2>/dev/null \
    | sed -n "${n}p" | cut -d: -f1 | grep . || printf '0'
}

modo() { stat -c %a "$1" 2>/dev/null || printf 'ausente'; }

# ================================================================
# O pino como dado, os tetos, o ponto do banco, o
# prepara declarado — tudo no compose versionado
# ================================================================

if grep -qF "dessalines/lemmy:0.19.22@sha256:$DIGEST_LEM" "$COMPOSE" \
  && grep -qF "pgautoupgrade/pgautoupgrade:19-alpine@sha256:$DIGEST_PG" "$COMPOSE" \
  && grep -qF "asonix/pictrs:0.5.25@sha256:$DIGEST_PICTRS" "$COMPOSE"; then
  ok "o compose carrega os três pinos literais (backend, pgautoupgrade, pictrs)"
else
  falha "o compose não carrega os pinos literais esperados"
fi
if grep -qF "E2E_LEMMY_DIGEST=$DIGEST_LEM" "$ENV_EX" \
  && grep -qF "E2E_LEMMY_DIGEST_POSTGRES=$DIGEST_PG" "$ENV_EX" \
  && grep -qF "E2E_LEMMY_DIGEST_PICTRS=$DIGEST_PICTRS" "$ENV_EX" \
  && grep -qF "E2E_LEMMY_VERSAO=0.19.22" "$ENV_EX"; then
  ok "o env.example documenta os mesmos pinos"
else
  falha "o env.example diverge dos pinos do compose"
fi

# os tetos por serviço, lidos do compose (a soma é
# a afirmação da classe)
servico_campo() {
  # servico_campo <serviço> <campo>: o valor do
  # campo dentro do bloco do serviço no compose
  awk -v svc="  $1:" -v campo="$2" '
    $0 == svc { dentro = 1; next }
    /^  [a-z]/ && dentro { dentro = 0 }
    dentro && $0 ~ campo {
      v = $0
      sub(".*" campo "[[:space:]]*", "", v)
      gsub(/[" m]/, "", v)
      print v
      exit
    }' "$COMPOSE"
}
MEM_LEM=$(servico_campo lemmy 'mem_limit:')
CPU_LEM=$(servico_campo lemmy 'cpus:')
MEM_DB=$(servico_campo db 'mem_limit:')
CPU_DB=$(servico_campo db 'cpus:')
MEM_PIC=$(servico_campo pictrs 'mem_limit:')
CPU_PIC=$(servico_campo pictrs 'cpus:')
MEM_SOMA=$((${MEM_LEM:-0} + ${MEM_DB:-0} + ${MEM_PIC:-0}))
CPU_SOMA=$(awk -v a="${CPU_LEM:-0}" -v b="${CPU_DB:-0}" \
  -v c="${CPU_PIC:-0}" 'BEGIN { printf "%.2f", a + b + c }')
if [ "$MEM_LEM" = "1024" ] && [ "$MEM_DB" = "512" ] \
  && [ "$MEM_PIC" = "256" ] && [ "$MEM_SOMA" = "1792" ] \
  && [ "$MEM_SOMA" -le 3072 ] && [ "$MEM_SOMA" -gt 1024 ]; then
  ok "tetos de memória: 1024+512+256 = 1792 MiB (cabe no pesado, não no leve)"
else
  falha "tetos de memória: lemmy=$MEM_LEM db=$MEM_DB pictrs=$MEM_PIC soma=$MEM_SOMA"
fi
if [ "$CPU_LEM" = "1.0" ] && [ "$CPU_DB" = "0.5" ] \
  && [ "$CPU_PIC" = "0.25" ] && [ "$CPU_SOMA" = "1.75" ]; then
  ok "tetos de CPU: 1.0+0.5+0.25 = 1.75 (dentro das 2 do envelope pesado)"
else
  falha "tetos de CPU: lemmy=$CPU_LEM db=$CPU_DB pictrs=$CPU_PIC soma=$CPU_SOMA"
fi

# o ponto do volume do banco lê da major do
# próprio compose (a guarda do #118)
MAJOR_PG=$(sed -n 's/.*pgautoupgrade:\([0-9]*\)-alpine.*/\1/p' \
  "$COMPOSE" | head -n 1)
if [ "$MAJOR_PG" -ge 18 ] 2>/dev/null; then
  PONTO_ESPERADO=/var/lib/postgresql
else
  PONTO_ESPERADO=/var/lib/postgresql/data
fi
if grep -qF "dados-banco:$PONTO_ESPERADO" "$COMPOSE" \
  && ! grep -qF "dados-banco:/var/lib/postgresql/data" "$COMPOSE"; then
  ok "o volume do banco cobre $PONTO_ESPERADO (a major $MAJOR_PG do próprio compose)"
else
  falha "o ponto do volume do banco diverge da major $MAJOR_PG (esperado $PONTO_ESPERADO)"
fi

# o prepara declarado (a guarda do #122, o lado da
# declaração): o serviço existe, fora do up por
# profile, montando o volume do pictrs no mesmo
# destino com o chown pro uid do processo
if grep -q '^  prepara:' "$COMPOSE" \
  && grep -q 'arquivos-pictrs:/mnt' "$COMPOSE" \
  && grep -q 'chown.*991:991' "$COMPOSE" \
  && grep -q 'SSL_CERT_FILE: /ca/ca-bundle.crt' "$COMPOSE"; then
  ok "o prepara está declarado (volume do pictrs, chown 991:991) e o SSL_CERT_FILE aponta pro bundle"
else
  falha "o prepara ou o SSL_CERT_FILE não estão declarados no compose"
fi

# ================================================================
# A corrida feliz (contexto conjunto) e a ordem
# ================================================================

read -r REDE HARNESS <<<"$(novo_mundo feliz)"
OUT=$(roda_prov "$REDE" "$HARNESS" \
  E2E_BANCADA_CA_EXTRA="$CA_EXTRA_T" \
  2>"$TMP/prov.err") && RC=0 || RC=$?
if [ "$RC" -eq 0 ] \
  && printf '%s' "$OUT" | grep -q 'PROVISIONAMENTO LEMMY: VERDE' \
  && printf '%s' "$OUT" \
  | grep -q 'federação de saída afirmada'; then
  ok "provisionamento verde sobre os stubs, com a federação afirmada pela resolução da alice"
else
  falha "provisionamento (rc=$RC): $OUT / $(cat "$TMP/prov.err")"
fi

LOG=$REDE/docker.log
N_PREPARA=$(linha "$LOG" '^seq run prepara$')
N_UP_CADDY=$(linha "$LOG" '^seq up$' 1)
N_UP_TUDO=$(linha "$LOG" '^seq up$' 2)
if [ "$N_PREPARA" -gt 0 ] && [ "$N_UP_CADDY" -gt 0 ] \
  && [ "$N_PREPARA" -gt "$N_UP_CADDY" ] \
  && [ "$N_UP_TUDO" -gt "$N_PREPARA" ]; then
  ok "a ordem no log: o Caddy sobe, o prepara roda, e só então a composição inteira"
else
  falha "a ordem no log: caddy=$N_UP_CADDY prepara=$N_PREPARA up=$N_UP_TUDO"
fi

# a config gerada: sem marcador, com os segredos
# substituídos, nos modos da régua assimétrica
CFG=$HARNESS/.config/config.hjson
DB_SENHA_ENV=$(sed -n 's/^E2E_LEMMY_DB_SENHA=//p' "$HARNESS/.env")
if [ -f "$CFG" ] && ! grep -q '__' "$CFG" \
  && grep -qF "$DB_SENHA_ENV" "$CFG" \
  && grep -q 'admin_username' "$CFG"; then
  ok "a config gerada carrega os segredos substituídos, sem marcador sobrando"
else
  falha "a config gerada diverge (marcador, segredo ou setup ausente)"
fi
if [ "$(modo "$CFG")" = "644" ] \
  && [ "$(modo "$HARNESS/.config")" = "755" ] \
  && [ "$(modo "$HARNESS/.env")" = "600" ] \
  && [ "$(modo "$HARNESS/.config/docker.env")" = "600" ] \
  && [ "$(modo "$HARNESS/.config/pictrs.env")" = "600" ]; then
  ok "os modos assimétricos do #120: config montada 644/.config 755; .env, docker.env e pictrs.env 600"
else
  falha "os modos: config=$(modo "$CFG") .config=$(modo "$HARNESS/.config") .env=$(modo "$HARNESS/.env") docker.env=$(modo "$HARNESS/.config/docker.env") pictrs.env=$(modo "$HARNESS/.config/pictrs.env")"
fi

# o .env final: os segredos da instância e o JWT
# da bia; a senha dela, em arquivo nenhum
if [ -n "$(sed -n 's/^E2E_LEMMY_TOKEN=//p' "$HARNESS/.env")" ] \
  && [ -n "$(sed -n 's/^E2E_LEMMY_ADMIN_SENHA=//p' "$HARNESS/.env")" ] \
  && [ -n "$(sed -n 's/^E2E_LEMMY_PICTRS_CHAVE=//p' "$HARNESS/.env")" ] \
  && ! grep -qE 'BIA_SENHA|SENHA_BIA' "$HARNESS/.env" \
  && ! grep -rqE 'BIA_SENHA|SENHA_BIA' "$HARNESS/.config"; then
  ok "o .env guarda os segredos da instância e o JWT da bia; a senha dela não pousou em arquivo nenhum"
else
  falha "o .env final diverge (token, segredos da instância ou a senha da bia vazou)"
fi

# o mundo do stub ao fim da corrida feliz: o site
# corrigido e LIDO, a comunidade aberta, a bia
# existente
if grep -q '^federation_enabled=true$' "$HARNESS/site" \
  && grep -q '^registration_mode=Open$' "$HARNESS/site" \
  && grep -q '^posting_restricted_to_mods=false$' "$HARNESS/comunidade" \
  && [ -f "$HARNESS/contas/bia@tested.local" ]; then
  ok "o mundo ao fim: federação ligada, registro aberto, comunidade aberta, a bia existe"
else
  falha "o mundo ao fim da corrida feliz diverge"
fi

# a terceira chave do R1 ao fim da corrida feliz
# (o ticket #141): gravada no ESTADO e vigente na
# PARTIDA — sem a partida, o estado sozinho não
# assina nada
if grep -q '^federation_signed_fetch=true$' "$HARNESS/site" \
  && grep -q '^federation_signed_fetch=true$' "$HARNESS/site-boot"; then
  ok "a terceira chave do R1: federation_signed_fetch=true no estado e na partida (o fetch de resolução sai assinado)"
else
  falha "a terceira chave do R1 diverge (estado: $(grep '^federation_signed_fetch=' "$HARNESS/site" 2>/dev/null || printf 'ausente'); partida: $(cat "$HARNESS/site-boot" 2>/dev/null || printf 'ausente'))"
fi

# a ordem da terceira chave no log do docker: o
# UPDATE no banco ANTES do restart do backend (a
# partida que lê o estado novo é a do restart)
N_EXEC_SQL=$(linha "$LOG" '^seq exec db psql')
N_RESTART_LEM=$(linha "$LOG" '^seq restart lemmy$')
if [ "$N_EXEC_SQL" -gt 0 ] \
  && [ "$N_RESTART_LEM" -gt "$N_EXEC_SQL" ]; then
  ok "a ordem da terceira chave: o exec do UPDATE no banco precede o restart do backend"
else
  falha "a ordem da terceira chave: exec=$N_EXEC_SQL restart=$N_RESTART_LEM"
fi

# o corpo do EditSite que o stub recebeu: o objeto
# COMPLETO do formulário (os 44 campos da struct
# da tag), projetado do site lido — o name é o do
# bloco setup, as duas chaves do R1 vão aplicadas
# por cima e os valores lidos viajam no corpo
# (a guarda do #136: corpo parcial é a forma que
# a rodada viva mediu morrendo)
CAMPOS_EDITSITE="name sidebar description icon banner enable_downvotes enable_nsfw community_creation_admin_only require_email_verification application_question private_instance default_theme default_post_listing_type default_sort_type legal_information application_email_admins hide_modlog_mod_names discussion_languages slur_filter_regex actor_name_max_length rate_limit_message rate_limit_message_per_second rate_limit_post rate_limit_post_per_second rate_limit_register rate_limit_register_per_second rate_limit_image rate_limit_image_per_second rate_limit_comment rate_limit_comment_per_second rate_limit_search rate_limit_search_per_second federation_enabled federation_debug captcha_enabled captcha_difficulty allowed_instances blocked_instances blocked_urls taglines registration_mode reports_email_admins content_warning default_post_listing_mode"
CORPO_EDIT=$HARNESS/editsite-corpo
NOME_SETUP=$(sed -n 's/.*site_name:[[:space:]]*"\([^"]*\)".*/\1/p' \
  "$MOLDE" | head -n 1)
FALTAM=""
if [ -f "$CORPO_EDIT" ]; then
  for c in $CAMPOS_EDITSITE; do
    jq -e --arg c "$c" 'has($c)' "$CORPO_EDIT" >/dev/null 2>&1 \
      || FALTAM="$FALTAM $c"
  done
fi
if [ -f "$CORPO_EDIT" ] && [ -z "$FALTAM" ] \
  && [ "$(jq -r '.name' "$CORPO_EDIT")" = "$NOME_SETUP" ] \
  && [ "$(jq -r '.federation_enabled' "$CORPO_EDIT")" = "true" ] \
  && [ "$(jq -r '.registration_mode' "$CORPO_EDIT")" = "Open" ] \
  && [ "$(jq -r '.actor_name_max_length' "$CORPO_EDIT")" = "20" ] \
  && [ "$(jq -r '.captcha_difficulty' "$CORPO_EDIT")" = "medium" ] \
  && [ "$(jq -r '.rate_limit_message' "$CORPO_EDIT")" = "999" ] \
  && [ "$(jq -r '.default_theme' "$CORPO_EDIT")" = "browser" ]; then
  ok "o EditSite carregou o objeto completo projetado do site lido (44 campos, o name do setup, as duas chaves e os valores lidos)"
else
  falha "o corpo do EditSite diverge (faltam:${FALTAM:-nenhum}): $(cat "$CORPO_EDIT" 2>/dev/null)"
fi

# a forma antiga: o POST com o corpo parcial de
# duas chaves, exercitado direto contra o stub —
# morre no 400 medido ao vivo, porque a rota do
# POST é o CreateSite e o name é obrigatório nela
RESP=$(env E2E_GTS_STUB_REDE="$REDE" \
  E2E_LEMMY_STUB_DIR="$HARNESS" \
  bash "$STUB_CURL" -sS -X POST \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $(cat "$HARNESS/tokens/token-lemmy-raiz")" \
  --data '{"federation_enabled":true,"registration_mode":"Open"}' \
  -w '|HTTP:%{http_code}' 'https://tested.local/api/v3/site')
if printf '%s' "$RESP" | grep -q '|HTTP:400$' \
  && printf '%s' "$RESP" | grep -q 'missing field `name`'; then
  ok "a forma antiga (POST parcial) morre no 400 medido: missing field \`name\` (a rota do POST é o CreateSite)"
else
  falha "a forma antiga não morreu como o medido: $RESP"
fi

# o método do resolve_object (o ticket #139): a
# tabela de rotas da tag registra a rota só como
# GET, com o {q} lido da query — exercitado
# direto contra o stub, nos dois sentidos
RESP=$(env E2E_GTS_STUB_REDE="$REDE" \
  E2E_LEMMY_STUB_DIR="$HARNESS" \
  bash "$STUB_CURL" -sS -X POST \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $(cat "$HARNESS/tokens/token-lemmy-raiz")" \
  --data '{"q":"https://probe.local/users/alice"}' \
  -w '|HTTP:%{http_code}' \
  'https://tested.local/api/v3/resolve_object')
if printf '%s' "$RESP" | grep -q '|HTTP:405$'; then
  ok "o POST no resolve_object morre no 405 medido ao vivo (a rota é só GET na tabela da tag)"
else
  falha "o POST no resolve_object não morreu no 405 medido: $RESP"
fi
RESP=$(env E2E_GTS_STUB_REDE="$REDE" \
  E2E_LEMMY_STUB_DIR="$HARNESS" \
  bash "$STUB_CURL" -sS -X GET \
  -H "Authorization: Bearer $(cat "$HARNESS/tokens/token-lemmy-raiz")" \
  -w '|HTTP:%{http_code}' \
  'https://tested.local/api/v3/resolve_object?q=https%3A%2F%2Fprobe.local%2Fusers%2Falice')
if printf '%s' "$RESP" | grep -q '|HTTP:200$' \
  && printf '%s' "$RESP" | grep -q '"person"'; then
  ok "o GET no resolve_object, com o q codificado na query, resolve a alice (a forma da tabela de rotas)"
else
  falha "o GET no resolve_object não resolveu a alice: $RESP"
fi
# e o 405 é da CLASSE, não desta rota: caminho
# modelado só-GET com o método errado
RESP=$(env E2E_GTS_STUB_REDE="$REDE" \
  E2E_LEMMY_STUB_DIR="$HARNESS" \
  bash "$STUB_CURL" -sS -X POST \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer $(cat "$HARNESS/tokens/token-lemmy-raiz")" \
  --data '{}' \
  -w '|HTTP:%{http_code}' \
  'https://tested.local/api/v3/post/list')
if printf '%s' "$RESP" | grep -q '|HTTP:405$'; then
  ok "o método errado noutro caminho modelado (POST na lista de posts) também morre no 405: a guarda é da classe"
else
  falha "o POST na lista de posts não morreu no 405: $RESP"
fi

# a terceira chave do R1 (o ticket #141), direto
# contra o stub, num mundo fresco com o admin
# plantado: o nascimento da chave, o campo que não
# é do formulário e o portão da resolução do ator
# remoto
read -r REDE_D HARNESS_D <<<"$(novo_mundo direta)"
mkdir -p "$HARNESS_D/contas" "$HARNESS_D/tokens"
printf 'username=raiz\ndomain=tested.local\nlocked=false\npapel=admin\n' \
  >"$HARNESS_D/contas/raiz@tested.local"
printf 'raiz@tested.local\n' >"$HARNESS_D/tokens/token-raiz"
RESP=$(env E2E_GTS_STUB_REDE="$REDE_D" \
  E2E_LEMMY_STUB_DIR="$HARNESS_D" \
  bash "$STUB_CURL" -sS \
  -w '|HTTP:%{http_code}' 'https://tested.local/api/v3/site')
if printf '%s' "$RESP" | grep -q '|HTTP:200$' \
  && printf '%s' "$RESP" \
  | grep -q '"federation_signed_fetch": false'; then
  ok "o site nasce com federation_signed_fetch=false (o padrão medido da tag: a migração apub-signed-fetch)"
else
  falha "o site não nasceu com a terceira chave desligada: $RESP"
fi
# o campo no corpo do EditSite NÃO vira a chave:
# não é campo do formulário (a struct da tag não o
# tem) — no produto ele seria ignorado em silêncio
RESP=$(env E2E_GTS_STUB_REDE="$REDE_D" \
  E2E_LEMMY_STUB_DIR="$HARNESS_D" \
  bash "$STUB_CURL" -sS -X PUT \
  -H 'Content-Type: application/json' \
  -H 'Authorization: Bearer token-raiz' \
  --data '{"name":"Bancada Lemmy","federation_signed_fetch":true}' \
  -w '|HTTP:%{http_code}' 'https://tested.local/api/v3/site')
RESP2=$(env E2E_GTS_STUB_REDE="$REDE_D" \
  E2E_LEMMY_STUB_DIR="$HARNESS_D" \
  bash "$STUB_CURL" -sS \
  -w '|HTTP:%{http_code}' 'https://tested.local/api/v3/site')
if printf '%s' "$RESP" | grep -q '|HTTP:200$' \
  && printf '%s' "$RESP2" \
  | grep -q '"federation_signed_fetch": false' \
  && ! grep -q '^federation_signed_fetch=true$' \
    "$HARNESS_D/site" 2>/dev/null; then
  ok "o federation_signed_fetch no corpo do EditSite não vira a chave (não é campo do formulário: seria ignorado em silêncio no produto)"
else
  falha "o campo no corpo do EditSite mexeu na terceira chave: PUT=$RESP GET=$RESP2"
fi
# a resolução do ator remoto sem o fetch assinado
# vigente: morre couldnt_find_object — a forma da
# tentativa 4 (o 401 da contraparte, parseado como
# objeto pelo produto, vira este erro nomeado)
RESP=$(env E2E_GTS_STUB_REDE="$REDE_D" \
  E2E_LEMMY_STUB_DIR="$HARNESS_D" \
  bash "$STUB_CURL" -sS -X GET \
  -H 'Authorization: Bearer token-raiz' \
  -w '|HTTP:%{http_code}' \
  'https://tested.local/api/v3/resolve_object?q=https%3A%2F%2Fprobe.local%2Fusers%2Falice')
if printf '%s' "$RESP" | grep -q '|HTTP:404$' \
  && printf '%s' "$RESP" | grep -q 'couldnt_find_object'; then
  ok "sem o fetch assinado vigente, a resolução da alice morre couldnt_find_object (a forma da tentativa 4)"
else
  falha "a resolução sem o fetch assinado não morreu como a tentativa 4: $RESP"
fi
# o estado gravado SEM a partida não basta: quem
# governa o fetch é a leitura da partida
printf 'federation_signed_fetch=true\n' >>"$HARNESS_D/site"
RESP=$(env E2E_GTS_STUB_REDE="$REDE_D" \
  E2E_LEMMY_STUB_DIR="$HARNESS_D" \
  bash "$STUB_CURL" -sS -X GET \
  -H 'Authorization: Bearer token-raiz' \
  -w '|HTTP:%{http_code}' \
  'https://tested.local/api/v3/resolve_object?q=https%3A%2F%2Fprobe.local%2Fusers%2Falice')
if printf '%s' "$RESP" | grep -q '|HTTP:404$' \
  && printf '%s' "$RESP" | grep -q 'couldnt_find_object'; then
  ok "a chave gravada sem o restart não assina: a resolução segue morrendo (quem governa é a partida)"
else
  falha "a chave gravada sem restart resolveu — o portão leu o estado, não a partida: $RESP"
fi
# com a partida vigente, a resolução atravessa
printf 'federation_signed_fetch=true\n' >"$HARNESS_D/site-boot"
RESP=$(env E2E_GTS_STUB_REDE="$REDE_D" \
  E2E_LEMMY_STUB_DIR="$HARNESS_D" \
  bash "$STUB_CURL" -sS -X GET \
  -H 'Authorization: Bearer token-raiz' \
  -w '|HTTP:%{http_code}' \
  'https://tested.local/api/v3/resolve_object?q=https%3A%2F%2Fprobe.local%2Fusers%2Falice')
if printf '%s' "$RESP" | grep -q '|HTTP:200$' \
  && printf '%s' "$RESP" | grep -q '"person"'; then
  ok "com o fetch assinado vigente na partida, a resolução da alice atravessa"
else
  falha "a resolução com o fetch assinado vigente não atravessou: $RESP"
fi

# a colheita: a raiz deste harness consta da loja
# do par, e o restart consta do log
LINHA2_RAIZ=$(sed -n '2p' "$HARNESS/.bancada/ca-raiz.crt")
if grep -qF "$LINHA2_RAIZ" "$CA_EXTRA_T" \
  && grep -q '^seq restart gotosocial$' "$LOG"; then
  ok "a colheita entregou a raiz ao par e reiniciou o daemon dele"
else
  falha "a colheita não entregou (raiz no par ou restart no log)"
fi

# o wrapper da sonda, na forma dos outros harnesses
WRAP=$HARNESS/.bancada/curl-bancada.sh
if [ -x "$WRAP" ] \
  && grep -q -- '--profile sonda' "$WRAP" \
  && grep -q 'run --rm -T --no-deps' "$WRAP" \
  && grep -q 'ca-bundle.crt' "$WRAP"; then
  ok "o wrapper da sonda gerado tem a forma canônica (--profile sonda, -T, --no-deps, o bundle)"
else
  falha "o wrapper da sonda diverge da forma canônica"
fi

# ================================================================
# A idempotência: a segunda corrida
# ================================================================

TOKEN_ANTES=$(sed -n 's/^E2E_LEMMY_TOKEN=//p' "$HARNESS/.env")
OUT2=$(roda_prov "$REDE" "$HARNESS" \
  E2E_BANCADA_CA_EXTRA="$CA_EXTRA_T" \
  2>"$TMP/prov2.err") && RC=0 || RC=$?
N_RESTARTS=$(grep -c '^seq restart gotosocial$' "$LOG")
if [ "$RC" -eq 0 ] \
  && printf '%s' "$OUT2" | grep -q 'PROVISIONAMENTO LEMMY: VERDE' \
  && [ "$(sed -n 's/^E2E_LEMMY_TOKEN=//p' "$HARNESS/.env")" \
    = "$TOKEN_ANTES" ] \
  && [ "$N_RESTARTS" = "1" ]; then
  ok "a segunda corrida é idempotente: token reaproveitado, o par sem segundo restart"
else
  falha "a segunda corrida (rc=$RC, restarts=$N_RESTARTS): $OUT2 / $(cat "$TMP/prov2.err")"
fi
# a idempotência da terceira chave (o ticket
# #141): a chave já lida true não se grava nem
# reinicia de novo — os contadores do log ficam
# em um
N_EXEC_SQL2=$(grep -c '^seq exec db psql' "$LOG")
N_RESTART_LEM2=$(grep -c '^seq restart lemmy$' "$LOG")
if [ "$N_EXEC_SQL2" = "1" ] \
  && [ "$N_RESTART_LEM2" = "1" ]; then
  ok "a terceira chave é idempotente: um UPDATE e um restart do backend nas duas corridas"
else
  falha "a terceira chave na segunda corrida: exec=$N_EXEC_SQL2 restart=$N_RESTART_LEM2 (esperado 1/1)"
fi

# ================================================================
# Fora do conjunto: verde, sem afirmação
# ================================================================

read -r REDE_S HARNESS_S <<<"$(novo_mundo solo)"
OUT=$(roda_prov "$REDE_S" "$HARNESS_S" \
  2>"$TMP/prov-solo.err") && RC=0 || RC=$?
if [ "$RC" -eq 0 ] \
  && printf '%s' "$OUT" | grep -q 'PROVISIONAMENTO LEMMY: VERDE' \
  && ! printf '%s' "$OUT" \
  | grep -q 'federação de saída afirmada'; then
  ok "fora do conjunto: verde, e a afirmação não roda (SUT sozinho não federa)"
else
  falha "fora do conjunto (rc=$RC): $OUT / $(cat "$TMP/prov-solo.err")"
fi

# ================================================================
# As guardas de leitura de volta (os knobs do stub)
# ================================================================

espera_morte() {
  # espera_morte <rotulo> <nome-do-erro> <env...>
  local rotulo=$1 nome_erro=$2
  shift 2
  local rede harness out rc
  read -r rede harness <<<"$(novo_mundo "$rotulo")"
  out=$(roda_prov "$rede" "$harness" "$@" \
    2>&1 >/dev/null) && rc=0 || rc=$?
  if [ "$rc" -eq 2 ] \
    && printf '%s' "$out" | grep -q "^$nome_erro"; then
    ok "$rotulo: morre $nome_erro nomeado"
  else
    falha "$rotulo: rc=$rc, stderr: $out"
  fi
}

espera_morte travado-federacao ERR_PROVISIONAMENTO_FEDERACAO \
  E2E_LEMMY_STUB_SITE_TRAVADO=1
espera_morte travado-registro ERR_PROVISIONAMENTO_REGISTRO \
  E2E_LEMMY_STUB_REGISTRO_TRAVADO=1
espera_morte comunidade-restrita ERR_PROVISIONAMENTO_COMUNIDADE \
  E2E_LEMMY_STUB_COMUNIDADE_RESTRITA=1

# a terceira chave travada (o ticket #141): a
# gravação no banco responde sucesso SEM colar
# (o knob do stub do docker) — a leitura de volta
# é quem pega. No contexto SOLO de propósito: a
# afirmação da federação nem roda, então a morte
# é da LEITURA da terceira chave, não da
# resolução — sem disfarce possível
read -r REDE_T HARNESS_T <<<"$(novo_mundo travada-assinatura)"
OUT=$(roda_prov "$REDE_T" "$HARNESS_T" \
  E2E_LEMMY_STUB_ASSINACAO_TRAVADA=1 \
  2>&1 >/dev/null) && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && printf '%s' "$OUT" \
  | grep -q '^ERR_PROVISIONAMENTO_FEDERACAO'; then
  ok "a assinatura travada: a gravação que não cola morre ERR_PROVISIONAMENTO_FEDERACAO na leitura de volta (contexto solo: a morte é da leitura)"
else
  falha "a assinatura travada: rc=$RC, stderr: $OUT"
fi

# o token morto: a fragilidade nomeada, sobre o
# mundo feliz (a conta já existe, o JWT não
# autentica, a senha foi descartada)
sed -i 's/^E2E_LEMMY_TOKEN=.*/E2E_LEMMY_TOKEN=token-morto/' \
  "$HARNESS/.env"
OUT=$(roda_prov "$REDE" "$HARNESS" \
  2>&1 >/dev/null) && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && printf '%s' "$OUT" \
  | grep -q '^ERR_PROVISIONAMENTO_TOKEN'; then
  ok "o token morto: ERR_PROVISIONAMENTO_TOKEN nomeado (sem improviso)"
else
  falha "o token morto: rc=$RC, stderr: $OUT"
fi

# ================================================================
# A colheita que falha: o par mudo e a forma errada
# ================================================================

read -r REDE_M HARNESS_M <<<"$(novo_mundo mudo)"
OUT=$(roda_prov "$REDE_M" "$HARNESS_M" \
  E2E_BANCADA_CA_EXTRA="$CA_EXTRA_MUDO" \
  E2E_TIMEOUT_BOOT=3 \
  2>&1 >/dev/null) && RC=0 || RC=$?
LINHA2_M=$(sed -n '2p' "$HARNESS_M/.bancada/ca-raiz.crt")
if [ "$RC" -eq 2 ] \
  && printf '%s' "$OUT" \
  | grep -q '^ERR_PROVISIONAMENTO_CONFIANCA' \
  && grep -qF "$LINHA2_M" "$CA_EXTRA_MUDO"; then
  ok "o par mudo: ERR_PROVISIONAMENTO_CONFIANCA com a raiz já anexada (a afirmação não rodou)"
else
  falha "o par mudo: rc=$RC, stderr: $OUT"
fi

read -r REDE_F HARNESS_F <<<"$(novo_mundo forma)"
COPIA_CA_EXTRA=$(cat "$TMP/ca-extra.crt")
OUT=$(roda_prov "$REDE_F" "$HARNESS_F" \
  E2E_BANCADA_CA_EXTRA="$TMP/ca-extra.crt" \
  2>&1 >/dev/null) && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && printf '%s' "$OUT" \
  | grep -q '^ERR_PROVISIONAMENTO_CONFIANCA' \
  && [ "$(cat "$TMP/ca-extra.crt")" = "$COPIA_CA_EXTRA" ] \
  && ! grep -q '^seq restart gotosocial$' "$REDE_F/docker.log" 2>/dev/null; then
  ok "a forma não canônica: ERR_PROVISIONAMENTO_CONFIANCA sem append e sem restart DO PAR (o restart do próprio backend, o da terceira chave, não é o do par)"
else
  falha "a forma não canônica: rc=$RC, stderr: $OUT"
fi

# ================================================================
# Os preflights: tudo antes de qualquer contêiner
# ================================================================

preflight() {
  # preflight <rotulo> <nome-do-erro> <função-de-deriva>
  local rotulo=$1 nome_erro=$2 deriva=$3
  local rede harness out rc
  read -r rede harness <<<"$(novo_mundo "$rotulo")"
  "$deriva" "$rede" "$harness"
  out=$(roda_prov "$rede" "$harness" \
    2>&1 >/dev/null) && rc=0 || rc=$?
  if [ "$rc" -eq 2 ] \
    && printf '%s' "$out" | head -n 1 \
    | grep -q "^$nome_erro" \
    && [ ! -f "$rede/docker.log" ]; then
    ok "preflight $rotulo: $nome_erro antes de qualquer contêiner"
  else
    falha "preflight $rotulo: rc=$rc, stderr: $out"
  fi
}

deriva_versao() {
  sed -i 's/^E2E_LEMMY_VERSAO=.*/E2E_LEMMY_VERSAO=abc/' "$2/.env"
}
deriva_digest() {
  sed -i "s/^E2E_LEMMY_DIGEST=.*/E2E_LEMMY_DIGEST=${DIGEST_LEM%?}/" \
    "$2/.env"
}
deriva_compose_pino() {
  sed -i "s/@sha256:$DIGEST_LEM/@sha256:${DIGEST_LEM//a/b}/" \
    "$2/compose.yaml"
}
deriva_compose_rede() {
  sed -i 's/bancada-gotosocial_bancada/bancada-outra_bancada/' \
    "$2/compose.yaml"
}
deriva_rede_ausente() {
  rm -f "$1/rede-bancada"
}
deriva_sem_molde() {
  rm -f "$2/config.hjson.molde"
}

preflight pino-versao ERR_PROVISIONAMENTO_PINO deriva_versao
preflight pino-digest ERR_PROVISIONAMENTO_PINO deriva_digest
preflight pino-compose ERR_PROVISIONAMENTO_PINO deriva_compose_pino
preflight rede-nome ERR_PROVISIONAMENTO_REDE deriva_compose_rede
preflight rede-ausente ERR_PROVISIONAMENTO_REDE deriva_rede_ausente
preflight sem-molde ERR_PROVISIONAMENTO_CONFIG deriva_sem_molde

# o harness copiado sem a âncora da árvore: sem
# E2E_LEMMY_DRIVER, a lib não se deriva do caminho
# da cópia — a morte é ERR_PROVISIONAMENTO_ARVORE
read -r REDE_A HARNESS_A <<<"$(novo_mundo arvore)"
OUT=$(env PATH="$TMP/bin:$PATH" \
  TMPDIR="$TMP/mk" \
  E2E_LEMMY_DIRETORIO="$HARNESS_A" \
  E2E_LEMMY_STUB_DIR="$HARNESS_A" \
  E2E_LEMMY_STUB_CURL="$STUB_CURL" \
  E2E_GTS_STUB_REDE="$REDE_A" \
  E2E_RUN_ID="prov-lemmy-arvore" \
  bash "$HARNESS_A/provisionar.sh" \
  2>&1 >/dev/null) && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && printf '%s' "$OUT" | head -n 1 \
  | grep -q '^ERR_PROVISIONAMENTO_ARVORE'; then
  ok "o harness sem âncora: ERR_PROVISIONAMENTO_ARVORE nomeado"
else
  falha "o harness sem âncora: rc=$RC, stderr: $OUT"
fi

# a CA que nunca aparece: a extração sob a espera
# nomeada morre ERR_PROVISIONAMENTO_CA (o knob do
# stub do docker faz o cp falhar sempre)
read -r REDE_C HARNESS_C <<<"$(novo_mundo semca)"
OUT=$(roda_prov "$REDE_C" "$HARNESS_C" \
  E2E_STUB_CP_FALHA_ATE=999 E2E_TIMEOUT_BOOT=3 \
  2>&1 >/dev/null) && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && printf '%s' "$OUT" | grep -q 'ERR_PROVISIONAMENTO_CA'; then
  ok "a CA que não aparece: ERR_PROVISIONAMENTO_CA nomeado"
else
  falha "a CA que não aparece: rc=$RC, stderr: $OUT"
fi

# ================================================================
# A paridade da régua: garante_modo é a do archelon
# ================================================================

extrai_funcao() {
  sed -n '/^garante_modo() {/,/^}/p' "$1"
}
if [ "$(extrai_funcao "$PROV")" \
  = "$(extrai_funcao "$RAIZ/servidores/archelon/provisionar.sh")" ] \
  && [ -n "$(extrai_funcao "$PROV")" ]; then
  ok "a função garante_modo é idêntica à do harness do archelon (a régua do #24 é uma só)"
else
  falha "a função garante_modo diverge da do archelon"
fi

# ================================================================

if [ "$FALHAS" -eq 0 ]; then
  printf 'TESTE PROVISIONAR LEMMY: VERDE\n'
  exit 0
fi
printf 'TESTE PROVISIONAR LEMMY: VERMELHO (%d falhas)\n' \
  "$FALHAS" >&2
exit 1
