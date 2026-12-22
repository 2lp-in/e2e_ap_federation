#!/usr/bin/env bash
# docker.sh — stub do docker pros testes offline do
# provisionamento (servidores/gotosocial/provisionar.sh).
# Simula só o que o provisionamento chama:
#
#   docker compose up -d | down -v | config   → sucesso seco
#   docker compose cp <servico>:<caminho> <destino>
#     → escreve no destino uma raiz de CA de mentira (é o
#       que o provisionamento extrai do Caddy, ticket #20)
#   docker compose exec -T gotosocial <bin> admin account
#     create --username U --email E --password P
#     → registra a conta no mundo do stub da API
#       (E2E_GTS_STUB_REDE/contas + senhas), como o GtS real:
#       conta criada pela CLI já nasce confirmada; criar de
#       novo é erro.
#   docker compose [globais] run [flags] sonda <args...>
#     → o transporte do ticket #22: registra a invocação em
#       E2E_GTS_STUB_REDE/docker.log (serviço, volumes e
#       comando) e despacha os args pro stub da API
#       (E2E_GTS_STUB_CURL, ou E2E_CURL) — é o papel que a
#       imagem de curl pinada faz dentro da rede selada.
#       As globais do compose (--project-directory, -f,
#       --profile...) são puladas, como o compose real.
#
# Qualquer outra chamada é erro nomeado no stderr: o stub
# não finge o que o provisionamento não usa.

set -u

REDE=${E2E_GTS_STUB_REDE:?E2E_GTS_STUB_REDE é obrigatório}
mkdir -p "$REDE/contas" "$REDE/senhas"

if [ "${1:-}" != "compose" ]; then
  printf 'stub docker: só "docker compose" é simulado (veio: %s)\n' "$*" >&2
  exit 1
fi
shift

# globais do compose, antes do subcomando: pula flag e, nas
# que têm valor, o valor junto
while [ $# -gt 0 ]; do
  case $1 in
    --project-directory | --file | -f | --profile | --env-file | --project-name | -p | --ansi | --parallel)
      shift 2
      ;;
    -*)
      shift
      ;;
    *)
      break
      ;;
  esac
done

case "${1:-}" in
  run)
    shift
    # flags do run: as de valor são registradas quando são
    # volumes (é a montagem que a prova confere); o resto é
    # pulado até o nome do serviço
    while [ $# -gt 0 ]; do
      case $1 in
        -v | --volume)
          printf 'run volume=%s\n' "$2" >>"$REDE/docker.log"
          shift 2
          ;;
        -e | --env | --entrypoint | --name | -w | --workdir | -u | --user)
          shift 2
          ;;
        -*)
          shift
          ;;
        *)
          break
          ;;
      esac
    done
    servico=${1:-}
    shift || true
    if [ "$servico" != "sonda" ]; then
      printf 'stub docker: run só no serviço sonda (veio: %s)\n' \
        "$servico" >&2
      exit 1
    fi
    printf 'run servico=%s\n' "$servico" >>"$REDE/docker.log"
    printf 'run comando=%s\n' "$*" >>"$REDE/docker.log"
    CURL_STUB=${E2E_GTS_STUB_CURL:-${E2E_CURL:-}}
    if [ -z "$CURL_STUB" ]; then
      printf 'stub docker: run sem E2E_GTS_STUB_CURL/E2E_CURL\n' >&2
      exit 1
    fi
    exec "$CURL_STUB" "$@"
    ;;
  up | down | config | ps)
    exit 0
    ;;
  cp)
    shift
    destino=${2:-}
    if [ -z "$destino" ]; then
      printf 'stub docker: compose cp sem destino\n' >&2
      exit 1
    fi
    printf '%s\n' '-----BEGIN CERTIFICATE-----' \
      'raiz-de-ca-de-mentira-da-bancada' \
      '-----END CERTIFICATE-----' >"$destino"
    exit 0
    ;;
  exec)
    shift
    # pula flags do exec (-T, --no-TTY...) até o serviço
    while [ $# -gt 0 ]; do
      case $1 in
        -*) shift ;;
        *) break ;;
      esac
    done
    servico=${1:-}
    shift || true
    if [ "$servico" != "gotosocial" ]; then
      printf 'stub docker: exec só no serviço gotosocial (veio: %s)\n' \
        "$servico" >&2
      exit 1
    fi
    # pula o caminho do binário; o resto é o comando do GtS
    shift || true
    if [ "${1:-} ${2:-} ${3:-}" != "admin account create" ]; then
      printf 'stub docker: comando do GtS não simulado: %s\n' "$*" >&2
      exit 1
    fi
    shift 3
    user=""
    email=""
    senha=""
    while [ $# -gt 0 ]; do
      case $1 in
        --username)
          user=$2
          shift 2
          ;;
        --email)
          email=$2
          shift 2
          ;;
        --password)
          senha=$2
          shift 2
          ;;
        *) shift ;;
      esac
    done
    # nesta bancada o email da usuária é o próprio handle
    handle=$email
    if [ -f "$REDE/contas/$handle" ]; then
      printf 'stub docker: conta %s já existe\n' "$handle" >&2
      exit 1
    fi
    printf 'username=%s\ndomain=%s\n' "$user" "${handle#*@}" \
      >"$REDE/contas/$handle"
    printf '%s\n' "$senha" >"$REDE/senhas/$handle"
    printf 'conta criada: %s\n' "$handle"
    exit 0
    ;;
  *)
    printf 'stub docker: subcomando compose não simulado: %s\n' "$1" >&2
    exit 1
    ;;
esac
