#!/usr/bin/env bash
# Suíte do driver do Mastodon (ticket #68): exercita o
# drivers/mastodon/driver.sh contra o stub da API dele
# (tests/stubs/mastodon-curl.sh), sem docker nenhum —
# como a suíte do driver do archelon (#49), com as
# divergências que o mapa do #7 mediu e esta suíte pina:
#
#   - a RESOLUÇÃO REMOTA é pela BUSCA com resolve: o
#     lookup de remota desconhecida devolve 404 e não
#     resolve nada; a busca sem resolve só enxerga quem
#     a instância já conhece; a busca com resolve
#     resolve e marca a conta como conhecida.
#   - a MÍDIA é assíncrona de verdade: o upload nasce
#     processando (202, url null), a prontidão aparece
#     em GET /api/v1/media/<id> (206 e depois 200 com
#     url), postar com mídia em processamento é 422, e
#     a espera nomeada do driver morre nomeada
#     (ERR_ESPERA_MASTODON_MIDIA) quando o
#     processamento nunca anda.
#   - o recebeu? é pela TIMELINE HOME: antes de
#     seguir, o post da outra não está na home; depois
#     de seguir, está.
#
# Uso: tests/mastodon-driver.sh (exit 0 = tudo certo).
set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
DRIVER=$RAIZ/drivers/mastodon/driver.sh
STUB_CURL=$RAIZ/tests/stubs/mastodon-curl.sh
CORPUS=$RAIZ/corpus

FALHAS=0
ok() { printf 'ok %s\n' "$1"; }
falha() {
  printf 'FALHA %s\n' "$1" >&2
  FALHAS=$((FALHAS + 1))
}

TMP=$(mktemp -d "${TMPDIR:-/tmp}/e2e-mastodon-driver.XXXXXX")
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/rede/posts" "$TMP/rede/contas" \
  "$TMP/rede/tokens" "$TMP/rede/seguidos"
# o token da bia no mundo do stub: a conta nasce aberta
# (locked=false), como o tootctl a cria de verdade
printf 'bia@tested.local\n' >"$TMP/rede/tokens/token-mastodon-teste"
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

# drv_m: o driver da bia, com os timeouts de espera
# curtos (a suíte não espera de verdade)
drv_m() {
  E2E_MASTODON_URL="https://tested.local" \
    E2E_MASTODON_TOKEN="token-mastodon-teste" \
    E2E_MASTODON_CURL="$STUB_CURL" \
    E2E_MASTODON_STUB_REDE="$TMP/rede" \
    E2E_MASTODON_ESTADO="$TMP/estado" \
    E2E_USUARIA="bia@tested.local" \
    E2E_PAR="alice@probe.local" \
    E2E_RUN_ID="teste" E2E_CORPUS_DIR="$CORPUS" \
    E2E_TIMEOUT_PROPAGACAO=10 E2E_INTERVALO_PROPAGACAO=0.2 \
    E2E_TIMEOUT_HTTP=10 \
    bash "$DRIVER" "$@"
}

# 1. capacidades: as 13 operações do contrato, na ordem
cap=$(drv_m capacidades | tr '\n' ' ' | sed 's/ $//') \
  && [ "$cap" = "seguir postar responder curtir repostar bloquear deletar recebeu? seguidoras seguindo curtidas reposts sumiu?" ] \
  && ok "capacidades declara as 13 operações" \
  || falha "capacidades: [$cap]"

# 2. o vocabulário de erros do contrato (o mesmo dos
# outros drivers: ERR_DRIVER_INTERFACE/CORPUS/ALVO/
# AUTENTICACAO, nas mensagens da casa)
saida=$(drv_m postar P9 2>&1)
rc=$?
{ [ $rc -eq 2 ] && [ "$saida" = "ERR_DRIVER_CORPUS: corpus_id sem item no corpus: P9" ]; } \
  && ok "corpus desconhecido morre ERR_DRIVER_CORPUS" \
  || falha "corpus desconhecido: rc=$rc [$saida]"
saida=$(drv_m voar 2>&1)
rc=$?
{ [ $rc -eq 2 ] \
  && [ "$saida" = "ERR_DRIVER_INTERFACE: operação desconhecida: voar" ]; } \
  && ok "operação desconhecida morre ERR_DRIVER_INTERFACE" \
  || falha "operação desconhecida: rc=$rc [$saida]"
saida=$(drv_m seguir 2>&1)
rc=$?
{ [ $rc -eq 2 ] \
  && [ "$saida" = "ERR_DRIVER_INTERFACE: operação seguir espera 1 argumento(s), vieram 0" ]; } \
  && ok "uso errado morre ERR_DRIVER_INTERFACE" \
  || falha "uso errado: rc=$rc [$saida]"
E2E_MASTODON_TOKEN="token-inexistente" \
  E2E_MASTODON_URL="https://tested.local" \
  E2E_MASTODON_CURL="$STUB_CURL" \
  E2E_MASTODON_STUB_REDE="$TMP/rede" \
  E2E_MASTODON_ESTADO="$TMP/estado" \
  E2E_USUARIA="bia@tested.local" \
  E2E_PAR="alice@probe.local" \
  E2E_RUN_ID="teste" E2E_CORPUS_DIR="$CORPUS" \
  bash "$DRIVER" postar P1 2>"$TMP/erro"
rc=$?
{ [ $rc -eq 2 ] \
  && grep -qx 'ERR_DRIVER_AUTENTICACAO: credencial recusada (HTTP 401)' "$TMP/erro"; } \
  && ok "token inválido morre ERR_DRIVER_AUTENTICACAO" \
  || falha "token inválido: rc=$rc [$(cat "$TMP/erro")]"

# 3. a timeline home antes de seguir: o post da alice
# NÃO está na home de quem não a segue (a semântica
# que o mapa mediu pro recebeu?)
drv_m "recebeu?" P1 >/dev/null 2>&1
rc=$?
[ $rc -eq 1 ] \
  && ok "recebeu? antes de seguir é 1 (a home não tem o post)" \
  || falha "recebeu? antes de seguir: rc=$rc (esperado 1)"

# 4. seguir: a resolução remota é pela BUSCA com
# resolve (o log de chamadas prova a rota; o lookup
# sozinho não resolveria)
drv_m seguir alice@probe.local \
  && grep -q 'url https://tested.local/api/v2/search?q=alice%40probe.local&type=accounts&resolve=true' \
    "$TMP/rede/chamadas.log" \
  && ok "seguir resolve pela busca com resolve=true" \
  || falha "seguir não resolveu pela busca com resolve"
seg=$(drv_m seguidoras) \
  && [ -z "$seg" ] \
  && ok "seguidoras da bia é a lista vazia" \
  || falha "seguidoras da bia: [$seg]"
seg=$(drv_m seguindo) \
  && [ "$seg" = "alice@probe.local" ] \
  && ok "seguindo da bia lista a alice depois de seguir" \
  || falha "seguindo da bia: [$seg]"

# 5. depois de seguir, a home tem o post da alice
ref=$(drv_m "recebeu?" P1) \
  && [ "$ref" = "https://falso.local/posts/90" ] \
  && ok "recebeu? P1 depois de seguir (pela home)" \
  || falha "recebeu? P1 depois de seguir: [$ref]"

# 6. postar o P1 próprio
ref_p1=$(drv_m postar P1) \
  && [ -n "$ref_p1" ] \
  && ok "postar P1 devolve a referência ($ref_p1)" \
  || falha "postar P1: [$ref_p1]"

# 7. a MÍDIA ASSÍNCRONA: com o mundo padrão do stub o
# upload nasce processando e o driver espera pela
# rota que existe (GET /api/v1/media/<id>) até postar
antes=$(grep -c 'url https://tested.local/api/v1/media/' \
  "$TMP/rede/chamadas.log" || true)
ref_p3=$(drv_m postar P3) \
  && [ -n "$ref_p3" ] \
  || falha "postar P3 (mídia assíncrona): [$ref_p3]"
depois=$(grep -c 'url https://tested.local/api/v1/media/' \
  "$TMP/rede/chamadas.log")
id_p3=${ref_p3##*/}
{ [ "$depois" -gt "$antes" ] \
  && [ "$(sed -n 's/^midia=//p' "$TMP/rede/posts/$id_p3.meta")" = "P3.png" ] \
  && [ "$(cat "$TMP/rede/posts/$id_p3.alt")" \
    = "$(cat "$CORPUS/P3.alt.txt")" ]; } \
  && ok "postar P3 esperou a mídia em GET /api/v1/media/<id> e postou com o anexo" \
  || falha "postar P3: a espera da mídia não apareceu no log (antes=$antes depois=$depois)"

# 8. a mídia que nasce pronta (arquivo pequeno): o
# upload devolve 200 com url e o driver NÃO sonda a
# prontidão — posta direto
antes=$(grep -c 'url https://tested.local/api/v1/media/' \
  "$TMP/rede/chamadas.log")
E2E_MASTODON_STUB_MIDIA_PROCESSA=0 drv_m postar P3 \
  >/dev/null \
  || falha "postar P3 com a mídia pronta falhou"
depois=$(grep -c 'url https://tested.local/api/v1/media/' \
  "$TMP/rede/chamadas.log")
[ "$antes" = "$depois" ] \
  && ok "mídia pronta no upload: nenhuma sonda de prontidão" \
  || falha "mídia pronta: houve sonda (antes=$antes depois=$depois)"

# 9. a mídia que nunca fica pronta: a espera nomeada
# morre nomeada e NENHUM post nasce
posts_antes=$(ls "$TMP/rede/posts" | grep -c '\.meta$')
saida=$(E2E_MASTODON_STUB_MIDIA_NUNCA=1 drv_m postar P3 2>&1)
rc=$?
posts_depois=$(ls "$TMP/rede/posts" | grep -c '\.meta$')
{ [ $rc -eq 2 ] \
  && printf '%s' "$saida" | grep -q 'ERR_ESPERA_MASTODON_MIDIA' \
  && [ "$posts_antes" = "$posts_depois" ]; } \
  && ok "mídia que nunca processa morre ERR_ESPERA_MASTODON_MIDIA sem postar" \
  || falha "mídia nunca pronta: rc=$rc posts $posts_antes->$posts_depois [$saida]"

# 10. os pinos da superfície de mídia, diretos no stub
# (a semântica medida no mapa, sem o driver no meio)
token_h='-H'
cab="Authorization: Bearer token-mastodon-teste"
saida=$(
  printf 'x' >"$TMP/foto.png"
  E2E_MASTODON_STUB_REDE="$TMP/rede" \
    bash "$STUB_CURL" -sS -X POST \
    -H "$cab" -F "file=@$TMP/foto.png" -F "description=alt direto" \
    -o "$TMP/midia.json" -w '%{http_code}' \
    https://tested.local/api/v2/media
)
url_m=$(jq -r '.url' "$TMP/midia.json")
id_m=$(jq -r '.id' "$TMP/midia.json")
{ [ "$saida" = "202" ] && [ "$url_m" = "null" ]; } \
  && ok "upload padrão nasce processando: 202 com url null" \
  || falha "upload padrão: http=$saida url=$url_m"
saida=$(E2E_MASTODON_STUB_REDE="$TMP/rede" \
  bash "$STUB_CURL" -sS "$token_h" "$cab" -o "$TMP/midia.json" \
  -w '%{http_code}' "https://tested.local/api/v1/media/$id_m")
{ [ "$saida" = "206" ]; } \
  && ok "GET /api/v1/media/<id> em processamento é 206" \
  || falha "GET v1 mídia processando: http=$saida"
# postar com a mídia ainda processando é 422
saida=$(E2E_MASTODON_STUB_REDE="$TMP/rede" \
  E2E_CORPUS_DIR="$CORPUS" E2E_RUN_ID="teste" \
  bash "$STUB_CURL" -sS -X POST -H "$cab" \
  -H 'Content-Type: application/json' \
  --data "{\"status\":\"x\",\"media_ids\":[\"$id_m\"]}" \
  -o /dev/null -w '%{http_code}' \
  https://tested.local/api/v1/statuses)
{ [ "$saida" = "422" ]; } \
  && ok "postar com mídia processando é 422" \
  || falha "postar com mídia processando: http=$saida"
saida=$(E2E_MASTODON_STUB_REDE="$TMP/rede" \
  bash "$STUB_CURL" -sS "$token_h" "$cab" -o "$TMP/midia.json" \
  -w '%{http_code}' "https://tested.local/api/v1/media/$id_m")
url_m=$(jq -r '.url' "$TMP/midia.json")
{ [ "$saida" = "200" ] && [ "$url_m" != "null" ] \
  && [ -n "$url_m" ]; } \
  && ok "GET /api/v1/media/<id> pronta é 200 com url" \
  || falha "GET v1 mídia pronta: http=$saida url=$url_m"
saida=$(E2E_MASTODON_STUB_REDE="$TMP/rede" \
  bash "$STUB_CURL" -sS "$token_h" "$cab" -o /dev/null \
  -w '%{http_code}' "https://tested.local/api/v2/media/$id_m")
{ [ "$saida" = "404" ]; } \
  && ok "GET /api/v2/media/<id> não existe (404)" \
  || falha "GET v2 mídia: http=$saida (esperado 404)"

# 11. responder, curtir, repostar, contagens
ref_r=$(drv_m responder P1 P4) \
  && [ -n "$ref_r" ] \
  && ok "responder P1 com P4 ($ref_r)" \
  || falha "responder: [$ref_r]"
n=$(drv_m curtidas "$ref_p1") \
  && [ "$n" = "0" ] \
  && ok "curtidas do P1 próprio é 0" \
  || falha "curtidas do P1: [$n]"
drv_m curtir P1 \
  && n=$(drv_m curtidas https://falso.local/posts/90) \
  && [ "$n" = "1" ] \
  && ok "curtir o P1 da alice soma na contagem" \
  || falha "curtir/curtidas: [$n]"
drv_m repostar https://falso.local/posts/90 \
  && n=$(drv_m reposts https://falso.local/posts/90) \
  && [ "$n" = "1" ] \
  && ok "repostar soma na contagem de reposts" \
  || falha "repostar/reposts: [$n]"

# 12. bloquear corta a observação
drv_m bloquear alice@probe.local \
  && ok "bloquear a alice" \
  || falha "bloquear a alice"
drv_m "recebeu?" P1 >/dev/null 2>&1
rc=$?
[ $rc -eq 1 ] \
  && ok "recebeu? com bloqueio é 1" \
  || falha "recebeu? com bloqueio: rc=$rc (esperado 1)"

# 13. deletar, sumiu? e a idempotência
drv_m deletar "$ref_p1" \
  && ok "deletar o P1 próprio" \
  || falha "deletar o P1"
drv_m "sumiu?" "$ref_p1" \
  && ok "sumiu? confirma o deletado" \
  || falha "sumiu? do deletado"
drv_m deletar "$ref_p1" \
  && ok "deletar de novo é sucesso seco (idempotente)" \
  || falha "deletar idempotente"
saida=$(drv_m curtidas "$ref_p1" 2>&1)
rc=$?
{ [ $rc -eq 2 ] \
  && [ "$saida" = "ERR_DRIVER_ALVO: post sem resposta (contagem de inexistente não é 0): $ref_p1" ]; } \
  && ok "contagem de deletado morre ERR_DRIVER_ALVO" \
  || falha "contagem de deletado: rc=$rc [$saida]"
drv_m "sumiu?" https://falso.local/posts/90 >/dev/null 2>&1
rc=$?
[ $rc -eq 1 ] \
  && ok "sumiu? de post vivo é 1" \
  || falha "sumiu? de post vivo: rc=$rc (esperado 1)"

# --- mundos frescos: a remota desconhecida da
# instância (os pinos da busca, um por operação) ---

# mundo limpo: só a bia existe como conta local; a
# alice é uma estranha que ninguém conhece
mundo_fresco() {
  mkdir -p "$TMP/fresco-$1/posts" "$TMP/fresco-$1/contas" \
    "$TMP/fresco-$1/tokens" "$TMP/fresco-$1/seguidos"
  printf 'bia@tested.local\n' \
    >"$TMP/fresco-$1/tokens/token-mastodon-teste"
  printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
    >"$TMP/fresco-$1/contas/bia@tested.local"
  printf 'username=alice\ndomain=probe.local\nlocked=false\n' \
    >"$TMP/fresco-$1/contas/alice@probe.local"
}
drv_fresco() {
  # drv_fresco <mundo> <operação> [args...]
  local mundo=$1
  shift
  E2E_MASTODON_URL="https://tested.local" \
    E2E_MASTODON_TOKEN="token-mastodon-teste" \
    E2E_MASTODON_CURL="$STUB_CURL" \
    E2E_MASTODON_STUB_REDE="$TMP/fresco-$mundo" \
    E2E_MASTODON_ESTADO="$TMP/estado-fresco-$mundo" \
    E2E_USUARIA="bia@tested.local" \
    E2E_PAR="alice@probe.local" \
    E2E_RUN_ID="teste" E2E_CORPUS_DIR="$CORPUS" \
    E2E_TIMEOUT_PROPAGACAO=10 E2E_INTERVALO_PROPAGACAO=0.2 \
    E2E_TIMEOUT_HTTP=10 \
    bash "$DRIVER" "$@"
}
# um post da alice semeado no mundo fresco nomeado,
# no formato da rede da casa
semear_alice() {
  {
    printf 'autor=alice@probe.local\n'
    printf 'corpus=P1\n'
    printf 'resposta_a=\n'
    printf 'apagado=0\n'
    printf 'cw=\n'
    printf 'midia=\n'
  } >"$TMP/fresco-$1/posts/90.meta"
  texto_corpus P1 >"$TMP/fresco-$1/posts/90.txt"
  printf '91\n' >"$TMP/fresco-$1/contador"
}

# 15. seguir uma remota que a instância NÃO conhece:
# resolve pela busca e marca a conta como conhecida
mundo_fresco seguir
semear_alice seguir
drv_fresco seguir seguir alice@probe.local \
  && [ -f "$TMP/fresco-seguir/conhecidas/tested.local/alice@probe.local" ] \
  && seg=$(drv_fresco seguir seguindo) \
  && [ "$seg" = "alice@probe.local" ] \
  && ok "seguir remota desconhecida resolve e marca conhecida" \
  || falha "seguir remota desconhecida"

# 16. os pinos da busca e do lookup, diretos no stub,
# sobre o mundo fresco (ninguém conhecido ainda)
mundo_fresco busca
semear_alice busca
saida=$(E2E_MASTODON_STUB_REDE="$TMP/fresco-busca" \
  bash "$STUB_CURL" -sS "$token_h" "$cab" -o "$TMP/busca.json" \
  -w ' %{http_code}' \
  'https://tested.local/api/v1/accounts/lookup?acct=alice%40probe.local')
{ [ "$saida" = " 404" ] \
  && [ ! -f "$TMP/fresco-busca/conhecidas/tested.local/alice@probe.local" ]; } \
  && ok "lookup de remota desconhecida é 404 e não resolve" \
  || falha "lookup desconhecida: [$saida]"
saida=$(E2E_MASTODON_STUB_REDE="$TMP/fresco-busca" \
  bash "$STUB_CURL" -sS "$token_h" "$cab" -o "$TMP/busca.json" \
  -w ' %{http_code}' \
  'https://tested.local/api/v2/search?q=alice%40probe.local&type=accounts')
n=$(jq '.accounts | length' "$TMP/busca.json")
{ [ "$saida" = " 200" ] && [ "$n" = "0" ] \
  && [ ! -f "$TMP/fresco-busca/conhecidas/tested.local/alice@probe.local" ]; } \
  && ok "busca SEM resolve não enxerga a remota desconhecida" \
  || falha "busca sem resolve: http=[$saida] contas=$n"
saida=$(E2E_MASTODON_STUB_REDE="$TMP/fresco-busca" \
  bash "$STUB_CURL" -sS "$token_h" "$cab" -o "$TMP/busca.json" \
  -w ' %{http_code}' \
  'https://tested.local/api/v2/search?q=alice%40probe.local&resolve=true&type=accounts')
n=$(jq '.accounts | length' "$TMP/busca.json")
{ [ "$saida" = " 200" ] && [ "$n" = "1" ] \
  && [ -f "$TMP/fresco-busca/conhecidas/tested.local/alice@probe.local" ]; } \
  && ok "busca COM resolve resolve e marca conhecida" \
  || falha "busca com resolve: http=[$saida] contas=$n"

# 17. curtir um post cujo autor a instância não
# conhece: o driver resolve o AUTOR antes (o post
# remoto avulso não basta — a lição do #55)
mundo_fresco curtir
semear_alice curtir
drv_fresco curtir curtir P1 \
  && [ -f "$TMP/fresco-curtir/conhecidas/tested.local/alice@probe.local" ] \
  && n=$(drv_fresco curtir curtidas https://falso.local/posts/90) \
  && [ "$n" = "1" ] \
  && ok "curtir resolve o autor desconhecido antes" \
  || falha "curtir com autor desconhecido: [$n]"

# 18. bloquear uma remota desconhecida resolve antes
# de bloquear
mundo_fresco bloquear
semear_alice bloquear
drv_fresco bloquear bloquear alice@probe.local \
  && [ -f "$TMP/fresco-bloquear/conhecidas/tested.local/alice@probe.local" ] \
  && ok "bloquear resolve a remota desconhecida antes" \
  || falha "bloquear remota desconhecida"

# 19. sem a URL pronta no ambiente, o driver morre
# nomeado antes de qualquer chamada (a URL é saída
# do provisionamento; presumir tested.local em
# silêncio esconderia fiação errada — na rodada de
# papéis trocados este driver roda em probe.local)
saida=$(env -u E2E_MASTODON_URL \
  E2E_MASTODON_TOKEN="token-mastodon-teste" \
  E2E_MASTODON_CURL="$STUB_CURL" \
  E2E_MASTODON_STUB_REDE="$TMP/rede" \
  E2E_MASTODON_ESTADO="$TMP/estado" \
  E2E_USUARIA="bia@tested.local" \
  E2E_PAR="alice@probe.local" \
  E2E_RUN_ID="teste" E2E_CORPUS_DIR="$CORPUS" \
  bash "$DRIVER" postar P1 2>&1)
rc=$?
{ [ $rc -eq 2 ] \
  && [ "$saida" = "ERR_DRIVER_INTERFACE: E2E_MASTODON_URL não definida (rode pelo provisionamento)" ]; } \
  && ok "sem a URL pronta o driver morre ERR_DRIVER_INTERFACE nomeado" \
  || falha "sem URL: rc=$rc [$saida]"

if [ "$FALHAS" -gt 0 ]; then
  printf 'mastodon-driver: %d falha(s)\n' "$FALHAS" >&2
  exit 1
fi
printf 'mastodon-driver: tudo certo\n'
