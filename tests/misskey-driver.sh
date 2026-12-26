#!/usr/bin/env bash
# Suíte do driver do Misskey (ticket #112): exercita
# o drivers/misskey/driver.sh contra o stub da API
# dele (tests/stubs/misskey-curl.sh), sem docker
# nenhum — como as suítes dos outros drivers, com
# as divergências que o mapa do #9 mediu e esta
# suíte pina:
#
#   - a DECLARAÇÃO: as 13 operações, todas — o mapa
#     mediu superfície real pra todas (post de topo
#     em texto é pleno, o anti-Pixelfed).
#   - o CURTIR É REAGIR: curtir chama
#     notes/reactions/create com a reação ❤️, e a
#     contagem de curtidas é a SOMA do mapa
#     `reactions` do note (o produto não tem
#     contador de like) — inclusive com reação de
#     outro handle somando junto.
#   - a RESOLUÇÃO REMOTA é pelo users/show com
#     `host`: a conta remota desconhecida da rede
#     responde o erro nomeado do produto,
#     FAILED_TO_RESOLVE_REMOTE_USER, e o driver o
#     carrega no erro dele; a conhecida resolve.
#   - a MÍDIA: o upload é drive/files/create
#     multipart com o alt no campo `comment` do
#     arquivo (e o drive/files/update o corrige); o
#     post referencia por fileIds e o note servido
#     carrega o alt no files[0].comment.
#   - o CW é o campo NATIVO `cw` do notes/create —
#     sem truque de sensitive.
#   - o SUMIU é o NO_SUCH_NOTE nomeado do produto:
#     notes/show do apagado responde 404 com esse
#     código, e o deletar de novo é sucesso.
#   - sem URL, toda operação morre
#     ERR_DRIVER_INTERFACE nomeado (presumir o
#     domínio esconderia a fiação errada).
#
# Uso: tests/misskey-driver.sh (exit 0 = tudo certo).
set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
DRIVER=$RAIZ/drivers/misskey/driver.sh
STUB_CURL=$RAIZ/tests/stubs/misskey-curl.sh
CORPUS=$RAIZ/corpus

FALHAS=0
ok() { printf 'ok %s\n' "$1"; }
falha() {
  printf 'FALHA %s\n' "$1" >&2
  FALHAS=$((FALHAS + 1))
}

TMP=$(mktemp -d "${TMPDIR:-/tmp}/e2e-misskey-driver.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/rede/posts" "$TMP/rede/contas" \
  "$TMP/rede/tokens" "$TMP/rede/seguidos"
# os tokens e as contas no mundo do stub: a bia
# local e a alice remota conhecida, as duas abertas
printf 'bia@tested.local\n' >"$TMP/rede/tokens/token-misskey-teste"
printf 'alice@probe.local\n' >"$TMP/rede/tokens/token-alice"
printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
  >"$TMP/rede/contas/bia@tested.local"
printf 'username=alice\ndomain=probe.local\nlocked=false\n' \
  >"$TMP/rede/contas/alice@probe.local"
texto_corpus() {
  # texto_corpus <id>: o texto do item com o marcador
  # substituído pelo run_id deste teste (e sem o CW)
  local f=$CORPUS/$1.txt
  case $(head -n 1 "$f") in
    "CW: "*) tail -n +3 "$f" ;;
    *) cat "$f" ;;
  esac | sed "s/{{run_id}}/teste/g"
}
# um post da alice já no mundo (id 90), o alvo das
# operações remotas — no formato da rede da casa
# (meta + .txt, como os outros stubs escrevem)
{
  printf 'autor=alice@probe.local\n'
  printf 'corpus=P1\n'
  printf 'resposta_a=\n'
  printf 'apagado=0\n'
  printf 'cw=\n'
  printf 'midia=\n'
} >"$TMP/rede/posts/90.meta"
texto_corpus P1 >"$TMP/rede/posts/90.txt"
printf '91\n' >"$TMP/rede/contador"
REF_ALICE=https://falso.local/posts/90

# drv_m: o driver da bia, com os timeouts de espera
# curtos (a suíte não espera de verdade)
drv_m() {
  E2E_MISSKEY_URL="https://tested.local" \
    E2E_MISSKEY_TOKEN="token-misskey-teste" \
    E2E_MISSKEY_CURL="$STUB_CURL" \
    E2E_GTS_STUB_REDE="$TMP/rede" \
    E2E_MISSKEY_ESTADO="$TMP/estado" \
    E2E_USUARIA="bia@tested.local" \
    E2E_PAR="alice@probe.local" \
    E2E_RUN_ID="teste" \
    E2E_CORPUS_DIR="$CORPUS" \
    bash "$DRIVER" "$@"
}

# api: a API crua do stub, como a bia — pra pinar a
# superfície que o driver consome
api() {
  bash "$STUB_CURL" -sS -X POST "https://tested.local/api/$1" \
    -H 'Content-Type: application/json' \
    --data "$2"
}
export E2E_GTS_STUB_REDE="$TMP/rede"

# ================================================================
# A declaração: as 13 operações, todas
# ================================================================

CAPS=$(drv_m capacidades)
ESPERADO='seguir
postar
responder
curtir
repostar
bloquear
deletar
recebeu?
seguidoras
seguindo
curtidas
reposts
sumiu?'
if [ "$CAPS" = "$ESPERADO" ]; then
  ok "capacidades declara as 13 operações, na ordem do contrato"
else
  falha "capacidades: [$CAPS]"
fi

# ================================================================
# Sem URL: ERR_DRIVER_INTERFACE nomeado
# ================================================================

SAIDA=$(E2E_MISSKEY_URL= E2E_MISSKEY_TOKEN=x \
  E2E_MISSKEY_CURL="$STUB_CURL" E2E_GTS_STUB_REDE="$TMP/rede" \
  E2E_USUARIA="bia@tested.local" E2E_PAR="alice@probe.local" \
  E2E_RUN_ID="teste" \
  bash "$DRIVER" postar P1 2>&1) && RC=0 || RC=$?
if [ "$RC" -ne 0 ] \
  && printf '%s' "$SAIDA" | grep -q 'ERR_DRIVER_INTERFACE' \
  && printf '%s' "$SAIDA" | grep -q 'E2E_MISSKEY_URL'; then
  ok "sem E2E_MISSKEY_URL, postar morre ERR_DRIVER_INTERFACE nomeando a variável"
else
  falha "sem URL (rc=$RC): $SAIDA"
fi

# ================================================================
# A resolução remota: users/show com host, e o erro
# nomeado do produto pra desconhecida
# ================================================================

# a alice conhecida resolve e o seguir pousa
if drv_m seguir alice@probe.local \
  && drv_m seguindo | grep -qx 'alice@probe.local'; then
  ok "seguir resolve a alice pelo users/show com host e o seguindo a lista"
else
  falha "seguir a alice conhecida"
fi

# a desconhecida: o produto responde o erro nomeado
# e o driver o carrega — nunca um seguir presumido
SAIDA=$(drv_m seguir fantasma@probe.local 2>&1) && RC=0 || RC=$?
if [ "$RC" -ne 0 ] \
  && printf '%s' "$SAIDA" \
  | grep -q 'FAILED_TO_RESOLVE_REMOTE_USER'; then
  ok "seguir desconhecida morre carregando o FAILED_TO_RESOLVE_REMOTE_USER do produto"
else
  falha "seguir desconhecida (rc=$RC): $SAIDA"
fi

# direto no stub: o users/show local de quem não
# existe é NO_SUCH_USER, outro nome, outro caso
CORPO=$(api users/show '{"i":"token-misskey-teste","username":"fantasma"}')
if printf '%s' "$CORPO" | grep -q '"code":"NO_SUCH_USER"'; then
  ok "users/show local de inexistente é NO_SUCH_USER no stub (o nome certo do caso certo)"
else
  falha "users/show local: $CORPO"
fi

# ================================================================
# Postar de topo em texto é pleno (o anti-Pixelfed)
# e o CW é o campo nativo
# ================================================================

REF_P4=$(drv_m postar P4) || falha "postar P4"
if [ -n "${REF_P4:-}" ]; then
  NOTA=$(api notes/show "{\"i\":\"token-misskey-teste\",\"noteId\":\"${REF_P4##*/}\"}")
  CW_NOTA=$(printf '%s' "$NOTA" | jq -r '.cw // ""')
  CW_ESPERADO=$(head -n 1 "$CORPUS/P4.txt" | sed 's/^CW: //')
  if [ "$CW_NOTA" = "$CW_ESPERADO" ]; then
    ok "postar P4 de topo pousa com o CW no campo nativo cw do note"
  else
    falha "CW do P4: [$CW_NOTA] != [$CW_ESPERADO]"
  fi
fi

# ================================================================
# Curtir é reagir ❤️, e a contagem é a soma do mapa
# ================================================================

# a bia curte o post da alice: a reação pousa na
# rede como a marca de curtida dela
if drv_m curtir "$REF_ALICE" \
  && [ -f "$TMP/rede/curtidas/90/bia@tested.local" ]; then
  ok "curtir o post da alice chama a reação e a marca pousa na rede"
else
  falha "curtir o post da alice"
fi

# a contagem lê a soma: a alice curte o próprio
# post pelo token dela (outro handle no mapa) e a
# soma anda pra 2 — não há contador de like, há o
# mapa de reações
api notes/reactions/create \
  '{"i":"token-alice","noteId":"90","reaction":"❤️"}' \
  >/dev/null
NOTA=$(api notes/show '{"i":"token-misskey-teste","noteId":"90"}')
SOMA=$(printf '%s' "$NOTA" | jq -r \
  '[.reactions[]] | add // 0')
if [ "$SOMA" = "2" ]; then
  ok "o mapa de reações do note soma 2 com as curtidas dos dois handles"
else
  falha "soma do mapa de reações: [$SOMA]"
fi

# e pelo driver: o post próprio da bia (o P4) com a
# curtida da alice lida pela operação curtidas
REF_ID_P4=${REF_P4##*/}
api notes/reactions/create \
  "{\"i\":\"token-alice\",\"noteId\":\"$REF_ID_P4\",\"reaction\":\"❤️\"}" \
  >/dev/null
N=$(drv_m curtidas P4)
if [ "$N" = "1" ]; then
  ok "curtidas do post próprio lê a soma do mapa (1)"
else
  falha "curtidas pelo driver: [$N]"
fi

# curtir de novo é idempotente (myReaction): a
# soma não anda
drv_m curtir "$REF_ALICE" >/dev/null
NOTA=$(api notes/show '{"i":"token-misskey-teste","noteId":"90"}')
SOMA=$(printf '%s' "$NOTA" | jq -r \
  '[.reactions[]] | add // 0')
if [ "$SOMA" = "2" ]; then
  ok "curtir de novo não duplica: a soma segue 2 (a reação já era dela)"
else
  falha "idempotência do curtir: soma [$SOMA]"
fi

# ================================================================
# A mídia: multipart com o alt no comment do arquivo
# ================================================================

REF_P3=$(drv_m postar P3) || falha "postar P3"
if [ -n "${REF_P3:-}" ]; then
  NOTA=$(api notes/show "{\"i\":\"token-misskey-teste\",\"noteId\":\"${REF_P3##*/}\"}")
  ALT_NOTA=$(printf '%s' "$NOTA" | jq -r '.files[0].comment // ""')
  ALT_ESPERADO=$(cat "$CORPUS/P3.alt.txt")
  if [ "$ALT_NOTA" = "$ALT_ESPERADO" ]; then
    ok "postar P3 pousa a mídia com o alt do corpus no comment do arquivo"
  else
    falha "alt do P3: [$ALT_NOTA] != [$ALT_ESPERADO]"
  fi
fi

# ================================================================
# Repostar conta pelo renoteCount; deletar some com
# o NO_SUCH_NOTE; deletar de novo é sucesso
# ================================================================

drv_m repostar "$REF_ALICE" >/dev/null \
  || falha "repostar o post da alice"
N=$(drv_m reposts "$REF_ALICE" 2>/dev/null) || N=""
# reposts de post do par não é leitura do driver
# (a contagem é de post próprio, pelo contrato);
# a marca na rede é a prova do renote
if [ -f "$TMP/rede/reposts/90/bia@tested.local" ]; then
  ok "repostar pousa a marca de renote na rede"
else
  falha "repostar: a marca não pousou"
fi

if drv_m deletar P4; then
  ok "deletar o post próprio (P4) passa"
else
  falha "deletar P4"
fi
if drv_m "sumiu?" P4; then
  ok "sumiu? confirma o P4 apagado (o NO_SUCH_NOTE por baixo)"
else
  falha "sumiu? do P4 apagado"
fi
CORPO=$(api notes/show "{\"i\":\"token-misskey-teste\",\"noteId\":\"$REF_ID_P4\"}")
if printf '%s' "$CORPO" | grep -q '"code":"NO_SUCH_NOTE"'; then
  ok "notes/show do apagado responde o NO_SUCH_NOTE nomeado do produto"
else
  falha "notes/show do apagado: $CORPO"
fi
if drv_m deletar P4; then
  ok "deletar o já deletado é sucesso (o estado final é o desejado)"
else
  falha "deletar o já deletado"
fi

# ================================================================
# Bloquear corta a observação (o corte local do
# molde) e seguidoras saem da lista
# ================================================================

if drv_m "recebeu?" P1 >/dev/null; then
  ok "recebeu? enxerga o P1 da alice antes do bloqueio (ela é seguida)"
else
  falha "recebeu? P1 antes do bloqueio"
fi
drv_m bloquear alice@probe.local >/dev/null \
  || falha "bloquear a alice"
if drv_m "recebeu?" P1 >/dev/null 2>&1; then
  falha "recebeu? P1 depois do bloqueio (o corte não valeu)"
else
  ok "recebeu? não enxerga o P1 da alice depois do bloqueio"
fi

if [ "$FALHAS" -gt 0 ]; then
  printf 'misskey-driver: %d falha(s)\n' "$FALHAS" >&2
  exit 1
fi
printf 'misskey-driver: tudo certo\n'
