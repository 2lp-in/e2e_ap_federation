#!/usr/bin/env bash
# driver.sh — driver falso: a implementação de referência do
# contrato de driver (SPEC-001, seção «Contrato de driver»,
# ticket #4). Simula uma instância por arquivos, com uma
# "rede" compartilhada entre as instâncias que modela entrega
# por follow, like e announce de volta ao autor, deleção com
# tombstone e corte por bloqueio. É contra ele que a suíte de
# contrato roda o auto-teste falso × falso, e é a leitura
# executável do contrato: na dúvida entre o texto da SPEC e
# este código, os dois estão errados até concordarem.
#
# Contexto do contrato (garantido por quem chama — o runner,
# ou a suíte via as funções de lado):
#   E2E_RUN_ID    id da rodada; substitui o marcador
#                 {{run_id}} do corpus na publicação.
#   E2E_USUARIA   handle da usuária padrão deste lado.
#   E2E_PAR       handle da usuária padrão do outro lado.
#   E2E_CORPUS_DIR caminho do corpus versionado; sem ele,
#                 vale o corpus/ deste repo.
#
# Configuração própria deste driver (do chamador, nunca
# valor em arquivo versionado — ver env.example ao lado):
#   E2E_FALSO_REDE diretório da rede falsa compartilhada
#                 pelas duas instâncias da rodada. Sem ele,
#                 vale um diretório por rodada em
#                 ${TMPDIR:-/tmp}, nomeado pelo E2E_RUN_ID:
#                 as duas pontas da mesma rodada caem no
#                 mesmo lugar, e rodadas distintas não se
#                 enxergam.
#
# Estado da rede (arquivos sob E2E_FALSO_REDE):
#   posts/<id>.meta   autor, corpus, resposta_a, apagado,
#                     cw e mídia do post;
#   posts/<id>.txt    o conteúdo publicado (marcador já
#                     substituído); posts/<id>.alt, o texto
#                     alternativo, quando o item tem foto;
#   seguidos/<a>/<b>  existe ⇔ a segue b;
#   curtidas/<id>/<h> existe ⇔ h curtiu o post;
#   reposts/<id>/<h>  existe ⇔ h repostou o post;
#   bloqueios/<a>/<b> existe ⇔ a bloqueou b;
#   contador          próximo número de post da rede.
# A referência canônica de um post é
# https://falso.local/posts/<id>.
#
# Semântica das observações (a precisão da SPEC):
#   recebeu? — post que existe na rede mas ainda não é
#     observável por este lado (não chegou, ou o autor está
#     bloqueado) é saída 1, nunca erro: é a sonda do wait
#     trigger, e errar aqui abortaria a espera. Referência
#     (URL) que não corresponde a post nenhum é
#     ERR_DRIVER_ALVO (a referência é a forma exata; errar
#     a referência é erro de quem chamou). Alvo que não é
#     nem corpus_id nem URL é ERR_DRIVER_INTERFACE.
#   sumiu? — alvo que não resolve pra post nenhum (corpus
#     sem post do par nem próprio; referência desconhecida)
#     é ERR_DRIVER_ALVO: sumiu é confirmação sobre um post
#     conhecido, não "não achei". Post conhecido e apagado
#     (tombstone) é 0; conhecido e vivo é 1.

set -u

RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
USUARIA=${E2E_USUARIA:-}
PAR=${E2E_PAR:-}
RUN_ID=${E2E_RUN_ID:-sem-run-id}
CORPUS_DIR=${E2E_CORPUS_DIR:-$RAIZ/corpus}
REDE=${E2E_FALSO_REDE:-${TMPDIR:-/tmp}/e2e-falso-rede-$RUN_ID}

erro() {
  printf '%s: %s\n' "$1" "$2" >&2
  exit 2
}

if [ -z "$USUARIA" ] || [ -z "$PAR" ]; then
  erro ERR_DRIVER_INTERFACE "contexto ausente: E2E_USUARIA e E2E_PAR são garantidos por quem chama"
fi

mkdir -p "$REDE/posts" "$REDE/seguidos" "$REDE/curtidas" \
  "$REDE/reposts" "$REDE/bloqueios"

# ----------------------------------------------------------------
# Corpus
# ----------------------------------------------------------------

# corpus_formado <id>: 0 se o id tem a forma de corpus_id.
corpus_formado() {
  case $1 in
    P[0-9]*)
      case ${1#P} in
        *[!0-9]*) return 1 ;;
        *) return 0 ;;
      esac
      ;;
    *) return 1 ;;
  esac
}

# corpus_arquivo <id>: imprime o caminho do texto do item;
# sai 1 se o item não existe ou está ilegível no corpus.
corpus_arquivo() {
  local arq=$CORPUS_DIR/$1.txt
  if [ -f "$arq" ] && [ -r "$arq" ]; then
    printf '%s\n' "$arq"
    return 0
  fi
  return 1
}

# ----------------------------------------------------------------
# Posts da rede
# ----------------------------------------------------------------

meta() {
  sed -n "s/^$2=//p" "$REDE/posts/$1.meta" | head -n 1
}

post_existe() {
  [ -f "$REDE/posts/$1.meta" ]
}

post_apagado() {
  [ "$(meta "$1" apagado)" = "1" ]
}

# observavel <id>: 0 se o post é observável pela usuária
# deste lado (entrega por follow, reply ao próprio post, e
# corte por bloqueio nos dois sentidos).
observavel() {
  local id=$1 autor
  autor=$(meta "$id" autor)
  post_apagado "$id" && return 1
  [ "$autor" = "$USUARIA" ] && return 0
  [ -f "$REDE/bloqueios/$USUARIA/$autor" ] && return 1
  [ -f "$REDE/bloqueios/$autor/$USUARIA" ] && return 1
  [ -f "$REDE/seguidos/$USUARIA/$autor" ] && return 0
  local resp
  resp=$(meta "$id" resposta_a)
  if [ -n "$resp" ]; then
    local alvo_id
    alvo_id=$(ref_id "$resp") || return 1
    [ "$(meta "$alvo_id" autor)" = "$USUARIA" ] && return 0
  fi
  return 1
}

referencia() {
  printf 'https://falso.local/posts/%s\n' "$1"
}

# ref_id <referência>: imprime o id do post; sai 1 se a
# referência não é da rede falsa.
ref_id() {
  case $1 in
    https://falso.local/posts/*)
      local id=${1##*/}
      if [ -n "$id" ]; then
        printf '%s\n' "$id"
        return 0
      fi
      ;;
  esac
  return 1
}

# forma_ref <alvo>: 0 se o alvo tem a forma de referência
# (uma URL). Referência de outra rede, ou de post que não
# existe nesta, é referência sem post correspondente —
# ERR_DRIVER_ALVO, nunca "malformado": malformado é o que
# não é nem corpus_id nem URL.
forma_ref() {
  case $1 in
    *://*) return 0 ;;
    *) return 1 ;;
  esac
}

# resolve_de <autor> <corpus_id> <com-apagado>: imprime o id
# do post mais recente daquele autor com aquele corpus; o
# terceiro argumento diz se tombstone também resolve (1) ou
# só post vivo (0). Sai 1 sem post correspondente.
resolve_de() {
  local autor=$1 corpus=$2 com_apagado=$3
  local melhor="" meta_arq id
  for meta_arq in "$REDE/posts"/*.meta; do
    [ -e "$meta_arq" ] || continue
    id=${meta_arq##*/}
    id=${id%.meta}
    [ "$(meta "$id" autor)" = "$autor" ] || continue
    [ "$(meta "$id" corpus)" = "$corpus" ] || continue
    if [ "$com_apagado" != "1" ] && post_apagado "$id"; then
      continue
    fi
    melhor=$id
  done
  if [ -n "$melhor" ]; then
    printf '%s\n' "$melhor"
    return 0
  fi
  return 1
}

# resolve_alvo <alvo> <modo>: resolve o <post> de uma
# operação e imprime o id. Modos, conforme a tabela de
# referências da SPEC:
#   par      corpus_id → post vivo do par; referência → o
#            post exato, vivo (curtir, repostar, responder);
#   contagem corpus_id → post vivo da usuária; referência →
#            o post exato, vivo, de qualquer autor — a
#            contagem é fato da rede (curtidas, reposts);
#   deletar  corpus_id → post da usuária, tombstone
#            incluído (deletar o já deletado é sucesso);
#            referência → o post exato, se for da usuária.
# Alvo malformado é ERR_DRIVER_INTERFACE; bem-formado sem
# post correspondente é ERR_DRIVER_ALVO.
resolve_alvo() {
  local alvo=$1 modo=$2 id=""
  if corpus_formado "$alvo"; then
    case $modo in
      par) id=$(resolve_de "$PAR" "$alvo" 0) || true ;;
      contagem) id=$(resolve_de "$USUARIA" "$alvo" 0) || true ;;
      deletar) id=$(resolve_de "$USUARIA" "$alvo" 1) || true ;;
    esac
    if [ -z "$id" ]; then
      erro ERR_DRIVER_ALVO "corpus $alvo sem post correspondente observável"
    fi
    printf '%s\n' "$id"
    return 0
  fi
  if forma_ref "$alvo"; then
    id=$(ref_id "$alvo") \
      || erro ERR_DRIVER_ALVO "referência sem post correspondente: $alvo"
    if ! post_existe "$id"; then
      erro ERR_DRIVER_ALVO "referência sem post correspondente: $alvo"
    fi
    if [ "$modo" != "deletar" ] && post_apagado "$id"; then
      erro ERR_DRIVER_ALVO "post apagado não é alvo observável: $alvo"
    fi
    if [ "$modo" = "deletar" ] && [ "$(meta "$id" autor)" != "$USUARIA" ]; then
      erro ERR_DRIVER_ALVO "deletar é de post próprio; a referência é do par: $alvo"
    fi
    printf '%s\n' "$id"
    return 0
  fi
  erro ERR_DRIVER_INTERFACE "alvo malformado (nem corpus_id nem referência): $alvo"
}

# conta_marcas <pasta> <id>: quantos handles marcaram o
# post — curtidas e reposts contam assim, um arquivo por
# handle na pasta da marca (é o que faz a ação repetida não
# duplicar a contagem).
conta_marcas() {
  local n=0 f
  for f in "$REDE/$1/$2"/*; do
    [ -e "$f" ] || continue
    n=$((n + 1))
  done
  printf '%s\n' "$n"
}

# publica <corpus_id> <resposta_a>: cria o post na rede e
# imprime a referência. O item do corpus já foi conferido.
publica() {
  local corpus=$1 resposta_a=$2
  local arquivo
  arquivo=$(corpus_arquivo "$corpus") \
    || erro ERR_DRIVER_CORPUS "item $corpus ilegível em $CORPUS_DIR"

  local primeira cw="" corpo
  primeira=$(head -n 1 "$arquivo")
  case $primeira in
    "CW: "*)
      cw=${primeira#CW: }
      if [ -z "$(sed -n '2p' "$arquivo")" ]; then
        corpo=$(tail -n +3 "$arquivo")
      else
        corpo=$(tail -n +2 "$arquivo")
      fi
      ;;
    *)
      corpo=$(cat "$arquivo")
      ;;
  esac
  corpo=$(printf '%s' "$corpo" | sed "s/{{run_id}}/$RUN_ID/g")

  local midia=""
  if [ -f "$CORPUS_DIR/$corpus.png" ]; then
    midia=$corpus.png
  fi

  local n=0
  if [ -f "$REDE/contador" ]; then
    n=$(cat "$REDE/contador")
  fi
  n=$((n + 1))
  printf '%s\n' "$n" >"$REDE/contador"
  local id=p$n

  {
    printf 'autor=%s\n' "$USUARIA"
    printf 'corpus=%s\n' "$corpus"
    printf 'resposta_a=%s\n' "$resposta_a"
    printf 'apagado=0\n'
    printf 'cw=%s\n' "$cw"
    printf 'midia=%s\n' "$midia"
  } >"$REDE/posts/$id.meta"
  printf '%s\n' "$corpo" >"$REDE/posts/$id.txt"
  if [ -f "$CORPUS_DIR/$corpus.alt.txt" ]; then
    cp "$CORPUS_DIR/$corpus.alt.txt" "$REDE/posts/$id.alt"
  fi

  referencia "$id"
}

# ----------------------------------------------------------------
# Operações
# ----------------------------------------------------------------

op_capacidades() {
  printf '%s\n' seguir postar responder curtir repostar \
    bloquear deletar "recebeu?" seguidoras seguindo curtidas \
    reposts "sumiu?"
}

exige_args() {
  if [ "$1" -ne "$2" ]; then
    erro ERR_DRIVER_INTERFACE "operação $3 espera $2 argumento(s), vieram $1"
  fi
}

OP=${1:-}
if [ -z "$OP" ]; then
  erro ERR_DRIVER_INTERFACE "operação ausente"
fi
shift

case $OP in
  capacidades)
    exige_args "$#" 0 "$OP"
    op_capacidades
    ;;
  seguir)
    exige_args "$#" 1 "$OP"
    mkdir -p "$REDE/seguidos/$USUARIA"
    : >"$REDE/seguidos/$USUARIA/$1"
    ;;
  bloquear)
    exige_args "$#" 1 "$OP"
    mkdir -p "$REDE/bloqueios/$USUARIA"
    : >"$REDE/bloqueios/$USUARIA/$1"
    ;;
  postar)
    exige_args "$#" 1 "$OP"
    corpus_formado "$1" \
      || erro ERR_DRIVER_INTERFACE "corpus_id malformado: $1"
    corpus_arquivo "$1" >/dev/null \
      || erro ERR_DRIVER_CORPUS "corpus_id sem item no corpus: $1"
    publica "$1" ""
    ;;
  responder)
    exige_args "$#" 2 "$OP"
    corpus_formado "$2" \
      || erro ERR_DRIVER_INTERFACE "corpus_id malformado: $2"
    corpus_arquivo "$2" >/dev/null \
      || erro ERR_DRIVER_CORPUS "corpus_id sem item no corpus: $2"
    ALVO_ID=$(resolve_alvo "$1" par) || exit $?
    publica "$2" "$(referencia "$ALVO_ID")"
    ;;
  curtir)
    exige_args "$#" 1 "$OP"
    ALVO_ID=$(resolve_alvo "$1" par) || exit $?
    mkdir -p "$REDE/curtidas/$ALVO_ID"
    : >"$REDE/curtidas/$ALVO_ID/$USUARIA"
    ;;
  repostar)
    exige_args "$#" 1 "$OP"
    ALVO_ID=$(resolve_alvo "$1" par) || exit $?
    mkdir -p "$REDE/reposts/$ALVO_ID"
    : >"$REDE/reposts/$ALVO_ID/$USUARIA"
    ;;
  deletar)
    exige_args "$#" 1 "$OP"
    ALVO_ID=$(resolve_alvo "$1" deletar) || exit $?
    sed -i 's/^apagado=.*/apagado=1/' "$REDE/posts/$ALVO_ID.meta"
    ;;
  "recebeu?")
    exige_args "$#" 1 "$OP"
    if corpus_formado "$1"; then
      ID=$(resolve_de "$PAR" "$1" 1) || exit 1
    elif forma_ref "$1"; then
      ID=$(ref_id "$1") \
        || erro ERR_DRIVER_ALVO "referência sem post correspondente: $1"
      post_existe "$ID" \
        || erro ERR_DRIVER_ALVO "referência sem post correspondente: $1"
    else
      erro ERR_DRIVER_INTERFACE "alvo malformado (nem corpus_id nem referência): $1"
    fi
    if observavel "$ID"; then
      referencia "$ID"
      exit 0
    fi
    exit 1
    ;;
  "sumiu?")
    exige_args "$#" 1 "$OP"
    if corpus_formado "$1"; then
      ID=$(resolve_de "$PAR" "$1" 1) \
        || ID=$(resolve_de "$USUARIA" "$1" 1) \
        || erro ERR_DRIVER_ALVO "corpus $1 sem post conhecido (nem do par, nem próprio)"
    elif forma_ref "$1"; then
      ID=$(ref_id "$1") \
        || erro ERR_DRIVER_ALVO "referência sem post correspondente: $1"
      post_existe "$ID" \
        || erro ERR_DRIVER_ALVO "referência sem post correspondente: $1"
    else
      erro ERR_DRIVER_INTERFACE "alvo malformado (nem corpus_id nem referência): $1"
    fi
    if post_apagado "$ID"; then
      exit 0
    fi
    exit 1
    ;;
  seguidoras)
    exige_args "$#" 0 "$OP"
    for d in "$REDE"/seguidos/*/; do
      [ -d "$d" ] || continue
      if [ -f "$d$USUARIA" ]; then
        basename "${d%/}"
      fi
    done
    ;;
  seguindo)
    exige_args "$#" 0 "$OP"
    for f in "$REDE/seguidos/$USUARIA"/*; do
      [ -e "$f" ] || continue
      basename "$f"
    done
    ;;
  curtidas)
    exige_args "$#" 1 "$OP"
    ALVO_ID=$(resolve_alvo "$1" contagem) || exit $?
    conta_marcas curtidas "$ALVO_ID"
    ;;
  reposts)
    exige_args "$#" 1 "$OP"
    ALVO_ID=$(resolve_alvo "$1" contagem) || exit $?
    conta_marcas reposts "$ALVO_ID"
    ;;
  *)
    erro ERR_DRIVER_INTERFACE "operação desconhecida: $OP"
    ;;
esac
