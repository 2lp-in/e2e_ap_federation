#!/usr/bin/env bash
# esperar — o wait trigger do instrumento (SPEC-001, seção
# «Wait trigger com confirmação»): polling com critério
# observável, nunca tempo fixo. `sleep` só existe aqui
# dentro, como intervalo entre sondas; quem libera o passo
# seguinte é a sonda passar, nunca o relógio.
#
# Uso (assinatura da SPEC):
#
#   esperar <nome> <sonda> <timeout>
#
#   <nome>    nome da espera; o timeout vira a falha nomeada
#             ERR_ESPERA_<NOME>.
#   <sonda>   comando (string) avaliado a cada sondagem. Sai
#             0 quando o fato esperado é observável; sai 1
#             quando ainda não; sair com qualquer outro
#             código é ERRO da sonda (ex.: ERR_DRIVER_* de
#             uma observação) e aborta a espera na hora,
#             propagando o erro — sonda que erra não é sonda
#             que não achou.
#   <timeout> segundos até desistir.
#
# Em sucesso, imprime no stdout a última saída da sonda (a
# evidência: uma referência de post, uma contagem) e sai 0.
# O registro da espera (nome, sonda, tempo decorrido) vai
# pro stderr, que é o log da rodada. Em timeout, imprime
# ERR_ESPERA_<NOME> com a última saída da sonda no stderr e
# sai 1.
#
# Intervalo entre sondas: E2E_ESPERA_INTERVALO (segundos,
# padrão 2). Timeouts por classe de espera, constantes de
# quem chama — os padrões da SPEC moram aqui:
#   ESPERA_TIMEOUT_BOOT       (padrão 180)
#   ESPERA_TIMEOUT_PROPAGACAO (padrão 120)
#   ESPERA_TIMEOUT_CONTAGEM   (padrão 60)
# ajustáveis por E2E_TIMEOUT_BOOT / E2E_TIMEOUT_PROPAGACAO /
# E2E_TIMEOUT_CONTAGEM.

ESPERA_TIMEOUT_BOOT=${E2E_TIMEOUT_BOOT:-180}
ESPERA_TIMEOUT_PROPAGACAO=${E2E_TIMEOUT_PROPAGACAO:-120}
ESPERA_TIMEOUT_CONTAGEM=${E2E_TIMEOUT_CONTAGEM:-60}

esperar() {
  local nome=$1 sonda=$2 timeout=$3
  local intervalo=${E2E_ESPERA_INTERVALO:-2}
  local inicio=$SECONDS decorrido=0
  local saida="" rc=0

  while :; do
    saida=$(eval "$sonda" 2>&1) && rc=0 || rc=$?
    if [ "$rc" -eq 0 ]; then
      printf '[esperar] %s: confirmado em %ss (sonda: %s)\n' \
        "$nome" "$decorrido" "$sonda" >&2
      [ -n "$saida" ] && printf '%s\n' "$saida"
      return 0
    fi
    if [ "$rc" -ne 1 ]; then
      printf '%s\n' "$saida" >&2
      printf '[esperar] %s: sonda errou (rc=%s) em %ss; espera abortada\n' \
        "$nome" "$rc" "$decorrido" >&2
      return "$rc"
    fi
    if [ "$decorrido" -ge "$timeout" ]; then
      printf 'ERR_ESPERA_%s: timeout de %ss; sonda: %s; última saída da sonda: %s\n' \
        "$nome" "$timeout" "$sonda" "$saida" >&2
      return 1
    fi
    sleep "$intervalo"
    decorrido=$((SECONDS - inicio))
  done
}
