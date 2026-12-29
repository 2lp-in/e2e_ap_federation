#!/usr/bin/env bash
# Suíte do driver do Lemmy (ticket #130): exercita
# o drivers/lemmy/driver.sh contra o stub da API
# dele (tests/stubs/lemmy-curl.sh), sem docker
# nenhum — como as suítes dos outros drivers, com
# as divergências que o mapa do #126 mediu e esta
# suíte pina:
#
#   - a DECLARAÇÃO PARCIAL: 8 das 13 operações. As
#     5 sem superfície (seguir Person, repostar,
#     seguidoras, seguindo, reposts) respondem
#     ERR_DRIVER_NAO_SUPORTADO nomeado — o produto
#     não modela a usuária como nó social; modela
#     a comunidade.
#   - o POSTAR EXIGE TÍTULO (o R4 do mapa): todo
#     post é Page com name obrigatório e o corpus é
#     texto corrido. A forma deste filho: o título
#     é a PRIMEIRA LINHA do corpo (espaços
#     colapsados, corte em 200 caracteres) e a
#     comparação de conteúdo mora no body — a
#     suíte confere os dois campos na API.
#   - o CURTIR É VOTO: curtir é o like de score 1 e
#     a contagem de curtidas é o counts.UPVOTES —
#     nunca o score (up − down). A suíte planta um
#     downvote de terceiro no mesmo post: o score
#     vai a 0 e a contagem do driver continua 1.
#   - a CONTAGEM É DO POST PRÓPRIO (SPEC-001, §
#     Referências de post; correção do filho B,
#     #131): em `curtidas`, o corpus_id resolve o
#     post que ESTE lado publicou — a suíte planta
#     o voto da alice no P3 da bia e lê a contagem
#     dele pelo corpus; com a resolução pelo par, a
#     chamada morre ERR_DRIVER_ALVO. (Mutação da
#     ph7 do #131: o curtidas resolvendo pelo par
#     outra vez morre nesta verificação — 1 falha,
#     a desta seção.)
#   - a MÍDIA: o upload é o POST
#     /api/v3/image/upload (multipart) e o post
#     nasce com a url da imagem e o ALT_TEXT do
#     corpus — o campo existe na criação.
#   - o P4 NÃO TEM CW: postar e responder com o P4
#     respondem ERR_DRIVER_NAO_SUPORTADO nomeado
#     POR ITEM (o nsfw booleano sem texto não é CW;
#     postar perdendo o aviso seria fingir).
#   - a FRONTEIRA DA RESOLUÇÃO: o post AVULSO da
#     alice (Person sem comunidade) NÃO é ingerido
#     — o resolve_object responde
#     couldnt_find_object e o driver o carrega no
#     ERR_DRIVER_ALVO; o post dela NA comunidade é
#     observado normalmente.
#   - o MÉTODO DA RESOLUÇÃO (o ticket #139): a
#     rota do resolve_object é só GET na tabela
#     de rotas da tag, com o {q} na query — o POST
#     respondeu HTTP 405 ao vivo (tentativa 3).
#     A suíte pina a superfície crua nos dois
#     sentidos (o POST morre no 405; o GET com o
#     q codificado mantém a fronteira e resolve
#     o post da comunidade) e a fronteira de
#     cima roda sobre a forma nova. (Mutação da
#     ph7 do #139: o resolve_ref de volta ao
#     POST morre na fronteira — o ERR_DRIVER_ALVO
#     perde o couldnt_find_object.)
#   - o BLOQUEAR É SÓ LOCAL: o user/block não
#     federa (o Block do documento de federação é
#     moderação); o driver mantém o corte local de
#     observação — depois do bloqueio, o conteúdo
#     da alice some do recebeu? da bia.
#   - sem URL, toda operação que fala com o
#     software morre ERR_DRIVER_INTERFACE nomeado
#     (presumir o domínio esconderia a fiação
#     errada).
#
# Uso: tests/lemmy-driver.sh (exit 0 = tudo certo).
set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
DRIVER=$RAIZ/drivers/lemmy/driver.sh
STUB_CURL=$RAIZ/tests/stubs/lemmy-curl.sh
CORPUS=$RAIZ/corpus

FALHAS=0
ok() { printf 'ok %s\n' "$1"; }
falha() {
  printf 'FALHA %s\n' "$1" >&2
  FALHAS=$((FALHAS + 1))
}

TMP=$(mktemp -d "${TMPDIR:-/tmp}/e2e-lemmy-driver.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/rede/posts" "$TMP/rede/contas" \
  "$TMP/rede/tokens" "$TMP/rede/seguidos" \
  "$TMP/mundo/contas" "$TMP/mundo/tokens" \
  "$TMP/mundo/arquivos" "$TMP/mundo/senhas"
# o mundo: a bia é local DESTE mundo (o diretório
# do stub); a alice e a carol são remotas
# conhecidas da rede. A comunidade fixa já existe
# e o site já foi corrigido pelo provisionamento
# (a suíte do driver não o exercita).
printf 'bia@tested.local\n' >"$TMP/mundo/tokens/token-bia"
printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
  >"$TMP/mundo/contas/bia@tested.local"
printf 'alice@probe.local\n' >"$TMP/rede/tokens/token-alice"
printf 'carol@probe.local\n' >"$TMP/rede/tokens/token-carol"
printf 'username=alice\ndomain=probe.local\nlocked=false\n' \
  >"$TMP/rede/contas/alice@probe.local"
printf 'username=carol\ndomain=probe.local\nlocked=false\n' \
  >"$TMP/rede/contas/carol@probe.local"
{
  printf 'id=1\n'
  printf 'name=bancada\n'
  printf 'title=Bancada\n'
  printf 'posting_restricted_to_mods=false\n'
} >"$TMP/mundo/comunidade"
{
  printf 'federation_enabled=true\n'
  printf 'registration_mode=Open\n'
  printf 'captcha_enabled=false\n'
  printf 'require_email_verification=false\n'
  printf 'federation_signed_fetch=true\n'
} >"$TMP/mundo/site"
# e a partida vigente desse mundo provisionado: a
# terceira chave lida na partida (o site-boot do
# ticket #141) — é ela que o stub consulta pro
# fetch de resolução sair assinado
printf 'federation_signed_fetch=true\n' \
  >"$TMP/mundo/site-boot"

texto_corpus() {
  # texto_corpus <id>: o texto do item com o
  # marcador substituído pelo run_id deste teste
  # (e sem o CW)
  local f=$CORPUS/$1.txt
  case $(head -n 1 "$f") in
    "CW: "*) tail -n +3 "$f" ;;
    *) cat "$f" ;;
  esac | sed "s/{{run_id}}/teste/g"
}

# um post AVULSO da alice já no mundo (id 90): o
# post de Person sem comunidade — a fronteira
# medida da resolução
{
  printf 'autor=alice@probe.local\n'
  printf 'corpus=P1\n'
  printf 'comunidade=\n'
  printf 'resposta_a=\n'
  printf 'apagado=0\n'
  printf 'cw=\n'
  printf 'midia=\n'
  printf 'alt=\n'
  printf 'titulo=\n'
  printf 'ref=https://falso.local/posts/90\n'
} >"$TMP/rede/posts/90.meta"
texto_corpus P1 >"$TMP/rede/posts/90.txt"
printf '91\n' >"$TMP/rede/contador"
REF_AVULSO=https://falso.local/posts/90

# drv_l: o driver da bia, com os timeouts de
# espera curtos (a suíte não espera de verdade)
drv_l() {
  E2E_LEMMY_URL="https://tested.local" \
    E2E_LEMMY_TOKEN=token-bia \
    E2E_LEMMY_CURL="$STUB_CURL" \
    E2E_LEMMY_STUB_DIR="$TMP/mundo" \
    E2E_GTS_STUB_REDE="$TMP/rede" \
    E2E_LEMMY_ESTADO="$TMP/estado" \
    E2E_USUARIA="bia@tested.local" \
    E2E_PAR="alice@probe.local" \
    E2E_RUN_ID="teste" \
    E2E_CORPUS_DIR="$CORPUS" \
    E2E_TIMEOUT_PROPAGACAO=3 \
    E2E_INTERVALO_PROPAGACAO=0.2 \
    bash "$DRIVER" "$@"
}

# api: a API crua do stub, com o token dado — pra
# pinar a superfície que o driver consome e pra
# plantar os votos de terceiros
api() {
  # api <token> <metodo> <caminho> [json]
  local token=$1 metodo=$2 caminho=$3 dados=${4:-}
  if [ -n "$dados" ]; then
    bash "$STUB_CURL" -sS -X "$metodo" \
      "https://tested.local$caminho" \
      -H "Authorization: Bearer $token" \
      -H 'Content-Type: application/json' \
      --data "$dados"
  else
    bash "$STUB_CURL" -sS -X "$metodo" \
      "https://tested.local$caminho" \
      -H "Authorization: Bearer $token"
  fi
}
export E2E_LEMMY_STUB_DIR="$TMP/mundo"
export E2E_GTS_STUB_REDE="$TMP/rede"

# ================================================================
# A declaração: 8 de 13, e as 5 nomeadas
# ================================================================

CAPS=$(drv_l capacidades)
ESPERADO='postar
responder
curtir
bloquear
deletar
recebeu?
curtidas
sumiu?'
if [ "$CAPS" = "$ESPERADO" ]; then
  ok "capacidades: exatamente as 8 operações com superfície"
else
  falha "capacidades: veio '$CAPS'"
fi

for op in seguir repostar seguidoras seguindo reposts; do
  case $op in
    seguir) args=("$op" "alice@probe.local") ;;
    seguidoras | seguindo) args=("$op") ;;
    *) args=("$op" "P1") ;;
  esac
  SAIDA=$(drv_l "${args[@]}" 2>&1 >/dev/null) && RC=0 || RC=$?
  if [ "$RC" -eq 2 ] \
    && printf '%s' "$SAIDA" | head -n 1 \
    | grep -q '^ERR_DRIVER_NAO_SUPORTADO'; then
    ok "$op: ERR_DRIVER_NAO_SUPORTADO nomeado"
  else
    falha "$op: rc=$RC, stderr: $SAIDA"
  fi
done

# sem URL: a operação que fala com o software
# morre nomeada, sem presumir domínio
SAIDA=$(E2E_LEMMY_URL="" E2E_LEMMY_TOKEN=token-bia \
  E2E_LEMMY_CURL="$STUB_CURL" \
  E2E_LEMMY_STUB_DIR="$TMP/mundo" \
  E2E_GTS_STUB_REDE="$TMP/rede" \
  E2E_LEMMY_ESTADO="$TMP/estado" \
  E2E_USUARIA="bia@tested.local" E2E_PAR="alice@probe.local" \
  E2E_RUN_ID="teste" E2E_CORPUS_DIR="$CORPUS" \
  bash "$DRIVER" postar P1 2>&1 >/dev/null) && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && printf '%s' "$SAIDA" | head -n 1 \
  | grep -q '^ERR_DRIVER_INTERFACE'; then
  ok "sem URL: ERR_DRIVER_INTERFACE nomeado"
else
  falha "sem URL: rc=$RC, stderr: $SAIDA"
fi

# ================================================================
# O postar: o título composto e o corpo comparável
# ================================================================

REF_P1=$(drv_l postar P1) && RC=0 || RC=$?
if [ "$RC" -eq 0 ] && [ -n "$REF_P1" ]; then
  ok "postar P1: referência devolvida ($REF_P1)"
else
  falha "postar P1: rc=$RC"
fi
ID_P1=${REF_P1##*/}
POST_JSON=$(api token-bia GET "/api/v3/post?id=$ID_P1")
TITULO_ESPERADO=$(texto_corpus P1 | head -n 1 \
  | tr -s '[:space:]' ' ' | sed 's/^ //; s/ $//' \
  | cut -c1-200)
if [ "$(printf '%s' "$POST_JSON" | jq -r '.post_view.post.name')" \
  = "$TITULO_ESPERADO" ]; then
  ok "postar: o name é a primeira linha do corpo (a forma do R4)"
else
  falha "postar: name veio '$(printf '%s' "$POST_JSON" | jq -r '.post_view.post.name')', esperado '$TITULO_ESPERADO'"
fi
if [ "$(printf '%s' "$POST_JSON" | jq -r '.post_view.post.body')" \
  = "$(texto_corpus P1)" ]; then
  ok "postar: o body carrega o texto do corpus, comparável"
else
  falha "postar: o body diverge do corpus"
fi

# ================================================================
# A mídia: o upload e o alt_text
# ================================================================

REF_P3=$(drv_l postar P3) && RC=0 || RC=$?
ID_P3=${REF_P3##*/}
POST3_JSON=$(api token-bia GET "/api/v3/post?id=$ID_P3")
if [ "$RC" -eq 0 ] \
  && printf '%s' "$POST3_JSON" \
  | jq -r '.post_view.post.url // ""' \
    | grep -q '/pictrs/image/'; then
  ok "postar P3: o post referencia a imagem do pictrs"
else
  falha "postar P3: rc=$RC, post: $POST3_JSON"
fi
if [ "$(printf '%s' "$POST3_JSON" | jq -r '.post_view.post.alt_text // ""')" \
  = "$(cat "$CORPUS/P3.alt.txt")" ]; then
  ok "postar P3: o alt_text é o do corpus"
else
  falha "postar P3: alt_text veio '$(printf '%s' "$POST3_JSON" | jq -r '.post_view.post.alt_text // ""')'"
fi

# ================================================================
# A contagem é do post PRÓPRIO (SPEC-001, §
# Referências de post; a correção do filho B,
# ticket #131)
# ================================================================
# Em `deletar`, `curtidas` e `reposts`, o corpus_id
# resolve o post PRÓPRIO; em `curtir`, `repostar` e
# `responder`, o do par. A alice vota no post P3 da
# bia pela API crua, e a contagem que o driver lê
# pelo corpus tem que ser a desse post: com a
# resolução pelo par, a chamada morre
# ERR_DRIVER_ALVO (a alice não tem post com o
# corpus P3) e a contagem do próprio some — é o
# defeito que a integração do filho B mediu: na
# linha padrão, a primeira confirmação do passo 5
# (a contagem de votos do P1 da própria bia) morria
# antes de medir qualquer federação.
api token-alice POST /api/v3/post/like \
  "{\"post_id\": $ID_P3, \"score\": 1}" >/dev/null
N=$(drv_l curtidas P3) && RC=0 || RC=$?
if [ "$RC" -eq 0 ] && [ "$N" = "1" ]; then
  ok "curtidas P3: a contagem é a do post próprio (o voto da alice nele)"
else
  falha "curtidas P3: rc=$RC, veio '$N' — a resolução não é a do post próprio da SPEC-001"
fi

# ================================================================
# O P4: sem CW, nomeado por item
# ================================================================

SAIDA=$(drv_l postar P4 2>&1 >/dev/null) && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && printf '%s' "$SAIDA" | head -n 1 \
  | grep -q '^ERR_DRIVER_NAO_SUPORTADO'; then
  ok "postar P4: ERR_DRIVER_NAO_SUPORTADO nomeado por item"
else
  falha "postar P4: rc=$RC, stderr: $SAIDA"
fi
SAIDA=$(drv_l responder "$REF_P1" P4 2>&1 >/dev/null) && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && printf '%s' "$SAIDA" | head -n 1 \
  | grep -q '^ERR_DRIVER_NAO_SUPORTADO'; then
  ok "responder P4: ERR_DRIVER_NAO_SUPORTADO nomeado por item"
else
  falha "responder P4: rc=$RC, stderr: $SAIDA"
fi

# ================================================================
# A fronteira: o post avulso do par não é ingerido
# ================================================================

SAIDA=$(drv_l curtidas "$REF_AVULSO" 2>&1 >/dev/null) && RC=0 || RC=$?
if [ "$RC" -eq 2 ] \
  && printf '%s' "$SAIDA" | head -n 1 \
  | grep -q '^ERR_DRIVER_ALVO' \
  && printf '%s' "$SAIDA" | grep -q 'couldnt_find_object'; then
  ok "o avulso do par: ERR_DRIVER_ALVO carregando o couldnt_find_object"
else
  falha "o avulso do par: rc=$RC, stderr: $SAIDA"
fi
if drv_l "recebeu?" P1 >/dev/null 2>&1; then
  falha "recebeu? P1: o avulso da alice não podia constar"
else
  ok "recebeu? P1: o avulso da alice não consta (a fronteira, do outro lado)"
fi

# o post da alice NA comunidade (id 91): distribuído
# pela bancada, ele é observado normalmente
{
  printf 'autor=alice@probe.local\n'
  printf 'corpus=P1\n'
  printf 'comunidade=bancada\n'
  printf 'resposta_a=\n'
  printf 'apagado=0\n'
  printf 'cw=\n'
  printf 'midia=\n'
  printf 'alt=\n'
  printf 'titulo=Post de abertura\n'
  printf 'ref=https://tested.local/post/91\n'
} >"$TMP/rede/posts/91.meta"
texto_corpus P1 >"$TMP/rede/posts/91.txt"
printf '92\n' >"$TMP/rede/contador"
REF_COMUNIDADE=https://tested.local/post/91

if drv_l "recebeu?" P1 >/dev/null 2>&1; then
  ok "recebeu? P1: o post da alice na comunidade consta"
else
  falha "recebeu? P1: o post da alice na comunidade não constou"
fi

# ================================================================
# O método do resolve_object (o ticket #139): a
# rota é só GET na tabela da tag, com o {q} na
# query — a superfície crua, direto contra o stub
# ================================================================
# O POST que o driver e o provisionamento faziam
# respondeu HTTP 405 ao vivo (tentativa 3 da
# rodada do #126); aqui a forma medida fica
# pinada nos dois sentidos, e a fronteira de cima
# é reprovada sobre a forma nova.
RESP=$(bash "$STUB_CURL" -sS -X POST \
  -H 'Content-Type: application/json' \
  -H "Authorization: Bearer token-bia" \
  --data "{\"q\":\"$REF_AVULSO\"}" \
  -w '|HTTP:%{http_code}' \
  'https://tested.local/api/v3/resolve_object')
if printf '%s' "$RESP" | grep -q '|HTTP:405$'; then
  ok "o POST no resolve_object morre no 405 medido ao vivo (a rota é só GET na tabela da tag)"
else
  falha "o POST no resolve_object não morreu no 405 medido: $RESP"
fi
RESP=$(bash "$STUB_CURL" -sS -X GET \
  -H "Authorization: Bearer token-bia" \
  -w '|HTTP:%{http_code}' \
  'https://tested.local/api/v3/resolve_object?q=https%3A%2F%2Ffalso.local%2Fposts%2F90')
if printf '%s' "$RESP" | grep -q '|HTTP:404$' \
  && printf '%s' "$RESP" | grep -q 'couldnt_find_object'; then
  ok "o GET no resolve_object mantém a fronteira: o avulso responde couldnt_find_object"
else
  falha "o GET no resolve_object não manteve a fronteira: $RESP"
fi
RESP=$(bash "$STUB_CURL" -sS -X GET \
  -H "Authorization: Bearer token-bia" \
  -w '|HTTP:%{http_code}' \
  'https://tested.local/api/v3/resolve_object?q=https%3A%2F%2Ftested.local%2Fpost%2F91')
if printf '%s' "$RESP" | grep -q '|HTTP:200$' \
  && printf '%s' "$RESP" | grep -q '"post"'; then
  ok "o GET no resolve_object resolve o post da comunidade (a forma da tabela de rotas)"
else
  falha "o GET no resolve_object não resolveu o post da comunidade: $RESP"
fi

# ================================================================
# O curtir é voto: upvotes, nunca o score
# ================================================================

if drv_l curtir P1 >/dev/null 2>&1; then
  ok "curtir P1 (o post da alice na comunidade): sucesso"
else
  falha "curtir P1: o driver não curtiu o post da comunidade"
fi
# a carol vota CONTRA o mesmo post, pela API crua:
# o score vai a 0 e os upvotes continuam 1 — é a
# distinção que a contagem do driver tem que honrar
api token-carol POST /api/v3/post/like \
  '{"post_id": 91, "score": -1}' >/dev/null
CONTAGEM_API=$(api token-bia GET "/api/v3/post?id=91" \
  | jq -r '.post_view.counts')
if [ "$(printf '%s' "$CONTAGEM_API" | jq -r '.score')" = "0" ] \
  && [ "$(printf '%s' "$CONTAGEM_API" | jq -r '.upvotes')" = "1" ]; then
  ok "o mundo plantado: score 0 com upvotes 1 (a distinção existe)"
else
  falha "o mundo plantado: counts vieram $CONTAGEM_API"
fi
# a contagem deste post (o da alice) se lê pela
# REFERÊNCIA: na forma corpus, o curtidas é do
# post PRÓPRIO (a SPEC-001, § Referências de post
# — a seção do P3, acima, prova a forma corpus)
N=$(drv_l curtidas "$REF_COMUNIDADE") && RC=0 || RC=$?
if [ "$RC" -eq 0 ] && [ "$N" = "1" ]; then
  ok "curtidas: lê os upvotes (1), não o score (0)"
else
  falha "curtidas: rc=$RC, veio '$N'"
fi
# curtir de novo é sucesso e não duplica
if drv_l curtir P1 >/dev/null 2>&1 \
  && [ "$(drv_l curtidas "$REF_COMUNIDADE")" = "1" ]; then
  ok "curtir o já curtido: sucesso, sem duplicar"
else
  falha "curtir repetido: duplicou ou falhou"
fi

# ================================================================
# O responder: comentário no post da comunidade
# ================================================================

REF_R=$(drv_l responder "$REF_COMUNIDADE" P2) && RC=0 || RC=$?
if [ "$RC" -eq 0 ] && [ -n "$REF_R" ]; then
  ok "responder P2 no post da comunidade: referência devolvida"
else
  falha "responder: rc=$RC"
fi
COMENTARIOS=$(api token-bia GET \
  "/api/v3/comment/list?post_id=91&limit=50")
if [ "$(printf '%s' "$COMENTARIOS" | jq -r '.comments | length')" \
  = "1" ] \
  && [ "$(printf '%s' "$COMENTARIOS" \
    | jq -r '.comments[0].comment.content')" \
    = "$(texto_corpus P2)" ]; then
  ok "responder: o comentário consta da listagem do post, com o corpo do P2"
else
  falha "responder: a listagem veio $COMENTARIOS"
fi

# ================================================================
# Deletar e sumiu?: o próprio post
# ================================================================

REF_P2=$(drv_l postar P2) && RC=0 || RC=$?
if drv_l "sumiu?" P2 >/dev/null 2>&1; then
  falha "sumiu? P2: o post vivo não podia ter sumido"
else
  ok "sumiu? P2: o post vivo não sumiu"
fi
if drv_l deletar P2 >/dev/null 2>&1; then
  ok "deletar P2: sucesso"
else
  falha "deletar P2: falhou"
fi
if drv_l "sumiu?" P2 >/dev/null 2>&1; then
  ok "sumiu? P2: o post deletado sumiu (a view direta afirma)"
else
  falha "sumiu? P2: o post deletado não constou sumido"
fi
if drv_l deletar P2 >/dev/null 2>&1; then
  ok "deletar o já deletado: sucesso (estado final desejado)"
else
  falha "deletar o já deletado: falhou"
fi

# ================================================================
# O bloquear: o corte local de observação
# ================================================================

if drv_l bloquear "alice@probe.local" >/dev/null 2>&1; then
  ok "bloquear a alice: sucesso (a operação existe, só local)"
else
  falha "bloquear: falhou"
fi
if drv_l "recebeu?" P1 >/dev/null 2>&1; then
  falha "recebeu? P1 pós-bloqueio: o conteúdo da bloqueada não podia constar"
else
  ok "recebeu? P1 pós-bloqueio: o corte local some com o conteúdo dela"
fi

# ================================================================

if [ "$FALHAS" -eq 0 ]; then
  printf 'TESTE DRIVER LEMMY: VERDE\n'
  exit 0
fi
printf 'TESTE DRIVER LEMMY: VERMELHO (%d falhas)\n' "$FALHAS" >&2
exit 1
