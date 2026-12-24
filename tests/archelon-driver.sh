#!/usr/bin/env bash
# tests/archelon-driver.sh — testes diretos do driver
# do archelon (drivers/archelon/driver.sh, ticket
# #49): o vocabulário de erros do contrato, as TREZE
# operações declaradas contra o stub (o archelon
# sustenta a superfície inteira — mapa no ticket
# #19), as idempotências, as precisões booleanas das
# observações e a espera nomeada da mídia v2
# assíncrona — o que a suíte de contrato não isola.
#
# Mundo: a rede do stub com a alice já tendo um P1;
# no meio do caminho, uma reply e reações sobre o
# post da bia — semeadas como arquivos da rede, que
# é como o mundo falso representa fatos de federação.

set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
STUB=$RAIZ/tests/stubs/archelon-curl.sh
DRV=$RAIZ/drivers/archelon/driver.sh
RUN=driver-direto

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/rede/posts" "$TMP/rede/tokens" \
  "$TMP/rede/contas" "$TMP/rede/curtidas" \
  "$TMP/rede/reposts" "$TMP/rede/bloqueios" \
  "$TMP/rede/seguidos" "$TMP/estado"
TOK_BIA=$(printf 'token-%s' bia)
printf 'bia@tested.local\n' >"$TMP/rede/tokens/$TOK_BIA"
printf 'alice@probe.local\n' >"$TMP/rede/tokens/token-alice"
printf 'username=bia\ndomain=tested.local\n' \
  >"$TMP/rede/contas/bia@tested.local"
printf 'username=alice\ndomain=probe.local\n' \
  >"$TMP/rede/contas/alice@probe.local"
printf '1\n' >"$TMP/rede/contador"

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

OUT=""
ERR=""
RC=0
cap() {
  OUT=$("$@" 2>"$TMP/err") && RC=0 || RC=$?
  ERR=$(cat "$TMP/err")
}

drv() {
  env E2E_RUN_ID=$RUN E2E_USUARIA=bia@tested.local E2E_PAR=alice@probe.local E2E_CORPUS_DIR="$RAIZ/corpus" E2E_ARCHELON_URL=https://tested.local E2E_ARCHELON_TOKEN=$TOK_BIA E2E_ARCHELON_ESTADO="$TMP/estado" E2E_ARCHELON_CURL="$STUB" E2E_ARCHELON_STUB_REDE="$TMP/rede" E2E_ESPERA_INTERVALO=0.2 "$DRV" "$@"
}

espera_erro() {
  local nome=$1 esperado=$2
  shift 2
  cap "$@"
  local primeira
  primeira=$(printf '%s\n' "$ERR" | head -n 1)
  if [ "$RC" -eq 2 ] && [ "${primeira%%:*}" = "$esperado" ]; then
    ok "$nome"
  else
    falha "$nome (esperado rc=2 $esperado; veio rc=$RC, stderr: $primeira)"
  fi
}

texto_corpus() {
  # texto_corpus <id>: o texto do item com o marcador
  # substituído pelo run_id deste teste (e sem o CW).
  local f=$RAIZ/corpus/$1.txt
  case $(head -n 1 "$f") in
    "CW: "*) tail -n +3 "$f" ;;
    *) cat "$f" ;;
  esac | sed "s/{{run_id}}/$RUN/g"
}

semeia_post() {
  # semeia_post <id> <autor> <corpus> <resposta_a> <texto>
  {
    printf 'autor=%s\n' "$2"
    printf 'corpus=%s\n' "$3"
    printf 'resposta_a=%s\n' "$4"
    printf 'apagado=0\n'
    printf 'cw=\n'
    printf 'midia=\n'
  } >"$TMP/rede/posts/$1.meta"
  printf '%s\n' "$5" >"$TMP/rede/posts/$1.txt"
  printf 'https://falso.local/posts/%s\n' "$1"
}

# a alice já tem o P1 dela na rede (id 90)
REF_A_P1=$(semeia_post 90 alice@probe.local P1 "" "$(texto_corpus P1)")
printf '91\n' >"$TMP/rede/contador"

# --- forma e vocabulário --------------------------------

cap drv capacidades
ESPERADAS="seguir postar responder curtir repostar bloquear deletar recebeu? seguidoras seguindo curtidas reposts sumiu?"
if [ "$RC" -eq 0 ] && [ "$OUT" = "$(printf '%s\n' $ESPERADAS)" ]; then
  ok "capacidades declara exatamente as 13 operações do contrato"
else
  falha "capacidades (rc=$RC): $OUT"
fi

espera_erro "operação desconhecida é ERR_DRIVER_INTERFACE" \
  ERR_DRIVER_INTERFACE drv operacao-que-nao-existe
espera_erro "argumento faltando é ERR_DRIVER_INTERFACE" \
  ERR_DRIVER_INTERFACE drv postar
espera_erro "corpus malformado é ERR_DRIVER_INTERFACE" \
  ERR_DRIVER_INTERFACE drv postar X9
espera_erro "corpus inexistente é ERR_DRIVER_CORPUS" \
  ERR_DRIVER_CORPUS drv postar P9
espera_erro "alvo malformado é ERR_DRIVER_INTERFACE" \
  ERR_DRIVER_INTERFACE drv curtir xyz
espera_erro "seguir handle sem conta é ERR_DRIVER_ALVO" \
  ERR_DRIVER_ALVO drv seguir ninguem@agora.local

cap env E2E_RUN_ID=$RUN E2E_USUARIA=bia@tested.local E2E_PAR=alice@probe.local E2E_CORPUS_DIR="$RAIZ/corpus" E2E_ARCHELON_URL=https://tested.local E2E_ARCHELON_TOKEN="" E2E_ARCHELON_ESTADO="$TMP/estado" E2E_ARCHELON_CURL="$STUB" E2E_ARCHELON_STUB_REDE="$TMP/rede" "$DRV" postar P1
if [ "$RC" -eq 2 ] \
  && [ "$(printf '%s\n' "$ERR" | head -n 1 | cut -d: -f1)" \
    = "ERR_DRIVER_INTERFACE" ]; then
  ok "sem token é ERR_DRIVER_INTERFACE (erro de quem chamou)"
else
  falha "sem token (rc=$RC, stderr: $ERR)"
fi

TOK_RUIM=$(printf 'token-%s' errado)
drv_ruim() {
  env E2E_RUN_ID=$RUN E2E_USUARIA=bia@tested.local E2E_PAR=alice@probe.local E2E_CORPUS_DIR="$RAIZ/corpus" E2E_ARCHELON_URL=https://tested.local E2E_ARCHELON_TOKEN=$TOK_RUIM E2E_ARCHELON_ESTADO="$TMP/estado" E2E_ARCHELON_CURL="$STUB" E2E_ARCHELON_STUB_REDE="$TMP/rede" "$DRV" "$@"
}

espera_erro "token recusado é ERR_DRIVER_AUTENTICACAO" \
  ERR_DRIVER_AUTENTICACAO drv_ruim postar P1

# --- seguir, seguidoras, seguindo ------------------------

cap drv seguir alice@probe.local
if [ "$RC" -eq 0 ] \
  && [ -f "$TMP/rede/seguidos/bia@tested.local/alice@probe.local" ]; then
  ok "seguir registra o follow pela API"
else
  falha "seguir (rc=$RC, err: $ERR)"
fi

cap drv seguindo
if [ "$RC" -eq 0 ] && [ "$OUT" = "alice@probe.local" ]; then
  ok "seguindo lista o par seguido"
else
  falha "seguindo (rc=$RC, out: $OUT)"
fi

# a alice segue a bia de volta (fato de federação,
# semeado como a rede o representa)
mkdir -p "$TMP/rede/seguidos/alice@probe.local"
: >"$TMP/rede/seguidos/alice@probe.local/bia@tested.local"
cap drv seguidoras
if [ "$RC" -eq 0 ] && [ "$OUT" = "alice@probe.local" ]; then
  ok "seguidoras lista o par que segue a bia"
else
  falha "seguidoras (rc=$RC, out: $OUT)"
fi

# --- publicar, responder, reagir ------------------------

cap drv postar P1
REF_B_P1=$OUT
if [ "$RC" -eq 0 ] && [ -n "$REF_B_P1" ]; then
  ok "postar P1 devolve a referência canônica"
else
  falha "postar P1 (rc=$RC, out: $OUT, err: $ERR)"
fi
ID_B_P1=${REF_B_P1##*/}

# o P3 sobe a foto pela mídia v2 ASSÍNCRONA: o stub
# segura a URL até a segunda sonda — o post só sai
# com a mídia pronta (a espera nomeada do driver), e
# o alt do corpus chega ao post
cap drv postar P3
if [ "$RC" -eq 0 ] \
  && [ "$(sed -n 's/^midia=//p' "$TMP/rede/posts/${OUT##*/}.meta")" = "P3.png" ] \
  && [ "$(cat "$TMP/rede/posts/${OUT##*/}.alt")" \
    = "$(cat "$RAIZ/corpus/P3.alt.txt")" ]; then
  ok "postar P3 espera a mídia v2 ficar pronta e sobe a foto com o alt"
else
  falha "postar P3 (rc=$RC, out: $OUT, err: $ERR)"
fi

cap drv responder "$REF_A_P1" P4
REF_B_R=$OUT
if [ "$RC" -eq 0 ] && [ -n "$REF_B_R" ] \
  && [ "$(sed -n 's/^resposta_a=//p' "$TMP/rede/posts/${REF_B_R##*/}.meta")" \
    = "$REF_A_P1" ]; then
  ok "responder P4 ancora no post da alice (in_reply_to_id)"
else
  falha "responder (rc=$RC, out: $OUT, err: $ERR)"
fi

cap drv curtir "$REF_A_P1"
if [ "$RC" -eq 0 ] && [ -f "$TMP/rede/curtidas/90/bia@tested.local" ]; then
  ok "curtir por referência registra a curtida no alvo"
else
  falha "curtir por referência (rc=$RC, err: $ERR)"
fi

cap drv curtir P1
if [ "$RC" -eq 0 ] && [ -f "$TMP/rede/curtidas/90/bia@tested.local" ]; then
  ok "curtir por corpus resolve o post do par"
else
  falha "curtir por corpus (rc=$RC, err: $ERR)"
fi

cap drv repostar "$REF_A_P1"
if [ "$RC" -eq 0 ] && [ -f "$TMP/rede/reposts/90/bia@tested.local" ]; then
  ok "repostar por referência registra o repost no alvo"
else
  falha "repostar (rc=$RC, err: $ERR)"
fi

# --- observações sobre o próprio post -------------------

mkdir -p "$TMP/rede/curtidas/$ID_B_P1" "$TMP/rede/reposts/$ID_B_P1"
: >"$TMP/rede/curtidas/$ID_B_P1/alice@probe.local"
: >"$TMP/rede/reposts/$ID_B_P1/alice@probe.local"

cap drv curtidas P1
if [ "$RC" -eq 0 ] && [ "$OUT" = "1" ]; then
  ok "curtidas do post próprio lê a contagem"
else
  falha "curtidas P1 (rc=$RC, out: $OUT, err: $ERR)"
fi

cap drv reposts "$REF_B_P1"
if [ "$RC" -eq 0 ] && [ "$OUT" = "1" ]; then
  ok "reposts por referência lê a contagem"
else
  falha "reposts (rc=$RC, out: $OUT, err: $ERR)"
fi

# a reply da alice ao P1 da bia: é reação observável
ID_A_R=$(cat "$TMP/rede/contador")
REF_A_R=$(semeia_post "$ID_A_R" alice@probe.local P2 "$REF_B_P1" "$(texto_corpus P2)")
printf '%s\n' "$((ID_A_R + 1))" >"$TMP/rede/contador"

cap drv "recebeu?" P2
if [ "$RC" -eq 0 ] && [ "$OUT" = "$REF_A_R" ]; then
  ok "recebeu? confirma a reply do par ancorada no post próprio"
else
  falha "recebeu? P2 (rc=$RC, out: $OUT, err: $ERR)"
fi

cap drv "recebeu?" P3
if [ "$RC" -eq 1 ]; then
  ok "recebeu? de post do par que não chegou é 1, nunca erro"
else
  falha "recebeu? P3 (rc=$RC, esperado 1)"
fi

cap drv "sumiu?" P1
if [ "$RC" -eq 1 ]; then
  ok "sumiu? de post próprio vivo é 1"
else
  falha "sumiu? P1 vivo (rc=$RC, esperado 1)"
fi

# --- bloquear corta a observação -------------------------

cap drv bloquear alice@probe.local
if [ "$RC" -eq 0 ] \
  && [ -f "$TMP/rede/bloqueios/bia@tested.local/alice@probe.local" ]; then
  ok "bloquear registra o bloqueio pela API"
else
  falha "bloquear (rc=$RC, err: $ERR)"
fi

cap drv "recebeu?" P2
if [ "$RC" -eq 1 ]; then
  ok "recebeu? depois do bloqueio é 1 (o corte vale na observação)"
else
  falha "recebeu? P2 pós-bloqueio (rc=$RC, esperado 1)"
fi

# --- deletar e o pós-deleção ----------------------------

cap drv deletar P1
if [ "$RC" -eq 0 ]; then
  ok "deletar o post próprio sai 0"
else
  falha "deletar P1 (rc=$RC, err: $ERR)"
fi

# pela REFERÊNCIA do post da bia: por corpus, o P1
# nomeia também o post da alice (vivo, registrado no
# estado pelo curtir) — a forma exata é a que desambigua,
# como a SPEC manda pras observações sobre post conhecido
cap drv "sumiu?" "$REF_B_P1"
if [ "$RC" -eq 0 ]; then
  ok "sumiu? confirma o desaparecimento do post deletado"
else
  falha "sumiu? P1 deletado (rc=$RC, esperado 0)"
fi

cap drv deletar P1
if [ "$RC" -eq 0 ]; then
  ok "deletar o já deletado é sucesso (estado final)"
else
  falha "deletar de novo (rc=$RC)"
fi

espera_erro "contagem de post deletado é ERR_DRIVER_ALVO" \
  ERR_DRIVER_ALVO drv curtidas P1
espera_erro "sumiu? de referência nunca vista é ERR_DRIVER_ALVO" \
  ERR_DRIVER_ALVO drv "sumiu?" "https://tested.local/@bia/inexistente"
espera_erro "referência própria sem post é ERR_DRIVER_ALVO" \
  ERR_DRIVER_ALVO drv curtidas "https://tested.local/@bia/inexistente"

printf '%s\n' '---'
printf 'verificações: %d, falhas: %d\n' "$TOTAL" "$FALHAS"
if [ "$FALHAS" -eq 0 ]; then
  printf 'TESTE DRIVER ARCHELON: VERDE\n'
  exit 0
fi
printf 'TESTE DRIVER ARCHELON: VERMELHO\n'
exit 1
