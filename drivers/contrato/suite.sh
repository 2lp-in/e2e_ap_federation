#!/usr/bin/env bash
# suite.sh — suíte de contrato do driver (SPEC-001, seção
# «Contrato de driver», ticket #4). É o aceite mecânico do
# contrato: driver novo só entra em rodada depois de passar
# nela.
#
# Uso:
#
#   suite.sh <driver-A> <driver-B>
#
# O lado A roda no papel de test server (alice@probe.local)
# e o lado B no de SUT (bia@tested.local). A suíte fala com
# os dois drivers SÓ pela interface do contrato, no contexto
# que o runner garante (E2E_RUN_ID, E2E_USUARIA, E2E_PAR,
# E2E_CORPUS_DIR). Configuração própria de um driver (URL,
# credencial, estado) é do chamador: via ambiente ou via um
# wrapper executável que a suíte recebe como driver.
#
# Certificar um driver novo é rodar a suíte duas vezes: o
# driver novo no lado B contra o driver falso no lado A, e
# vice-versa:
#
#   drivers/contrato/suite.sh drivers/falso/driver.sh <driver-novo>
#   drivers/contrato/suite.sh <driver-novo> drivers/falso/driver.sh
#
# Vereditos: verificações de forma e de comportamento saem
# uma por linha (ok/FALHA); os passos do cenário saem com o
# veredito da coreografia (passa/falha/não suportado). A
# suíte sai 0 só sem nenhuma FALHA e nenhum passo falho —
# `não suportado` não reprova, mas aparece nomeado.
#
# Timeouts (segundos), ajustáveis pelo ambiente:
# E2E_SUITE_TIMEOUT_PROPAGACAO (60), E2E_SUITE_TIMEOUT_CONTAGEM
# (30) e E2E_SUITE_TIMEOUT_NEGATIVO (10, o timeout curto da
# confirmação negativa do passo 9).

set -uf

RAIZ=$(cd "$(dirname "$0")/../.." && pwd)
# shellcheck source=../../lib/esperar.sh
. "$RAIZ/lib/esperar.sh"

if [ "$#" -ne 2 ]; then
  printf 'uso: %s <driver-A> <driver-B>\n' "$0" >&2
  exit 2
fi
DRV_A=$1
DRV_B=$2
for d in "$DRV_A" "$DRV_B"; do
  if [ ! -x "$d" ]; then
    printf 'driver não executável: %s\n' "$d" >&2
    exit 2
  fi
done

HANDLE_A=alice@probe.local
HANDLE_B=bia@tested.local
RUN_ID=${E2E_RUN_ID:-contrato-1}
CORPUS_DIR=${E2E_CORPUS_DIR:-$RAIZ/corpus}
T_PROP=${E2E_SUITE_TIMEOUT_PROPAGACAO:-60}
T_CONT=${E2E_SUITE_TIMEOUT_CONTAGEM:-30}
T_NEG=${E2E_SUITE_TIMEOUT_NEGATIVO:-10}
export E2E_ESPERA_INTERVALO=${E2E_ESPERA_INTERVALO:-1}

OPS_CONHECIDAS="seguir postar responder curtir repostar bloquear deletar recebeu? seguidoras seguindo curtidas reposts sumiu?"

# Os drivers, no contexto do contrato de cada lado.
drv_a() {
  E2E_RUN_ID=$RUN_ID E2E_USUARIA=$HANDLE_A E2E_PAR=$HANDLE_B \
    E2E_CORPUS_DIR=$CORPUS_DIR "$DRV_A" "$@"
}
drv_b() {
  E2E_RUN_ID=$RUN_ID E2E_USUARIA=$HANDLE_B E2E_PAR=$HANDLE_A \
    E2E_CORPUS_DIR=$CORPUS_DIR "$DRV_B" "$@"
}

# ----------------------------------------------------------------
# Livro de verificações
# ----------------------------------------------------------------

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

TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
OUT=""
ERR=""
RC=0
# cap <comando...>: roda capturando stdout em OUT, stderr em
# ERR e o código de saída em RC.
cap() {
  OUT=$("$@" 2>"$TMP/err") && RC=0 || RC=$?
  ERR=$(cat "$TMP/err")
}

# espera_erro <nome> <ERR_ESPERADO> <comando...>: o comando
# tem que sair 2 com a primeira linha do stderr nomeando o
# erro esperado.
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

# ----------------------------------------------------------------
# Sondas do wait trigger (preservam o código do driver: erro
# de observação volta como erro, nunca como "ainda não")
# ----------------------------------------------------------------

# sonda_contem <função-driver> <operação-lista> <handle>
sonda_contem() {
  local drv=$1 op=$2 handle=$3 lista
  lista=$("$drv" "$op") || return $?
  printf '%s\n' "$lista" | grep -qx "$handle"
}

# sonda_contagem <função-driver> <operação-contagem> <alvo> <esperado>
sonda_contagem() {
  local drv=$1 op=$2 alvo=$3 esperado=$4 n
  n=$("$drv" "$op" "$alvo") || return $?
  [ "$n" = "$esperado" ]
}

# ----------------------------------------------------------------
# Forma: a cara do contrato, por lado
# ----------------------------------------------------------------

CAP_A=""
CAP_B=""

forma() {
  local rotulo=$1 drv=$2 par=$3

  cap "$drv" capacidades
  if [ "$RC" -ne 0 ]; then
    falha "forma/$rotulo: capacidades sai 0 (rc=$RC)"
    return 1
  fi
  ok "forma/$rotulo: capacidades sai 0"
  if [ "$rotulo" = "A" ]; then CAP_A=$OUT; else CAP_B=$OUT; fi

  local desconhecidas=""
  local op
  for op in $OUT; do
    case " $OPS_CONHECIDAS " in
      *" $op "*) ;;
      *) desconhecidas="$desconhecidas $op" ;;
    esac
  done
  if [ -z "$desconhecidas" ]; then
    ok "forma/$rotulo: capacidades só declara operações do contrato"
  else
    falha "forma/$rotulo: capacidades declara operações fora do contrato:$desconhecidas"
  fi

  if [ -z "$(printf '%s\n' "$OUT" | sort | uniq -d)" ]; then
    ok "forma/$rotulo: capacidades sem duplicadas"
  else
    falha "forma/$rotulo: capacidades tem operação duplicada"
  fi

  espera_erro "forma/$rotulo: operação desconhecida é ERR_DRIVER_INTERFACE" \
    ERR_DRIVER_INTERFACE "$drv" operacao-que-nao-existe
  espera_erro "forma/$rotulo: argumento faltando é ERR_DRIVER_INTERFACE" \
    ERR_DRIVER_INTERFACE "$drv" postar
  espera_erro "forma/$rotulo: corpus malformado é ERR_DRIVER_INTERFACE" \
    ERR_DRIVER_INTERFACE "$drv" postar X9

  if declara "$rotulo" postar; then
    espera_erro "forma/$rotulo: corpus inexistente é ERR_DRIVER_CORPUS" \
      ERR_DRIVER_CORPUS "$drv" postar P9
  else
    espera_erro "forma/$rotulo: postar não declarado é ERR_DRIVER_NAO_SUPORTADO" \
      ERR_DRIVER_NAO_SUPORTADO "$drv" postar P1
  fi

  # Toda operação NÃO declarada, invocada com argumentos
  # bem-formados, responde ERR_DRIVER_NAO_SUPORTADO.
  for op in $OPS_CONHECIDAS; do
    if declara "$rotulo" "$op"; then continue; fi
    case $op in
      seguir) espera_erro "forma/$rotulo: $op não suportado é nomeado" ERR_DRIVER_NAO_SUPORTADO "$drv" seguir "$par" ;;
      postar) espera_erro "forma/$rotulo: $op não suportado é nomeado" ERR_DRIVER_NAO_SUPORTADO "$drv" postar P1 ;;
      responder) espera_erro "forma/$rotulo: $op não suportado é nomeado" ERR_DRIVER_NAO_SUPORTADO "$drv" responder "https://exemplo.invalid/p/1" P1 ;;
      curtir) espera_erro "forma/$rotulo: $op não suportado é nomeado" ERR_DRIVER_NAO_SUPORTADO "$drv" curtir P1 ;;
      repostar) espera_erro "forma/$rotulo: $op não suportado é nomeado" ERR_DRIVER_NAO_SUPORTADO "$drv" repostar P1 ;;
      bloquear) espera_erro "forma/$rotulo: $op não suportado é nomeado" ERR_DRIVER_NAO_SUPORTADO "$drv" bloquear "$par" ;;
      deletar) espera_erro "forma/$rotulo: $op não suportado é nomeado" ERR_DRIVER_NAO_SUPORTADO "$drv" deletar P1 ;;
      recebeu?) espera_erro "forma/$rotulo: $op não suportado é nomeado" ERR_DRIVER_NAO_SUPORTADO "$drv" "recebeu?" P1 ;;
      seguidoras) espera_erro "forma/$rotulo: $op não suportado é nomeado" ERR_DRIVER_NAO_SUPORTADO "$drv" seguidoras ;;
      seguindo) espera_erro "forma/$rotulo: $op não suportado é nomeado" ERR_DRIVER_NAO_SUPORTADO "$drv" seguindo ;;
      curtidas) espera_erro "forma/$rotulo: $op não suportado é nomeado" ERR_DRIVER_NAO_SUPORTADO "$drv" curtidas P1 ;;
      reposts) espera_erro "forma/$rotulo: $op não suportado é nomeado" ERR_DRIVER_NAO_SUPORTADO "$drv" reposts P1 ;;
      sumiu?) espera_erro "forma/$rotulo: $op não suportado é nomeado" ERR_DRIVER_NAO_SUPORTADO "$drv" "sumiu?" P1 ;;
    esac
  done
}

# declara <A|B> <operação>: a operação consta das capacidades
# declaradas pelo lado.
declara() {
  local caps
  if [ "$1" = "A" ]; then caps=$CAP_A; else caps=$CAP_B; fi
  printf '%s\n' "$caps" | grep -qxF "$2"
}

# ----------------------------------------------------------------
# Cenário: a coreografia, nos passos que são de driver
# ----------------------------------------------------------------

PASSOS_PASSAM=0
PASSOS_FALHAM=0
PASSOS_NS=0
BLOQUEIO=""   # "", "falha" ou "suporte"
BLOQUEIO_CAUSA=""

veredito() {
  local n=$1 v=$2 nota=${3:-}
  case $v in
    passa)
      PASSOS_PASSAM=$((PASSOS_PASSAM + 1))
      printf 'passo %s: passa%s\n' "$n" "${nota:+ — $nota}"
      ;;
    falha)
      PASSOS_FALHAM=$((PASSOS_FALHAM + 1))
      printf 'passo %s: FALHA%s\n' "$n" "${nota:+ — $nota}"
      ;;
    nao-suportado)
      PASSOS_NS=$((PASSOS_NS + 1))
      printf 'passo %s: não suportado%s\n' "$n" "${nota:+ — $nota}"
      ;;
  esac
}

# portao <passo> <lado:op>...: 0 = roda; 1 = bloqueado por
# falha anterior; 2 = operação não declarada.
portao() {
  local n=$1
  shift
  if [ "$BLOQUEIO" = "falha" ]; then
    veredito "$n" falha "depende de: $BLOQUEIO_CAUSA"
    return 1
  fi
  if [ "$BLOQUEIO" = "suporte" ]; then
    veredito "$n" nao-suportado "depende de: $BLOQUEIO_CAUSA"
    return 1
  fi
  local par lado op
  for par in "$@"; do
    lado=${par%%:*}
    op=${par#*:}
    if ! declara "$lado" "$op"; then
      BLOQUEIO="suporte"
      BLOQUEIO_CAUSA="operação $op não declarada pelo lado $lado (passo $n)"
      veredito "$n" nao-suportado "$BLOQUEIO_CAUSA"
      return 2
    fi
  done
  return 0
}

bloqueia_falha() {
  BLOQUEIO="falha"
  BLOQUEIO_CAUSA=$1
}

# acao <passo> <comando...>: ação de driver tem que sair 0.
acao() {
  local n=$1
  shift
  cap "$@"
  if [ "$RC" -ne 0 ]; then
    veredito "$n" falha "ação $1 $2 saiu $RC: $(printf '%s\n' "$ERR" | head -n 1)"
    bloqueia_falha "passo $n"
    return 1
  fi
  return 0
}

# confirma <passo> <nome-da-espera> <timeout> <sonda>
confirma() {
  local n=$1 nome=$2 timeout=$3 sonda=$4
  local saida rc
  saida=$(esperar "$nome" "$sonda" "$timeout" 2>"$TMP/espera.err") && rc=0 || rc=$?
  if [ "$rc" -ne 0 ]; then
    veredito "$n" falha "confirmação $nome: $(head -n 1 "$TMP/espera.err")"
    bloqueia_falha "passo $n (confirmação $nome)"
    return 1
  fi
  return 0
}

REF_B_P1=""
REF_B_R=""

passo1() {
  portao 1 A:postar || return
  if acao 1 drv_a postar P1; then
    if [ -n "$OUT" ]; then
      veredito 1 passa "P1 da alice publicado, referência devolvida"
    else
      veredito 1 falha "postar P1 não devolveu referência"
      bloqueia_falha "passo 1"
    fi
  fi
}

passo2() {
  portao 2 B:seguir A:seguidoras B:seguindo || return
  acao 2 drv_b seguir "$HANDLE_A" || return
  confirma 2 PASSO2_SEGUIDORAS "$T_PROP" "sonda_contem drv_a seguidoras $HANDLE_B" || return
  confirma 2 PASSO2_SEGUINDO "$T_PROP" "sonda_contem drv_b seguindo $HANDLE_A" || return
  veredito 2 passa
}

passo3() {
  portao 3 A:seguir B:seguidoras || return
  acao 3 drv_a seguir "$HANDLE_B" || return
  confirma 3 PASSO3_SEGUIDORAS "$T_PROP" "sonda_contem drv_b seguidoras $HANDLE_A" || return
  veredito 3 passa
}

passo4() {
  portao 4 B:postar A:recebeu? || return
  if acao 4 drv_b postar P1; then
    REF_B_P1=$OUT
    if [ -z "$REF_B_P1" ]; then
      veredito 4 falha "postar P1 não devolveu referência"
      bloqueia_falha "passo 4"
      return
    fi
  else
    return
  fi
  confirma 4 PASSO4_RECEBEU "$T_PROP" 'drv_a "recebeu?" P1' || return
  veredito 4 passa
}

passo5() {
  portao 5 A:curtir B:curtidas A:postar B:recebeu? || return
  acao 5 drv_a curtir P1 || return
  confirma 5 PASSO5_CURTIDAS "$T_CONT" "sonda_contagem drv_b curtidas P1 1" || return
  if acao 5 drv_a postar P2; then
    if [ -z "$OUT" ]; then
      veredito 5 falha "postar P2 não devolveu referência"
      bloqueia_falha "passo 5"
      return
    fi
  else
    return
  fi
  confirma 5 PASSO5_RECEBEU "$T_PROP" 'drv_b "recebeu?" P2' || return
  veredito 5 passa

  # Comportamento: ação sobre estado já atingido é sucesso
  # (estado final desejado), e não duplica o fato.
  cap drv_b seguir "$HANDLE_A"
  if [ "$RC" -eq 0 ]; then
    ok "comportamento: seguir quem já segue é sucesso"
  else
    falha "comportamento: seguir quem já segue saiu $RC"
  fi
  cap drv_a curtir P1
  if [ "$RC" -eq 0 ]; then
    ok "comportamento: curtir o já curtido é sucesso"
  else
    falha "comportamento: curtir o já curtido saiu $RC"
  fi
  cap drv_b curtidas P1
  if [ "$RC" -eq 0 ] && [ "$OUT" = "1" ]; then
    ok "comportamento: curtida repetida não duplica a contagem"
  else
    falha "comportamento: contagem após curtida repetida é '$OUT' (esperado 1)"
  fi
}

passo6() {
  portao 6 B:curtir A:curtidas B:responder A:recebeu? || return
  acao 6 drv_b curtir P2 || return
  confirma 6 PASSO6_CURTIDAS "$T_CONT" "sonda_contagem drv_a curtidas P2 1" || return
  if acao 6 drv_b responder P2 P4; then
    REF_B_R=$OUT
    if [ -z "$REF_B_R" ]; then
      veredito 6 falha "responder não devolveu referência"
      bloqueia_falha "passo 6"
      return
    fi
  else
    return
  fi
  confirma 6 PASSO6_RECEBEU "$T_PROP" "drv_a \"recebeu?\" $REF_B_R" || return
  veredito 6 passa
}

passo7() {
  portao 7 A:repostar B:reposts || return
  acao 7 drv_a repostar "$REF_B_R" || return
  confirma 7 PASSO7_REPOSTS "$T_CONT" "sonda_contagem drv_b reposts $REF_B_R 1" || return
  veredito 7 passa
}

passo8() {
  portao 8 B:deletar A:sumiu? B:sumiu? || return
  acao 8 drv_b deletar P1 || return
  confirma 8 PASSO8_SUMIU_PAR "$T_PROP" 'drv_a "sumiu?" P1' || return
  confirma 8 PASSO8_SUMIU_PROPRIO "$T_PROP" "drv_b \"sumiu?\" $REF_B_P1" || return
  veredito 8 passa

  cap drv_b deletar P1
  if [ "$RC" -eq 0 ]; then
    ok "comportamento: deletar o já deletado é sucesso"
  else
    falha "comportamento: deletar o já deletado saiu $RC"
  fi
  espera_erro "comportamento: contagem de post inexistente é ERR_DRIVER_ALVO" \
    ERR_DRIVER_ALVO drv_b curtidas "https://exemplo.invalid/post/inexistente"
}

passo9() {
  portao 9 A:bloquear B:postar A:recebeu? || return
  acao 9 drv_a bloquear "$HANDLE_B" || return
  acao 9 drv_b postar P3 || return
  # Confirmação negativa: a espera pelo P3 tem que estourar
  # por timeout nomeado — nem confirmar, nem errar.
  local saida rc
  saida=$(esperar RECEBEU_P3 'drv_a "recebeu?" P3' "$T_NEG" 2>&1) && rc=0 || rc=$?
  if [ "$rc" -eq 1 ] && printf '%s' "$saida" | grep -q 'ERR_ESPERA_RECEBEU_P3'; then
    veredito 9 passa "P3 não chegou dentro do timeout curto"
  elif [ "$rc" -eq 0 ]; then
    veredito 9 falha "P3 chegou apesar do bloqueio"
    bloqueia_falha "passo 9"
  else
    veredito 9 falha "confirmação negativa inconclusiva (rc=$rc): $(printf '%s\n' "$saida" | head -n 1)"
    bloqueia_falha "passo 9"
  fi
}

# ----------------------------------------------------------------
# Execução
# ----------------------------------------------------------------

printf 'suíte de contrato — A (test server): %s\n' "$DRV_A"
printf 'suíte de contrato — B (SUT): %s\n' "$DRV_B"
printf 'run_id: %s; corpus: %s\n' "$RUN_ID" "$CORPUS_DIR"

forma A drv_a "$HANDLE_B"
forma B drv_b "$HANDLE_A"

passo1
passo2
passo3
passo4
passo5
passo6
passo7
passo8
passo9

printf '%s\n' '---'
printf 'verificações: %d, falhas: %d\n' "$TOTAL" "$FALHAS"
printf 'passos: %d passam, %d falham, %d não suportados\n' \
  "$PASSOS_PASSAM" "$PASSOS_FALHAM" "$PASSOS_NS"
if [ "$FALHAS" -eq 0 ] && [ "$PASSOS_FALHAM" -eq 0 ]; then
  printf 'SUÍTE: VERDE\n'
  exit 0
fi
printf 'SUÍTE: VERMELHA\n'
exit 1
