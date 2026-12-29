#!/usr/bin/env bash
# driver.sh — driver do Lemmy: implementa o contrato
# de driver (SPEC-001, seção «Contrato de driver»,
# ticket #4) contra a API do Lemmy, sempre pela API,
# nunca por clique em UI. O Lemmy é SUT desta bancada
# (tested server). O desenho da peça é docs/lemmy.md
# (tickets #126/#130); o mapa da superfície real está
# no ticket #126 (comentário 30361), conferido na
# fonte da tag 0.19.22.
#
# Contexto do contrato (garantido por quem chama — o
# runner, ou a suíte via as funções de lado):
#   E2E_RUN_ID    id da rodada; substitui o marcador
#                 {{run_id}} do corpus na publicação.
#   E2E_USUARIA   handle da usuária padrão deste lado.
#   E2E_PAR       handle da usuária padrão do outro lado.
#   E2E_CORPUS_DIR caminho do corpus versionado; sem ele,
#                 vale o corpus/ deste repo.
#
# Configuração própria deste driver (do chamador, nunca
# valor em arquivo versionado — ver env.example ao lado):
#   E2E_LEMMY_URL    base da instância (https://tested.local
#                  como SUT, https://probe.local como
#                  contraparte). É saída do provisionamento
#                  e NÃO tem padrão: sem ela, toda operação
#                  que fala com o software é
#                  ERR_DRIVER_INTERFACE nomeado — presumir
#                  tested.local em silêncio esconderia a
#                  fiação errada justamente na rodada de
#                  papéis trocados.
#   E2E_LEMMY_TOKEN  o JWT da usuária padrão (o
#                  provisionamento o recebe na resposta do
#                  register e grava no .env da rodada). A
#                  API do Lemmy é REST JSON em /api/v3/…
#                  com o JWT em Authorization: Bearer — a
#                  forma que a linha 0.19.22 aceita. Sem
#                  ele, toda operação que fala com o
#                  software é ERR_DRIVER_INTERFACE: é erro
#                  de quem chamou, não do software.
#   E2E_LEMMY_CURL   o comando HTTP (padrão curl). É a
#                  costura por onde os testes offline
#                  injetam o stub da API
#                  (tests/stubs/lemmy-curl.sh).
#   E2E_LEMMY_ESTADO diretório de estado local do driver
#                  (padrão: um por rodada em
#                  ${TMPDIR:-/tmp}, nomeado pelo
#                  E2E_RUN_ID). Guarda os posts e
#                  comentários que este lado publicou ou
#                  observou (id, referência, corpus, autor,
#                  apagado, tipo, raiz), a comunidade
#                  resolvida e os bloqueios que fez: é a
#                  memória que `deletar` idempotente e
#                  `sumiu?` sobre item conhecido exigem —
#                  quem confirma o fato é sempre a API, o
#                  estado só diz quais itens são
#                  conhecidos.
#   E2E_LEMMY_COMUNIDADE nome da comunidade fixa da
#                  rodada (padrão bancada): é
#                  configuração do harness (o
#                  provisionamento a cria), resolvida por
#                  nome e cacheada no estado. Todo post
#                  deste driver nasce dentro dela — é a
#                  comunidade que distribui.
#   E2E_LEMMY_TIMEOUT_HTTP segundos por chamada HTTP
#                  (padrão 30).
#
# JSON é lido com jq, ferramenta da camada shell; sem ele
# o driver erra ERR_DRIVER_INTERFACE na primeira chamada
# que precisa falar com o software — não improvisa parser.
#
# Precisões do software real (docs/lemmy.md):
# - A DECLARAÇÃO É DE 8 DAS 13 OPERAÇÕES: seguir Person,
#   repostar, seguidoras, seguindo e reposts NÃO têm
#   superfície — o produto não modela a usuária como nó
#   social; modela a comunidade. As 5 respondem
#   ERR_DRIVER_NAO_SUPORTADO nomeado, com a raiz dita.
# - POSTAR EXIGE TÍTULO (o R4 do mapa): todo post é Page
#   com `name` obrigatório e o corpus é texto corrido. A
#   forma deste driver: o título é a PRIMEIRA LINHA do
#   corpo (espaços colapsados, corte em 200 caracteres —
#   o teto do campo), e a comparação de conteúdo mora no
#   `body`.
# - CURTIR É VOTO: `curtir` é o like de score 1, e a
#   contagem de `curtidas` é o counts.UPVOTES — nunca o
#   score, que é up − down (com downvote no site, ler o
#   score é ler outra coisa).
# - BLOQUEAR É SÓ LOCAL: o user/block esconde o conteúdo
#   pra quem bloqueou e NÃO federa (o Block do documento
#   de federação do produto é moderação). O driver
#   declara a operação com a divergência nomeada e
#   mantém o corte local de observação.
# - MÍDIA COM ALT_TEXT: o upload é POST
#   /api/v3/image/upload (multipart) e o post nasce com
#   `url` = a URL da imagem e `alt_text` — o campo existe
#   na struct de criação.
# - P4 NÃO TEM CW: não há texto de aviso no post do
#   Lemmy (o vizinho `nsfw` é booleano sem texto).
#   `postar`/`responder` do P4 respondem
#   ERR_DRIVER_NAO_SUPORTADO nomeado POR ITEM — postar
#   perdendo o aviso seria fingir.
# - A RESOLUÇÃO DO POST AVULSO DO PAR É A FRONTEIRA: o
#   resolve_object resolve o que tem contexto de
#   comunidade e responde couldnt_find_object pro post
#   avulso de Person sem comunidade — post de pessoa sem
#   comunidade não é ingerido, por desenho. O driver
#   carrega o nome do produto no ERR_DRIVER_ALVO dele.
# - A referência de um post é o `ap_id` que a API
#   devolve; sem ele, a forma https://<domínio>/post/<id>
#   (comentário: …/comment/<id>) — a URL que o próprio
#   produto serve como endereço do objeto.
# - `recebeu?` de corpus procura nas listagens DA
#   COMUNIDADE (posts e comentários), casando autor e
#   conteúdo normalizado: é lá que mora o que a
#   comunidade distribui e o que respondem nela.
# - Os erros leem o NOME do produto (.error do corpo
#   JSON) além do status HTTP: é ele que distingue o
#   couldnt_find_object do erro genérico.

set -u

RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
USUARIA=${E2E_USUARIA:-}
PAR=${E2E_PAR:-}
RUN_ID=${E2E_RUN_ID:-sem-run-id}
CORPUS_DIR=${E2E_CORPUS_DIR:-$RAIZ/corpus}
URL=${E2E_LEMMY_URL:-}
URL=${URL%/}
TOKEN=${E2E_LEMMY_TOKEN:-}
CURL=${E2E_LEMMY_CURL:-curl}
ESTADO=${E2E_LEMMY_ESTADO:-${TMPDIR:-/tmp}/e2e-lemmy-$RUN_ID}
COMUNIDADE_NOME=${E2E_LEMMY_COMUNIDADE:-bancada}
DOMINIO_PROPRIO=${URL#*://}
DOMINIO_PROPRIO=${DOMINIO_PROPRIO%%/*}
T_PROP=${E2E_TIMEOUT_PROPAGACAO:-120}
export E2E_ESPERA_INTERVALO=${E2E_INTERVALO_PROPAGACAO:-1}

erro() {
  printf '%s: %s\n' "$1" "$2" >&2
  exit 2
}

if [ -z "$USUARIA" ] || [ -z "$PAR" ]; then
  erro ERR_DRIVER_INTERFACE "contexto ausente: E2E_USUARIA e E2E_PAR são garantidos por quem chama"
fi

mkdir -p "$ESTADO"
POSTS_TSV=$ESTADO/posts.tsv
BLOQUEIOS_TXT=$ESTADO/bloqueios.txt
touch "$POSTS_TSV" "$BLOQUEIOS_TXT"

# A régua de comparação de conteúdo e as esperas
# nomeadas são da lib do instrumento (uma só, pra
# driver e provisionamento não divergirem).
# shellcheck source=../../lib/texto.sh
. "$RAIZ/lib/texto.sh"
# shellcheck source=../../lib/esperar.sh
. "$RAIZ/lib/esperar.sh"

# ----------------------------------------------------------------
# HTTP e JSON
# ----------------------------------------------------------------

HTTP_COD=""
HTTP_CORPO=""
HTTP_ERRO=""

http() {
  # http <metodo> <caminho> [corpo-json]: uma chamada
  # na API REST do produto, com o JWT em
  # Authorization: Bearer. Preenche HTTP_COD,
  # HTTP_CORPO e HTTP_ERRO (o .error do produto, ""
  # sem erro). Transporte que falha é
  # ERR_DRIVER_SEM_RESPOSTA, aqui mesmo. Quem chama
  # julga o código (trata_cod, ou a leitura direta
  # nos caminhos de resolução, onde o 404 nomeado é
  # resposta, não exceção).
  local metodo=$1 caminho=$2 corpo=${3:-}
  command -v jq >/dev/null 2>&1 \
    || erro ERR_DRIVER_INTERFACE "jq ausente: o driver lê JSON com jq (docs/lemmy.md)"
  local resp
  if [ -n "$corpo" ]; then
    resp=$("$CURL" -sS --max-time "${E2E_LEMMY_TIMEOUT_HTTP:-30}" \
      -X "$metodo" "$URL$caminho" \
      -H 'Content-Type: application/json' \
      -H "Authorization: Bearer $TOKEN" \
      --data "$corpo" -w '|HTTP:%{http_code}') \
      || erro ERR_DRIVER_SEM_RESPOSTA "transporte falhou em $metodo $caminho"
  else
    resp=$("$CURL" -sS --max-time "${E2E_LEMMY_TIMEOUT_HTTP:-30}" \
      -X "$metodo" "$URL$caminho" \
      -H "Authorization: Bearer $TOKEN" \
      -w '|HTTP:%{http_code}') \
      || erro ERR_DRIVER_SEM_RESPOSTA "transporte falhou em $metodo $caminho"
  fi
  HTTP_COD=${resp##*|HTTP:}
  HTTP_CORPO=${resp%|HTTP:*}
  HTTP_ERRO=$(printf '%s' "$HTTP_CORPO" \
    | jq -r '.error // ""' 2>/dev/null || true)
}

http_upload() {
  # http_upload <arquivo>: o POST multipart do
  # /api/v3/image/upload (o proxy do pictrs) — o JWT
  # vai no header, o arquivo no campo images[].
  # Preenche HTTP_COD/HTTP_CORPO/HTTP_ERRO como o
  # http.
  local arquivo=$1 resp
  resp=$("$CURL" -sS --max-time "${E2E_LEMMY_TIMEOUT_HTTP:-30}" \
    -X POST "$URL/api/v3/image/upload" \
    -H "Authorization: Bearer $TOKEN" \
    -F "images[]=@$arquivo" -w '|HTTP:%{http_code}') \
    || erro ERR_DRIVER_SEM_RESPOSTA "transporte falhou no upload da imagem"
  HTTP_COD=${resp##*|HTTP:}
  HTTP_CORPO=${resp%|HTTP:*}
  HTTP_ERRO=$(printf '%s' "$HTTP_CORPO" \
    | jq -r '.error // ""' 2>/dev/null || true)
}

trata_cod() {
  # trata_cod: o código da última chamada tem que ser 2xx;
  # 401/403 é autenticação, o resto é estado — sempre com
  # o nome do produto na mensagem, quando ele vem.
  case $HTTP_COD in
    2*) return 0 ;;
    401 | 403)
      erro ERR_DRIVER_AUTENTICACAO "credencial recusada (HTTP $HTTP_COD${HTTP_ERRO:+, erro do produto: $HTTP_ERRO})"
      ;;
    *)
      erro ERR_DRIVER_ESTADO "HTTP $HTTP_COD${HTTP_ERRO:+ (erro do produto: $HTTP_ERRO)}: $(printf '%s' "$HTTP_CORPO" | head -c 200)"
      ;;
  esac
}

jq_r() {
  # jq_r <filtro>: lê o filtro do HTTP_CORPO.
  printf '%s' "$HTTP_CORPO" | jq -r "$1" 2>/dev/null || true
}

exige_config() {
  if [ -z "$URL" ]; then
    erro ERR_DRIVER_INTERFACE "E2E_LEMMY_URL não definida (rode pelo provisionamento)"
  fi
  if [ -z "$TOKEN" ]; then
    erro ERR_DRIVER_INTERFACE "configuração ausente: E2E_LEMMY_TOKEN (ver env.example deste driver)"
  fi
}

# ----------------------------------------------------------------
# Estado local do driver
# ----------------------------------------------------------------
# posts.tsv: id <TAB> referência <TAB> corpus <TAB> autor
# <TAB> apagado(0|1) <TAB> tipo(post|comentario) <TAB>
# raiz (o id do post, pros comentários), uma linha por
# item conhecido — publicado por este lado ou observado
# nas listagens/resoluções.

estado_registra() {
  # estado_registra <id> <ref> <corpus> <autor>
  # <apagado> <tipo> <raiz>
  local id=$1
  awk -F '\t' -v id="$id" '$1 != id' "$POSTS_TSV" >"$POSTS_TSV.tmp"
  printf '%s\t%s\t%s\t%s\t%s\t%s\t%s\n' \
    "$1" "$2" "$3" "$4" "$5" "$6" "$7" \
    >>"$POSTS_TSV.tmp"
  mv "$POSTS_TSV.tmp" "$POSTS_TSV"
}

estado_por_id() {
  awk -F '\t' -v id="$1" '$1 == id {linha = $0} END {print linha}' \
    "$POSTS_TSV"
}

estado_por_ref() {
  awk -F '\t' -v ref="$1" '$2 == ref {linha = $0} END {print linha}' \
    "$POSTS_TSV"
}

estado_por_corpus() {
  # estado_por_corpus <autor> <corpus>: o item
  # conhecido mais recente daquele autor com aquele
  # corpus.
  awk -F '\t' -v a="$1" -v c="$2" \
    '$4 == a && $3 == c {linha = $0} END {print linha}' "$POSTS_TSV"
}

estado_campo() {
  # estado_campo <linha> <n>: o campo n da linha de estado.
  printf '%s' "$1" | cut -f "$2"
}

bloqueado_por_nos() {
  grep -qxF "$1" "$BLOQUEIOS_TXT"
}

# ----------------------------------------------------------------
# Corpus
# ----------------------------------------------------------------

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

corpus_arquivo() {
  local arq=$CORPUS_DIR/$1.txt
  if [ -f "$arq" ] && [ -r "$arq" ]; then
    printf '%s\n' "$arq"
    return 0
  fi
  return 1
}

CORPUS_CW=""
CORPUS_CORPO=""
corpus_partes() {
  # corpus_partes <id>: separa o item em CORPUS_CW (o
  # aviso do P4, "" nos demais) e CORPUS_CORPO (o texto
  # publicável, com o marcador da rodada já
  # substituído) — a mesma leitura que o driver falso
  # faz.
  local arquivo primeira
  arquivo=$(corpus_arquivo "$1") \
    || erro ERR_DRIVER_CORPUS "item $1 ilegível em $CORPUS_DIR"
  primeira=$(head -n 1 "$arquivo")
  CORPUS_CW=""
  case $primeira in
    "CW: "*)
      CORPUS_CW=${primeira#CW: }
      if [ -z "$(sed -n '2p' "$arquivo")" ]; then
        CORPUS_CORPO=$(tail -n +3 "$arquivo")
      else
        CORPUS_CORPO=$(tail -n +2 "$arquivo")
      fi
      ;;
    *)
      CORPUS_CORPO=$(cat "$arquivo")
      ;;
  esac
  CORPUS_CORPO=${CORPUS_CORPO//\{\{run_id\}\}/$RUN_ID}
}

exige_sem_cw() {
  # exige_sem_cw <id>: o item com CW não tem
  # superfície fiel neste produto (não há texto de
  # aviso; o nsfw booleano não é CW) — a resposta é
  # o NÃO SUPORTADO nomeado POR ITEM, nunca postar
  # perdendo o aviso em silêncio.
  if [ -n "$CORPUS_CW" ]; then
    erro ERR_DRIVER_NAO_SUPORTADO "o item $1 tem aviso (CW: $CORPUS_CW) e o Lemmy não tem campo de aviso com texto — o vizinho nsfw é booleano sem texto, e postar perdendo o aviso seria fingir (docs/lemmy.md)"
  fi
}

titulo_de() {
  # titulo_de <corpo>: a forma do R4 — a primeira
  # linha do corpo, espaços colapsados, corte em 200
  # caracteres (o teto do campo name no produto).
  printf '%s' "$1" | head -n 1 \
    | tr -s '[:space:]' ' ' \
    | sed -e 's/^ //' -e 's/ $//' | cut -c1-200
}

# ----------------------------------------------------------------
# A comunidade e a resolução de itens
# ----------------------------------------------------------------

COMUNIDADE_ID=""
comunidade_id() {
  # comunidade_id: o id da comunidade fixa,
  # resolvida por nome e cacheada no estado (é
  # configuração do harness, não descoberta).
  if [ -z "$COMUNIDADE_ID" ] \
    && [ -f "$ESTADO/comunidade.id" ]; then
    COMUNIDADE_ID=$(cat "$ESTADO/comunidade.id")
  fi
  if [ -z "$COMUNIDADE_ID" ]; then
    http GET "/api/v3/community?name=$COMUNIDADE_NOME"
    trata_cod
    COMUNIDADE_ID=$(jq_r '.community_view.community.id // ""')
    if [ -z "$COMUNIDADE_ID" ]; then
      erro ERR_DRIVER_ESTADO "a comunidade $COMUNIDADE_NOME não resolveu nesta instância (o provisionamento a cria; docs/lemmy.md)"
    fi
    printf '%s\n' "$COMUNIDADE_ID" >"$ESTADO/comunidade.id"
  fi
  printf '%s\n' "$COMUNIDADE_ID"
}

handle_de_actor() {
  # handle_de_actor <actor_id>: o handle completo
  # de uma URL de ator (…/u/<nome> ou …/users/<nome>).
  local a=${1#*://} dom nome
  dom=${a%%/*}
  nome=${a##*/}
  printf '%s@%s\n' "$nome" "$dom"
}

# Os campos do alvo resolvido, preenchidos pelas
# resoluções abaixo.
ALVO_ID=""
ALVO_REF=""
ALVO_TIPO=""
ALVO_AUTOR=""
ALVO_RAIZ=""

alvo_do_estado() {
  # alvo_do_estado <linha>: preenche os ALVO_* de
  # uma linha do estado.
  ALVO_ID=$(estado_campo "$1" 1)
  ALVO_REF=$(estado_campo "$1" 2)
  ALVO_AUTOR=$(estado_campo "$1" 4)
  ALVO_TIPO=$(estado_campo "$1" 6)
  ALVO_RAIZ=$(estado_campo "$1" 7)
}

alvo_da_view_post() {
  # alvo_da_view_post <post_view-json> <corpus>: preenche
  # os ALVO_* de um PostView e o registra no estado.
  local view=$1 corpus=${2:-}
  ALVO_ID=$(printf '%s' "$view" | jq -r '.post.id')
  ALVO_REF=$(printf '%s' "$view" | jq -r '.post.ap_id')
  ALVO_AUTOR=$(handle_de_actor \
    "$(printf '%s' "$view" | jq -r '.creator.actor_id')")
  ALVO_TIPO=post
  ALVO_RAIZ=""
  estado_registra "$ALVO_ID" "$ALVO_REF" "$corpus" \
    "$ALVO_AUTOR" 0 post ""
}

alvo_da_view_comentario() {
  # alvo_da_view_comentario <comment_view-json>
  # <corpus>: idem, de um CommentView.
  local view=$1 corpus=${2:-}
  ALVO_ID=$(printf '%s' "$view" | jq -r '.comment.id')
  ALVO_REF=$(printf '%s' "$view" | jq -r '.comment.ap_id')
  ALVO_AUTOR=$(handle_de_actor \
    "$(printf '%s' "$view" | jq -r '.creator.actor_id')")
  ALVO_TIPO=comentario
  ALVO_RAIZ=$(printf '%s' "$view" | jq -r '.comment.post_id')
  estado_registra "$ALVO_ID" "$ALVO_REF" "$corpus" \
    "$ALVO_AUTOR" 0 comentario "$ALVO_RAIZ"
}

busca_listagem_posts() {
  # busca_listagem_posts <autor> <texto-normalizado>:
  # imprime o PostView (uma linha JSON) do post
  # daquele autor nas listagens da comunidade com o
  # conteúdo casando, e sai 0; sai 1 sem
  # correspondente. É a observação do que a
  # comunidade distribui.
  local autor=$1 esperado=$2 cid view pid corpo quem
  cid=$(comunidade_id)
  http GET "/api/v3/post/list?community_id=$cid&limit=50"
  [ "$HTTP_COD" = "200" ] || return 1
  for pid in $(printf '%s' "$HTTP_CORPO" \
    | jq -r '.posts[].post.id'); do
    view=$(printf '%s' "$HTTP_CORPO" | jq -c \
      --argjson id "$pid" \
      '.posts[] | select(.post.id == $id)')
    quem=$(handle_de_actor \
      "$(printf '%s' "$view" | jq -r '.creator.actor_id')")
    [ "$quem" = "$autor" ] || continue
    corpo=$(printf '%s' "$view" | jq -r '.post.body // ""')
    if [ "$(printf '%s' "$corpo" | normaliza_texto)" \
      = "$esperado" ]; then
      printf '%s\n' "$view"
      return 0
    fi
  done
  return 1
}

busca_listagem_comentarios() {
  # busca_listagem_comentarios <autor>
  # <texto-normalizado>: idem, pros comentários da
  # comunidade.
  local autor=$1 esperado=$2 cid view kid corpo quem
  cid=$(comunidade_id)
  http GET "/api/v3/comment/list?community_id=$cid&limit=50"
  [ "$HTTP_COD" = "200" ] || return 1
  for kid in $(printf '%s' "$HTTP_CORPO" \
    | jq -r '.comments[].comment.id'); do
    view=$(printf '%s' "$HTTP_CORPO" | jq -c \
      --argjson id "$kid" \
      '.comments[] | select(.comment.id == $id)')
    quem=$(handle_de_actor \
      "$(printf '%s' "$view" | jq -r '.creator.actor_id')")
    [ "$quem" = "$autor" ] || continue
    corpo=$(printf '%s' "$view" \
      | jq -r '.comment.content // ""')
    if [ "$(printf '%s' "$corpo" | normaliza_texto)" \
      = "$esperado" ]; then
      printf '%s\n' "$view"
      return 0
    fi
  done
  return 1
}

resolve_ref() {
  # resolve_ref <referência>: resolve a referência
  # pelo resolve_object (a superfície de resolução
  # do produto: o GET com o q codificado na query —
  # a rota é só GET na tabela de rotas da tag; o
  # POST respondeu HTTP 405 ao vivo, ticket #139)
  # e preenche os ALVO_* — registrando
  # no estado. A fronteira medida mora aqui: o que
  # o produto não ingere (o post avulso de Person
  # sem comunidade) volta couldnt_find_object, e o
  # driver o carrega no ERR_DRIVER_ALVO.
  http GET "/api/v3/resolve_object?q=$(jq -rn \
    --arg q "$1" '$q | @uri')"
  if [ "$HTTP_COD" != "200" ]; then
    erro ERR_DRIVER_ALVO "a referência $1 não resolveu nesta instância (HTTP $HTTP_COD${HTTP_ERRO:+, erro do produto: $HTTP_ERRO})"
  fi
  if [ "$(jq_r '.post | type')" = "object" ]; then
    alvo_da_view_post "$(jq_r '.post')" ""
  elif [ "$(jq_r '.comment | type')" = "object" ]; then
    alvo_da_view_comentario "$(jq_r '.comment')" ""
  else
    erro ERR_DRIVER_ALVO "a referência $1 resolveu pra algo que não é post nem comentário"
  fi
}

resolve_corpus_par() {
  # resolve_corpus_par <corpus>: o item DO PAR com
  # aquele corpus — do estado, ou das listagens da
  # comunidade (posts, depois comentários). Sem
  # observação nenhuma, ERR_DRIVER_ALVO nomeado.
  local linha view
  linha=$(estado_por_corpus "$PAR" "$1")
  if [ -n "$linha" ]; then
    alvo_do_estado "$linha"
    return 0
  fi
  corpus_partes "$1"
  local esperado
  esperado=$(printf '%s' "$CORPUS_CORPO" | normaliza_texto)
  if view=$(busca_listagem_posts "$PAR" "$esperado"); then
    alvo_da_view_post "$view" "$1"
    return 0
  fi
  if view=$(busca_listagem_comentarios "$PAR" "$esperado"); then
    alvo_da_view_comentario "$view" "$1"
    return 0
  fi
  erro ERR_DRIVER_ALVO "nenhum post ou comentário de $PAR com o corpus $1 foi observado nas listagens da comunidade $COMUNIDADE_NOME"
}

resolve_corpus_proprio() {
  # resolve_corpus_proprio <corpus>: o item
  # PRÓPRIO com aquele corpus — do estado, ou das
  # listagens da comunidade (posts, depois
  # comentários) com a autoria da própria usuária.
  # É a resolução das contagens do contrato
  # (curtidas/reposts, SPEC-001 § Referências de
  # post: em deletar, curtidas e reposts, o
  # corpus_id é o post próprio; em curtir,
  # repostar e responder, o do par) — o molde
  # "proprio" dos drivers do GtS e do Misskey. A
  # correção é do filho B (#131): o curtidas
  # resolvia pelo par, e a primeira confirmação do
  # passo 5 da linha padrão (a contagem de votos
  # do P1 da própria bia) morria ERR_DRIVER_ALVO.
  # Sem observação nenhuma, ERR_DRIVER_ALVO
  # nomeado.
  local linha view
  linha=$(estado_por_corpus "$USUARIA" "$1")
  if [ -n "$linha" ]; then
    alvo_do_estado "$linha"
    return 0
  fi
  corpus_partes "$1"
  local esperado
  esperado=$(printf '%s' "$CORPUS_CORPO" | normaliza_texto)
  if view=$(busca_listagem_posts "$USUARIA" "$esperado"); then
    alvo_da_view_post "$view" "$1"
    return 0
  fi
  if view=$(busca_listagem_comentarios "$USUARIA" "$esperado"); then
    alvo_da_view_comentario "$view" "$1"
    return 0
  fi
  erro ERR_DRIVER_ALVO "nenhum post ou comentário próprio com o corpus $1 foi observado nas listagens da comunidade $COMUNIDADE_NOME"
}

resolve_alvo() {
  # resolve_alvo <alvo>: corpus (o item do par, o
  # uso do contrato) ou referência (do estado, ou
  # pelo resolve_object). Preenche os ALVO_*.
  local linha
  if corpus_formado "$1"; then
    resolve_corpus_par "$1"
    return 0
  fi
  case $1 in
    http://* | https://*) ;;
    *)
      erro ERR_DRIVER_INTERFACE "alvo malformado: '$1' (esperado um corpus P<n> ou uma referência http)"
      ;;
  esac
  linha=$(estado_por_ref "$1")
  if [ -n "$linha" ]; then
    alvo_do_estado "$linha"
    return 0
  fi
  resolve_ref "$1"
}

# ----------------------------------------------------------------
# As operações declaradas
# ----------------------------------------------------------------

op_capacidades() {
  printf '%s\n' postar responder curtir bloquear \
    deletar "recebeu?" curtidas "sumiu?"
}

op_postar() {
  local id=$1
  corpus_partes "$id"
  exige_sem_cw "$id"
  exige_config
  local cid corpo_json url_img="" alt=""
  cid=$(comunidade_id)
  if [ -f "$CORPUS_DIR/$id.png" ]; then
    http_upload "$CORPUS_DIR/$id.png"
    trata_cod
    local arquivo_img
    arquivo_img=$(jq_r '.files[0].file // ""')
    if [ -z "$arquivo_img" ]; then
      erro ERR_DRIVER_ESTADO "o upload da imagem do $id não devolveu o arquivo: $(trecho_corpo)"
    fi
    url_img="$URL/pictrs/image/$arquivo_img"
    if [ -f "$CORPUS_DIR/$id.alt.txt" ]; then
      alt=$(cat "$CORPUS_DIR/$id.alt.txt")
    fi
  fi
  corpo_json=$(jq -cn \
    --arg name "$(titulo_de "$CORPUS_CORPO")" \
    --arg body "$CORPUS_CORPO" \
    --argjson cid "$cid" \
    --arg url "$url_img" --arg alt "$alt" \
    '{name: $name, body: $body, community_id: $cid}
     + (if $url != "" then {url: $url} else {} end)
     + (if $alt != "" then {alt_text: $alt} else {} end)')
  http POST /api/v3/post "$corpo_json"
  trata_cod
  local pid ref
  pid=$(jq_r '.post_view.post.id // ""')
  ref=$(jq_r '.post_view.post.ap_id // ""')
  if [ -z "$pid" ]; then
    erro ERR_DRIVER_ESTADO "o postar não devolveu o post: $(trecho_corpo)"
  fi
  [ -n "$ref" ] || ref="$URL/post/$pid"
  estado_registra "$pid" "$ref" "$id" "$USUARIA" 0 post ""
  printf '%s\n' "$ref"
}

trecho_corpo() {
  printf '%s' "$HTTP_CORPO" | head -c 200
}

op_responder() {
  local alvo=$1 id=$2
  corpus_partes "$id"
  exige_sem_cw "$id"
  exige_config
  resolve_alvo "$alvo"
  local post_id pai=""
  if [ "$ALVO_TIPO" = "comentario" ]; then
    post_id=$ALVO_RAIZ
    pai=$ALVO_ID
  else
    post_id=$ALVO_ID
  fi
  local corpo_json
  corpo_json=$(jq -cn \
    --arg content "$CORPUS_CORPO" \
    --argjson post_id "$post_id" \
    --arg pai "$pai" \
    '{content: $content, post_id: $post_id}
     + (if $pai != "" then {parent_id: ($pai | tonumber)} else {} end)')
  http POST /api/v3/comment "$corpo_json"
  trata_cod
  local kid ref
  kid=$(jq_r '.comment_view.comment.id // ""')
  ref=$(jq_r '.comment_view.comment.ap_id // ""')
  if [ -z "$kid" ]; then
    erro ERR_DRIVER_ESTADO "o responder não devolveu o comentário: $(trecho_corpo)"
  fi
  [ -n "$ref" ] || ref="$URL/comment/$kid"
  estado_registra "$kid" "$ref" "$id" "$USUARIA" 0 \
    comentario "$post_id"
  printf '%s\n' "$ref"
}

op_curtir() {
  exige_config
  resolve_alvo "$1"
  if [ "$ALVO_TIPO" = "comentario" ]; then
    http POST /api/v3/comment/like "$(jq -cn \
      --argjson id "$ALVO_ID" \
      '{comment_id: $id, score: 1}')"
  else
    http POST /api/v3/post/like "$(jq -cn \
      --argjson id "$ALVO_ID" \
      '{post_id: $id, score: 1}')"
  fi
  trata_cod
}

op_curtidas() {
  exige_config
  # a contagem é do item PRÓPRIO na forma corpus
  # (a SPEC-001, § Referências de post); na forma
  # referência, o alvo é o da referência
  if corpus_formado "$1"; then
    resolve_corpus_proprio "$1"
  else
    resolve_alvo "$1"
  fi
  if [ "$ALVO_TIPO" = "comentario" ]; then
    http GET "/api/v3/comment?id=$ALVO_ID"
  else
    http GET "/api/v3/post?id=$ALVO_ID"
  fi
  trata_cod
  # a contagem é os UPVOTES, nunca o score (que é
  # up − down): com downvote no site, ler o score
  # é ler outra coisa (docs/lemmy.md)
  local n
  n=$(jq_r '.post_view.counts.upvotes // .comment_view.counts.upvotes // ""')
  if [ -z "$n" ]; then
    erro ERR_DRIVER_ESTADO "a contagem de curtidas não veio na view do item $ALVO_ID"
  fi
  printf '%s\n' "$n"
}

op_bloquear() {
  local handle=$1
  case $handle in
    *@*) ;;
    *)
      erro ERR_DRIVER_INTERFACE "handle malformado: '$handle' (esperado usuária@domínio)"
      ;;
  esac
  exige_config
  http GET "/api/v3/user?username=$handle"
  if [ "$HTTP_COD" = "404" ]; then
    erro ERR_DRIVER_ALVO "a conta $handle não resolveu nesta instância (erro do produto: ${HTTP_ERRO:-couldnt_find_person})"
  fi
  trata_cod
  local pid
  pid=$(jq_r '.person_view.person.id // ""')
  if [ -z "$pid" ]; then
    erro ERR_DRIVER_ESTADO "a resolução de $handle não devolveu o id da pessoa"
  fi
  http POST /api/v3/user/block "$(jq -cn \
    --arg pid "$pid" \
    '{person_id: $pid, block: true}')"
  trata_cod
  # o bloqueio é SÓ LOCAL neste produto (não
  # federa): o registro local é o que o corte de
  # observação deste driver honra, como nos outros
  # drivers
  if ! bloqueado_por_nos "$handle"; then
    printf '%s\n' "$handle" >>"$BLOQUEIOS_TXT"
  fi
}

op_deletar() {
  exige_config
  local linha
  if corpus_formado "$1"; then
    linha=$(estado_por_corpus "$USUARIA" "$1")
    if [ -z "$linha" ]; then
      erro ERR_DRIVER_ALVO "o corpus $1 não é um post conhecido deste lado (deletar é sobre o que este lado publicou)"
    fi
  else
    linha=$(estado_por_ref "$1")
    if [ -z "$linha" ]; then
      erro ERR_DRIVER_ALVO "a referência $1 não é conhecida deste lado (deletar é sobre o que este lado publicou)"
    fi
  fi
  alvo_do_estado "$linha"
  # já deletado é sucesso (estado final desejado):
  # quem afirma é a view direta, não o estado
  if [ "$(estado_campo "$linha" 5)" = "1" ]; then
    if [ "$ALVO_TIPO" = "comentario" ]; then
      http GET "/api/v3/comment?id=$ALVO_ID"
    else
      http GET "/api/v3/post?id=$ALVO_ID"
    fi
    if [ "$HTTP_COD" = "404" ]; then
      return 0
    fi
    trata_cod
    local del
    del=$(jq_r '.post_view.post.deleted // .comment_view.comment.deleted // ""')
    if [ "$del" = "true" ]; then
      return 0
    fi
  fi
  if [ "$ALVO_TIPO" = "comentario" ]; then
    http POST /api/v3/comment/delete "$(jq -cn \
      --argjson id "$ALVO_ID" \
      '{comment_id: $id, deleted: true}')"
  else
    http POST /api/v3/post/delete "$(jq -cn \
      --argjson id "$ALVO_ID" \
      '{post_id: $id, deleted: true}')"
  fi
  trata_cod
  estado_registra "$ALVO_ID" "$ALVO_REF" \
    "$(estado_campo "$linha" 3)" "$ALVO_AUTOR" 1 \
    "$ALVO_TIPO" "$ALVO_RAIZ"
}

op_recebeu() {
  exige_config
  if corpus_formado "$1"; then
    corpus_partes "$1"
    local esperado corpus_alvo=$1
    esperado=$(printf '%s' "$CORPUS_CORPO" | normaliza_texto)
    sonda_recebeu_corpus() {
      # o corte local do bloqueio: conteúdo de quem
      # este lado bloqueou não consta, como o
      # produto o esconde de quem bloqueou
      bloqueado_por_nos "$PAR" && return 1
      local view
      if view=$(busca_listagem_posts "$PAR" "$esperado"); then
        alvo_da_view_post "$view" "$corpus_alvo"
        return 0
      fi
      if view=$(busca_listagem_comentarios "$PAR" "$esperado"); then
        alvo_da_view_comentario "$view" "$corpus_alvo"
        return 0
      fi
      return 1
    }
    if esperar RECEBEU sonda_recebeu_corpus "$T_PROP" \
      >/dev/null 2>&1; then
      return 0
    fi
    exit 1
  fi
  case $1 in
    http://* | https://*) ;;
    *)
      erro ERR_DRIVER_INTERFACE "alvo malformado: '$1' (esperado um corpus P<n> ou uma referência http)"
      ;;
  esac
  local ref_alvo=$1
  sonda_recebeu_ref() {
    bloqueado_por_nos "$PAR" && return 1
    http GET "/api/v3/resolve_object?q=$(jq -rn \
      --arg q "$ref_alvo" '$q | @uri')" || return 1
    [ "$HTTP_COD" = "200" ] || return 1
    if [ "$(jq_r '.post | type')" = "object" ]; then
      alvo_da_view_post "$(jq_r '.post')" ""
    elif [ "$(jq_r '.comment | type')" = "object" ]; then
      alvo_da_view_comentario "$(jq_r '.comment')" ""
    else
      return 1
    fi
    return 0
  }
  if esperar RECEBEU sonda_recebeu_ref "$T_PROP" \
    >/dev/null 2>&1; then
    return 0
  fi
  exit 1
}

op_sumiu() {
  exige_config
  local linha=""
  if corpus_formado "$1"; then
    linha=$(estado_por_corpus "$USUARIA" "$1")
    if [ -z "$linha" ]; then
      linha=$(estado_por_corpus "$PAR" "$1")
    fi
    if [ -z "$linha" ]; then
      erro ERR_DRIVER_ALVO "o corpus $1 não é conhecido deste lado (sumiu? é sobre item conhecido ou observado)"
    fi
  else
    linha=$(estado_por_ref "$1")
    if [ -z "$linha" ]; then
      # referência desconhecida do estado: a
      # resolução nomeia a fronteira (o avulso do
      # par é ERR_DRIVER_ALVO, não "sumiu")
      resolve_ref "$1"
      linha=$(estado_por_ref "$1")
    fi
  fi
  alvo_do_estado "$linha"
  # a view direta é a superfície: listagem filtrada
  # não prova sumiço (o item some dela por outros
  # motivos); quem afirma é o deleted da view, ou o
  # 404 dela
  if [ "$ALVO_TIPO" = "comentario" ]; then
    http GET "/api/v3/comment?id=$ALVO_ID"
  else
    http GET "/api/v3/post?id=$ALVO_ID"
  fi
  if [ "$HTTP_COD" = "404" ]; then
    return 0
  fi
  trata_cod
  local del
  del=$(jq_r '.post_view.post.deleted // .comment_view.comment.deleted // ""')
  if [ "$del" = "true" ]; then
    return 0
  fi
  exit 1
}

# ----------------------------------------------------------------
# As 5 sem superfície: a mesma raiz nomeada — o
# produto não modela a usuária como nó social;
# modela a comunidade (docs/lemmy.md)
# ----------------------------------------------------------------

nao_suportado() {
  erro ERR_DRIVER_NAO_SUPORTADO "$1"
}

# ----------------------------------------------------------------
# O despacho
# ----------------------------------------------------------------

uso() {
  erro ERR_DRIVER_INTERFACE "uso: driver.sh <operação> [argumentos] — ver o contrato (SPEC-001)"
}

op=${1:-}
[ -n "$op" ] || uso
shift || true

case $op in
  capacidades)
    [ $# -eq 0 ] || uso
    op_capacidades
    ;;
  seguir)
    [ $# -eq 1 ] || uso
    nao_suportado "seguir Person não é modelado: o único Follow do produto é o de comunidade (POST /api/v3/community/follow) — a usuária do Lemmy não assina pessoas (docs/lemmy.md)"
    ;;
  postar)
    [ $# -eq 1 ] || uso
    corpus_formado "$1" \
      || erro ERR_DRIVER_INTERFACE "corpus malformado: '$1' (esperado P<n>)"
    op_postar "$1"
    ;;
  responder)
    [ $# -eq 2 ] || uso
    corpus_formado "$2" \
      || erro ERR_DRIVER_INTERFACE "corpus malformado: '$2' (esperado P<n>)"
    op_responder "$1" "$2"
    ;;
  curtir)
    [ $# -eq 1 ] || uso
    op_curtir "$1"
    ;;
  repostar)
    [ $# -eq 1 ] || uso
    nao_suportado "repostar não é modelado: a usuária não anuncia nada — o Announce é ato da comunidade sobre o conteúdo dela, não ação de usuária sobre post alheio (docs/lemmy.md)"
    ;;
  bloquear)
    [ $# -eq 1 ] || uso
    op_bloquear "$1"
    ;;
  deletar)
    [ $# -eq 1 ] || uso
    op_deletar "$1"
    ;;
  recebeu?)
    [ $# -eq 1 ] || uso
    op_recebeu "$1"
    ;;
  seguidoras)
    [ $# -eq 0 ] || uso
    nao_suportado "seguidoras não é modelado: a Person não publica coleção de seguidores (o ator nem tem o campo) e a API não lista quem segue uma usuária — a comunidade publica só a contagem (docs/lemmy.md)"
    ;;
  seguindo)
    [ $# -eq 0 ] || uso
    nao_suportado "seguindo não é modelado: a API lista as comunidades que a usuária assina (followed_communities), nunca um handle Person — o par da coreografia jamais consta dessa lista (docs/lemmy.md)"
    ;;
  curtidas)
    [ $# -eq 1 ] || uso
    op_curtidas "$1"
    ;;
  reposts)
    [ $# -eq 1 ] || uso
    nao_suportado "reposts não é modelado: não há contagem de anúncios por post — o Announce da comunidade é distribuição, não métrica (docs/lemmy.md)"
    ;;
  sumiu?)
    [ $# -eq 1 ] || uso
    op_sumiu "$1"
    ;;
  *)
    erro ERR_DRIVER_INTERFACE "operação desconhecida: '$op' (o contrato tem 13 operações e a pseudo-operação capacidades)"
    ;;
esac
