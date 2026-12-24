#!/usr/bin/env bash
# tests/trama-driver.sh — testes diretos do driver do
# Trama (drivers/trama/driver.sh, ticket #6): o
# vocabulário de erros do contrato, as NOVE operações
# declaradas contra o stub, as quatro NÃO declaradas
# nomeadas, as idempotências e as precisões booleanas
# das observações — o que a suíte de contrato não
# isola, porque os passos dela param no primeiro
# "não suportado" (o passo 2 pede seguir).
#
# Mundo: a rede do stub com a alice já tendo um P1 e,
# no meio do caminho, uma reply e reações sobre o post
# da bia — semeadas como arquivos da rede, que é como
# o mundo falso representa fatos de federação.

set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
STUB=$RAIZ/tests/stubs/trama-curl.sh
DRV=$RAIZ/drivers/trama/driver.sh
RUN=driver-direto

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/rede/posts" "$TMP/rede/tokens" \
  "$TMP/rede/curtidas" "$TMP/rede/reposts" \
  "$TMP/rede/bloqueios" "$TMP/estado"
TOK_BIA=$(printf 'token-%s' bia)
printf 'bia@tested.local\n' >"$TMP/rede/tokens/$TOK_BIA"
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

OUT=""
ERR=""
RC=0
cap() {
  OUT=$("$@" 2>"$TMP/err") && RC=0 || RC=$?
  ERR=$(cat "$TMP/err")
}

drv() {
  env E2E_RUN_ID=$RUN E2E_USUARIA=bia@tested.local E2E_PAR=alice@probe.local E2E_CORPUS_DIR="$RAIZ/corpus" E2E_TRAMA_URL=https://tested.local E2E_TRAMA_TOKEN=$TOK_BIA E2E_TRAMA_ESTADO="$TMP/estado" E2E_TRAMA_CURL="$STUB" E2E_TRAMA_STUB_REDE="$TMP/rede" "$DRV" "$@"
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
ESPERADAS="postar responder curtir repostar deletar recebeu? curtidas reposts sumiu?"
if [ "$RC" -eq 0 ] && [ "$OUT" = "$(printf '%s\n' $ESPERADAS)" ]; then
  ok "capacidades declara exatamente as 9 operações sustentadas"
else
  falha "capacidades (rc=$RC): $OUT"
fi

espera_erro "seguir não é suportado e é nomeado" \
  ERR_DRIVER_NAO_SUPORTADO drv seguir alice@probe.local
espera_erro "bloquear não é suportado e é nomeado" \
  ERR_DRIVER_NAO_SUPORTADO drv bloquear alice@probe.local
espera_erro "seguidoras não é suportado e é nomeado" \
  ERR_DRIVER_NAO_SUPORTADO drv seguidoras
espera_erro "seguindo não é suportado e é nomeado" \
  ERR_DRIVER_NAO_SUPORTADO drv seguindo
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

cap env E2E_RUN_ID=$RUN E2E_USUARIA=bia@tested.local E2E_PAR=alice@probe.local E2E_CORPUS_DIR="$RAIZ/corpus" E2E_TRAMA_URL=https://tested.local E2E_TRAMA_TOKEN="" E2E_TRAMA_ESTADO="$TMP/estado" E2E_TRAMA_CURL="$STUB" E2E_TRAMA_STUB_REDE="$TMP/rede" "$DRV" postar P1
if [ "$RC" -eq 2 ] \
  && [ "$(printf '%s\n' "$ERR" | head -n 1 | cut -d: -f1)" \
    = "ERR_DRIVER_INTERFACE" ]; then
  ok "sem token é ERR_DRIVER_INTERFACE (erro de quem chamou)"
else
  falha "sem token (rc=$RC, stderr: $ERR)"
fi

TOK_RUIM=$(printf 'token-%s' errado)
drv_ruim() {
  env E2E_RUN_ID=$RUN E2E_USUARIA=bia@tested.local E2E_PAR=alice@probe.local E2E_CORPUS_DIR="$RAIZ/corpus" E2E_TRAMA_URL=https://tested.local E2E_TRAMA_TOKEN=$TOK_RUIM E2E_TRAMA_ESTADO="$TMP/estado" E2E_TRAMA_CURL="$STUB" E2E_TRAMA_STUB_REDE="$TMP/rede" "$DRV" "$@"
}

espera_erro "token recusado é ERR_DRIVER_AUTENTICACAO" \
  ERR_DRIVER_AUTENTICACAO drv_ruim postar P1

# --- publicar, responder, reagir ------------------------

cap drv postar P1
REF_B_P1=$OUT
if [ "$RC" -eq 0 ] && [ -n "$REF_B_P1" ]; then
  ok "postar P1 devolve a referência canônica"
else
  falha "postar P1 (rc=$RC, out: $OUT, err: $ERR)"
fi
ID_B_P1=${REF_B_P1##*/}

cap drv postar P3
if [ "$RC" -eq 0 ] \
  && [ "$(sed -n 's/^midia=//p' "$TMP/rede/posts/${OUT##*/}.meta")" = "1" ] \
  && [ "$(cat "$TMP/rede/posts/${OUT##*/}.alt")" \
    = "$(cat "$RAIZ/corpus/P3.alt.txt")" ]; then
  ok "postar P3 sobe a foto com o alt do corpus"
else
  falha "postar P3 (rc=$RC, out: $OUT)"
fi

cap drv responder "$REF_A_P1" P4
REF_B_R=$OUT
if [ "$RC" -eq 0 ] && [ -n "$REF_B_R" ] \
  && [ "$(sed -n 's/^resposta_a=//p' "$TMP/rede/posts/${REF_B_R##*/}.meta")" \
    = "$REF_A_P1" ]; then
  ok "responder P4 ancora no post da alice (inReplyTo)"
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
  ok "curtir por corpus resolve o post do par pela descoberta AP"
else
  falha "curtir por corpus (rc=$RC, err: $ERR)"
fi

# a guarda do ticket #43: a descoberta que o teste
# acima exerceu buscou o ator do par — e toda busca
# de ator do driver declara o Accept de ActivityPub
# (a negociação de conteúdo responde 307 sem ele)
if so_aceite_ap "$TMP/rede/chamadas.log" \
  https://probe.local/users/alice; then
  ok "toda busca do ator do par declara Accept: application/activity+json"
else
  falha "Accept na busca do ator do par: $(aceites_de "$TMP/rede/chamadas.log" https://probe.local/users/alice | tr '\n' ' ')"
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
  ok "curtidas do post próprio lê a contagem da página canônica"
else
  falha "curtidas P1 (rc=$RC, out: $OUT, err: $ERR)"
fi

cap drv reposts "$REF_B_P1"
if [ "$RC" -eq 0 ] && [ "$OUT" = "1" ]; then
  ok "reposts por referência lê a contagem"
else
  falha "reposts (rc=$RC, out: $OUT, err: $ERR)"
fi

# a reply da alice ao P1 da bia: é reação observável.
# O id vem do contador da rede — os posts do driver já
# consumiram os ids seguintes ao 90 semeado.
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

# --- deletar e o pós-deleção ----------------------------

cap drv deletar P1
if [ "$RC" -eq 0 ]; then
  ok "deletar o post próprio sai 0"
else
  falha "deletar P1 (rc=$RC, err: $ERR)"
fi

cap drv "sumiu?" P1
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
  ERR_DRIVER_ALVO drv "sumiu?" "https://tested.local/notes/inexistente"
espera_erro "referência própria sem post é ERR_DRIVER_ALVO" \
  ERR_DRIVER_ALVO drv curtidas "https://tested.local/notes/inexistente"

printf '%s\n' '---'
printf 'verificações: %d, falhas: %d\n' "$TOTAL" "$FALHAS"
if [ "$FALHAS" -eq 0 ]; then
  printf 'TESTE DRIVER TRAMA: VERDE\n'
  exit 0
fi
printf 'TESTE DRIVER TRAMA: VERMELHO\n'
exit 1
