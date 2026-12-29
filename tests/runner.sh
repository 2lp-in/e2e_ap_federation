#!/usr/bin/env bash
# tests/runner.sh — testes do executor da coreografia
# (runner/rodada.sh, ticket #6) SEM contêiner e sem
# rede: a coreografia INTEIRA roda contra os stubs dos
# dois lados, nas configurações que importam:
#
#   1. falso × falso — o mundo onde tudo é suportado:
#      os 11 passos passam, incluindo a confirmação
#      negativa do passo 9 e a derrubada do passo 10.
#      É a prova de que a máquina do runner está certa.
#   2. gotosocial × trama — o pareamento real da rodada
#      inaugural: passo 0 e 1 passam, o passo 2 é
#      "não suportado" (o Trama não segue, lumen/trama#101)
#      e a cascata de dependências é nomeada passo a
#      passo; o passo 10 derruba. É o veredito honesto
#      que a rodada viva vai confirmar ou refutar.
#
# Nas duas: o pacote de auditoria é conferido peça por
# peça (rodada.json, passos.jsonl com 11 linhas e os
# vereditos esperados, transcrição, logs, corpus
# renderizado) e a tabela de interoperabilidade ganha
# exatamente uma linha — numa cópia temporária, nunca
# na tabela de verdade.
#
# E duas configurações do pacote sem segredo (ticket
# #37), a correção pós-preparação da rodada inaugural:
#   3. provisionamento real sobre os stubs, com senhas
#      canário — a rodada fecha verde e nenhum arquivo
#      do pacote contém canário nem token gerado (os
#      wrappers resolvem o token na invocação, do .env
#      do harness, fora do pacote);
#   4. o vazamento plantado — um driver que ecoa o
#      token na transcrição: a varredura do fechamento
#      morre ERR_PACOTE_SEGREDO antes da linha da
#      tabela, sem escrever o valor no erro.
#   5. a falha plantada no provisionamento do segundo
#      lado (ticket #39) — a rodada morre nomeada com a
#      saída original, e a derrubada dos dois projetos
#      acontece pelo trap de saída, sem passo 10: a
#      limpeza é estrutural, não um passo da
#      coreografia. E a ordem da derrubada (ticket
#      #41): o down do Trama antes do do GoToSocial,
#      afirmada aqui e na configuração 3 — quem usa a
#      rede externa sai antes de quem a possui.
#   16. o pacote parcial do abort (ticket #104) — o
#       mesmo mundo da configuração 5, três rodadas:
#       a do abort limpo (o trap colhe os logs dos
#       dois lados ANTES da derrubada e monta o pacote
#       parcial: passos como "não executado",
#       rodada.json com a marca da abortada e o erro
#       nomeado, corpus renderizado, tabela sem
#       linha, nenhum segredo da rodada no pacote);
#       a da colheita quebrada (o logs do stub falha:
#       a rodada segue morrendo com o erro e a saída
#       originais, e a falha da colheita fica
#       registrada no pacote); e a do log vazado (o
#       conteúdo plantado do log carrega a senha
#       canário da rodada: a varredura do pacote
#       parcial remove os arquivos ofensores e
#       registra a remoção, sem o valor).
#
# A mutação da ph7 do #104 (manual, sobre o
# runner/rodada.sh): 5/5 mortos — sem a chamada da
# colheita no encerra (15 falhas: o pacote parcial
# some, a família inteira do vermelho da ph4); o
# encerra saindo 0 por cima do abort (4 falhas: as
# afirmações da saída 2 original — a colheita não
# mascara o erro); a derrubada antes da colheita
# (1: a ordem logs×down da configuração 16); a
# colheita sem a varredura (3: a rodada do log
# vazado); e o fecha_pacote sem a marca FECHANDO
# (1: a afirmação do caminho feliz na configuração
# 3, que nasceu da análise desta mutação — sem a
# marca, o trap reescrevia o pacote fechado como
# pacote de abort). Controle verde: 235
# verificações, 0 falhas.
#
# E as duas configurações do archelon (ticket #50,
# filho B do #19), o segundo SUT selecionável:
#   8. gotosocial × archelon sem provisionamento —
#      os drivers reais sobre os stubs: o archelon
#      declara as 13 operações, então a coreografia
#      roda INTEIRA e os 11 passos passam (o contraste
#      com a configuração 2, onde o Trama derruba os
#      passos 2–9 por lacuna nomeada); e o rodada.json
#      nomeia o SUT pelos padrões do runner (Archelon
#      + a versão da release), sem E2E_SUT_NOME/VERSAO.
#   9. provisionamento real conjunto com o archelon —
#      os dois provisionamentos sobre os stubs, com o
#      download da release simulado: token do archelon
#      fora do pacote (a varredura o cobre), a CA do
#      archelon anexada ao bundle do GtS com restart,
#      archelon.log no pacote e a derrubada archelon
#      antes de GtS.
#
# E as configurações do Mastodon (ticket #69, filho
# B do #7), o terceiro SUT selecionável:
#   10. gotosocial × mastodon sem provisionamento —
#       os drivers reais sobre os stubs: o Mastodon
#       declara as 13 operações, então a coreografia
#       roda INTEIRA e os 11 passos passam (como o
#       archelon, contra o Trama da configuração 2);
#       e o rodada.json nomeia o SUT pelos padrões
#       do runner (Mastodon + a linha pinada do
#       harness, 5.0.4), sem E2E_SUT_NOME/VERSAO.
#   11. provisionamento real conjunto com o
#       mastodon — os dois provisionamentos sobre os
#       stubs: o token e os segredos da instância
#       que o provisionamento gerar fora do pacote
#       (a varredura os cobre), a CA do mastodon
#       anexada ao bundle do GtS com restart,
#       mastodon.log no pacote e a derrubada
#       mastodon antes de GtS.
#   12. os tetos e a janela da decisão do #70 no
#       orçamento do runner: a soma dos cinco
#       serviços do Mastodon lida do compose
#       versionado (2944 MiB / 2,00 CPU) cabe no
#       teto que o runner afirma pra esta
#       configuração (3072 MiB — a pré-checagem
#       morre ERR_BANCADA_SEM_JANELA um MiB abaixo
#       de teto + reserva e passa no exato) e NÃO
#       cabe no envelope antigo de 1024 MiB dos
#       SUTs leves — que seguem no envelope deles,
#       com o pino dos dois lados da fronteira (o
#       teto novo é desta configuração, não global);
#       e a janela de boot do provisionamento do
#       Mastodon é a orçada em minutos (600s), não
#       os 180s genéricos.
#
# E as configurações do Pixelfed (ticket #83, filho
# B do #8), o quarto SUT selecionável:
#   13. gotosocial × pixelfed sem provisionamento —
#       os drivers reais sobre os stubs: o Pixelfed
#       declara 12 das 13 operações (o `postar` fora
#       pela divergência nº 1 do mapa do #8), então
#       o veredito honesto NÃO é o placar cheio dos
#       SUTs de 13: os passos 0–3 passam, o passo 4
#       é "não suportado" nomeado (a operação postar
#       não declarada pelo lado do SUT), os passos
#       5–9 herdam o veredito nomeado como
#       dependentes e o passo 10 derruba — placar
#       5/0/6, rodada SEM FALHAS ("não suportado"
#       não reprova: é o veredito da SPEC-001 pra
#       capacidade não declarada); e o rodada.json
#       nomeia o SUT pelos padrões do runner
#       (Pixelfed + a linha pinada do harness,
#       0.15.2), sem E2E_SUT_NOME/VERSAO.
#   14. provisionamento real conjunto com o
#       pixelfed — os dois provisionamentos sobre
#       os stubs: o token e os segredos da instância
#       que o provisionamento gerar fora do pacote
#       (a varredura os cobre: o token, o APP_KEY e
#       as senhas do MySQL), a CA do pixelfed
#       anexada ao bundle do GtS com restart,
#       pixelfed.log no pacote e a derrubada
#       pixelfed antes de GtS.
#   15. os tetos da classe pesada no orçamento do
#       runner: a soma dos cinco serviços do
#       Pixelfed lida do compose versionado (3072
#       MiB / 1,90 CPU) é exatamente o teto que o
#       runner afirma pra esta configuração (3072
#       MiB — a pré-checagem morre
#       ERR_BANCADA_SEM_JANELA um MiB abaixo de
#       teto + reserva e passa no exato) e NÃO cabe
#       no envelope de 1024 MiB dos SUTs leves; e a
#       janela de boot do provisionamento do
#       Pixelfed é a orçada em minutos (600s), não
#       os 180s genéricos.
#
# E as configurações do Misskey (ticket #113, filho
# B do #9), o quinto SUT selecionável:
#   17. gotosocial × misskey sem provisionamento —
#       os drivers reais sobre os stubs: o Misskey
#       declara as 13 operações, então a coreografia
#       roda INTEIRA e os 11 passos passam (como o
#       archelon e o Mastodon — a régua declarada
#       desta configuração); e o rodada.json nomeia
#       o SUT pelos padrões do runner (Misskey + a
#       linha pinada do harness, 2026.12.0), sem
#       E2E_SUT_NOME/VERSAO.
#   18. provisionamento real conjunto com o
#       misskey — os dois provisionamentos sobre os
#       stubs: o token da bia, o token da raiz e os
#       segredos da instância que o provisionamento
#       gerar fora do pacote (a varredura os cobre:
#       a senha do Postgres e o setupPassword), a
#       CA do misskey anexada ao bundle do GtS com
#       restart, misskey.log no pacote e a derrubada
#       misskey antes de GtS.
#   19. os tetos da classe pesada no orçamento do
#       runner: a soma dos três serviços do Misskey
#       lida do compose versionado (2816 MiB / 1,75
#       CPU) cabe no teto que o runner afirma pra
#       esta configuração (3072 MiB — a pré-checagem
#       morre ERR_BANCADA_SEM_JANELA um MiB abaixo
#       de teto + reserva e passa no exato) e NÃO
#       cabe no envelope de 1024 MiB dos SUTs leves;
#       e a janela de boot do provisionamento do
#       Misskey é a orçada em minutos (600s), não os
#       180s genéricos.
#
# E as configurações do Lemmy (ticket #131, filho B
# do #126), o sexto SUT selecionável — a LINHA
# PADRÃO com a adaptação-mãe do mapa (a decisão do
# #126: a coreografia não se dobra; a coreografia
# própria do Lemmy é o filho C, #132):
#   20. gotosocial × lemmy sem provisionamento —
#       os drivers reais sobre os stubs: o Lemmy
#       declara 8 das 13 operações e o conteúdo mora
#       na comunidade, então o veredito honesto é o
#       da régua declarada adaptada ao mundo do
#       stub: os passos 0, 1, 3 (adaptado: a alice
#       assina a COMUNIDADE), 4, 8, 9 e 10 passam —
#       o 9 pelo corte de observação do driver, que
#       é a resposta do mundo do stub à medição
#       aberta do R3 —, os passos 5 e 6 falham por
#       desenho (o post avulso de Person não é
#       ingerido; o 5 na confirmação do recebimento
#       do P2, NÃO na contagem de votos do P1 — a
#       afirmação que prova a correção do curtidas
#       do driver, que resolvia o post do par em vez
#       do próprio) e os passos 2 e 7 são "não
#       suportado" nomeados (seguir Person e
#       repostar não são modelados; o 7 por
#       declaração, não por cascata do 5); placar
#       7/2/2, rodada COM FALHAS (as declaradas); e
#       o rodada.json nomeia o SUT pelos padrões do
#       runner (Lemmy + a linha pinada do harness,
#       0.19.22), sem E2E_SUT_NOME/VERSAO.
#   21. provisionamento real conjunto com o lemmy —
#       os dois provisionamentos sobre os stubs: a
#       rodada completa a coreografia com os passos
#       declarados falhando (sai 1, como a
#       configuração 20), o token da bia e os
#       segredos da instância que o provisionamento
#       gerar fora do pacote (a varredura os cobre:
#       a senha do Postgres, a senha do admin do
#       bloco setup e a chave do pictrs), a CA do
#       lemmy anexada à loja do GtS com restart,
#       lemmy.log no pacote e a derrubada lemmy
#       antes de GtS.
#   22. os tetos da classe pesada no orçamento do
#       runner: a soma dos três serviços do Lemmy
#       lida do compose versionado (1792 MiB / 1,75
#       CPU) cabe no teto que o runner afirma pra
#       esta configuração (3072 MiB — a pré-checagem
#       morre ERR_BANCADA_SEM_JANELA um MiB abaixo
#       de teto + reserva e passa no exato) e NÃO
#       cabe no envelope de 1024 MiB dos SUTs leves;
#       e a janela de boot do provisionamento do
#       Lemmy é a orçada em minutos (600s), não os
#       180s genéricos.
#   23. gotosocial × lemmy na COREOGRAFIA DO LEMMY
#       (ticket #132) — o mesmo mundo da
#       configuração 20 com E2E_COREOGRAFIA=grupo: a
#       trilha de grupo roda inteira e a régua
#       declarada é o placar cheio (11/0/0, saída
#       0): a alice assina a comunidade, o P1 da bia
#       chega pelo Announce, o voto conta, o fio de
#       comentários atravessa nos dois sentidos, a
#       foto chega, o bloqueio local da bia corta a
#       observação dela e a deleção some dos dois
#       lados. O pacote registra a escolha (o campo
#       coreografia do rodada.json) e a nota da
#       linha da tabela nomeia a trilha. E a seleção
#       errada morre nomeada antes de qualquer
#       passo: grupo com outro SUT e valor
#       desconhecido são ERR_BANCADA_CONFIG (saída
#       2) — a seleção errada não roda a linha
#       errada em silêncio.
#
# A mutação da ph7 do #131 (manual, sobre o
# runner/rodada.sh e o drivers/lemmy/driver.sh):
# 6/6 mortos — o passo 2 sem a forma do Lemmy (a
# cascata volta: 15 falhas, os passos 4/8/9 viram
# dependentes); o passo 3 assinando a bia em vez
# da comunidade (9: a confirmação
# PASSO3_SEGUINDO_COMUNIDADE morre e cascateia);
# a liberação da falha do passo 5 sem casar nunca
# (3: os passos 8 e 9 herdam a falha e o placar
# muda); o passo 7 sem o veredito por declaração
# (3: ele vira "falha — depende de: passo 5" e o
# placar vai a 7/3/1); o curtidas do driver
# resolvendo pelo par outra vez (1, na suíte do
# driver: a verificação do curtidas P3); e o teto
# do Lemmy de volta ao envelope leve (2: a
# fronteira da pré-checagem não morde mais).
# Controle verde: 341 verificações, 0 falhas.
# (A campanha rodou em duas metades: um restart
# do runtime matou a primeira no meio do quarto
# mutante e apagou o log em /tmp; as contagens da
# primeira metade foram lidas do log antes da
# perda, e a segunda metade rodou com o log em
# /home.)
#
# A mutação da ph7 do #132 (manual, sobre o
# runner/rodada.sh e os stubs do lemmy e do
# gotosocial): 5/5 mortos — o despacho da
# execução ignorando a seleção (a trilha nunca
# roda: 14 falhas, a configuração 23 volta à
# linha padrão); a validação grupo×SUT desligada
# (2: as duas sondas da seleção errada); a
# comunidade do comentário sem a derivação do
# post pai no stub do Lemmy (10: o passo 6 morre
# no curtir — o comentário remoto some da
# listagem da comunidade — e cascateia); a busca
# do stub do GtS outra vez só na forma da rede
# falsa (10: o passo 6 morre na confirmação
# GRUPO6_RECEBEU — a resposta da bia, cuja
# referência é a do produto, fica irresolúvel); e
# a resposta do stub do GtS sem a referência
# canônica do alvo (10: o comentário da alice
# nasce ligado a um post inexistente e o passo 6
# morre). Controle verde: 373 verificações, 0
# falhas.
#
# E a correção da contagem da tabela (ticket #50): a
# suíte copiava a tabela de verdade e afirmava o
# TOTAL de linhas de dados — que era 1 enquanto a
# tabela não tinha linha nenhuma. A primeira linha
# real (ticket #47) quebrou a afirmação na main: a
# forma certa é fotografar a contagem ANTES e afirmar
# o DELTA (rodada verde: +1; rodada morta/suja: +0).
#
# E as três guardas do ticket #45, da rodada inaugural
# na main 29887a7 (dois provisionamentos verdes pela
# primeira vez, a coreografia executada — e o placar
# 2 passam/9 falham de defeitos do caminho do runner):
#   6. o boot pós-restart conjunto — com as raízes de
#      CA distintas por harness (stub do docker), o
#      append e o restart conjunto do provisiona()
#      acontecem de verdade na configuração 3, que
#      também afirma a coleta de logs ANTES da
#      derrubada (a ordem na sequência do stub) e o
#      conteúdo dos logs do pacote; e a configuração 6
#      arma o knob E2E_STUB_BOOT_FALHA_ATE: a API do
#      GtS responde 503 em tudo depois do restart até
#      as sondas de boot confirmarem — sem a espera
#      nomeada do runner, o passo 1 bate no 503 e cai;
#   7. a causa nomeada — um driver que falha no postar
#      com ruído de compose no stderr ANTES da linha
#      ERR_DRIVER_*: o passos.jsonl e a tabela têm que
#      registrar a causa nomeada que viaja pelo arquivo
#      .err, não o vazio do subshell nem a primeira
#      linha cega.

set -u

RAIZ=$(cd "$(dirname "$0")/.." && pwd)
STUB_DOCKER=$RAIZ/tests/stubs/docker.sh
STUB_GTS=$RAIZ/tests/stubs/gotosocial-curl.sh
STUB_TRAMA=$RAIZ/tests/stubs/trama-curl.sh
STUB_ARCH=$RAIZ/tests/stubs/archelon-curl.sh
STUB_MAST=$RAIZ/tests/stubs/mastodon-curl.sh
STUB_PIX=$RAIZ/tests/stubs/pixelfed-curl.sh
STUB_MIS=$RAIZ/tests/stubs/misskey-curl.sh
STUB_LEM=$RAIZ/tests/stubs/lemmy-curl.sh
DRV_FALSO=$RAIZ/drivers/falso/driver.sh
DRV_GTS=$RAIZ/drivers/gotosocial/driver.sh
DRV_TRAMA=$RAIZ/drivers/trama/driver.sh
DRV_ARCH=$RAIZ/drivers/archelon/driver.sh
DRV_MAST=$RAIZ/drivers/mastodon/driver.sh
DRV_PIX=$RAIZ/drivers/pixelfed/driver.sh
DRV_MIS=$RAIZ/drivers/misskey/driver.sh
DRV_LEM=$RAIZ/drivers/lemmy/driver.sh
RODADA=$RAIZ/runner/rodada.sh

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
confere() {
  if [ "$2" = "$3" ]; then ok "$1"; else falha "$1 (esperado: $3; veio: $2)"; fi
}

# veredito <pacote> <passo>: o veredito do passo no
# passos.jsonl do pacote.
veredito() {
  jq -r --argjson p "$2" \
    'select(.passo == $p) | .veredito' "$1/passos.jsonl"
}

# ordem_down <docker.log>: a sequência de projetos
# dos downs que o stub registrou (`seq down
# projeto=`), na ordem em que aconteceram — é ela
# que a guarda do ticket #41 confere (Trama antes
# de GtS, não só a contagem).
ordem_down() {
  grep 'seq down projeto=' "$1" 2>/dev/null \
    | sed 's/.*projeto=//' | tr '\n' ' '
}

# linhas_tabela <tabela>: quantas linhas de dados a
# tabela tem — a contagem que as configurações
# fotografam ANTES da rodada pra afirmar o DELTA
# depois (a correção do ticket #50: o total absoluto
# quebrou quando a tabela ganhou a primeira linha
# real, no ticket #47)
linhas_tabela() {
  grep -c '^| 20' "$1" 2>/dev/null || true
}

# mundo <dir>: a base comum (stub do docker no PATH,
# harness copiados, tabela temporária, egress negado).
mundo() {
  local tmp=$1
  mkdir -p "$tmp/bin" "$tmp/rede" "$tmp/saida" \
    "$tmp/h-gts" "$tmp/h-trama" "$tmp/h-archelon" \
    "$tmp/h-mastodon" "$tmp/h-pixelfed" "$tmp/h-misskey" \
    "$tmp/h-lemmy"
  cp "$STUB_DOCKER" "$tmp/bin/docker"
  chmod +x "$tmp/bin/docker"
  cp -r "$RAIZ/servidores/gotosocial/." "$tmp/h-gts/"
  cp -r "$RAIZ/servidores/trama/." "$tmp/h-trama/"
  cp -r "$RAIZ/servidores/archelon/." "$tmp/h-archelon/"
  cp -r "$RAIZ/servidores/mastodon/." "$tmp/h-mastodon/"
  cp -r "$RAIZ/servidores/pixelfed/." "$tmp/h-pixelfed/"
  cp -r "$RAIZ/servidores/misskey/." "$tmp/h-misskey/"
  cp -r "$RAIZ/servidores/lemmy/." "$tmp/h-lemmy/"
  rm -f "$tmp/h-gts/.env" "$tmp/h-trama/.env" \
    "$tmp/h-archelon/.env" "$tmp/h-mastodon/.env" \
    "$tmp/h-pixelfed/.env" "$tmp/h-misskey/.env" \
    "$tmp/h-lemmy/.env"
  cp "$RAIZ/docs/INTEROPERABILIDADE.md" "$tmp/tabela.md"
  # a sonda de egress: alcançar fora da rede FALHA
  cat >"$tmp/bin/egress" <<'EOF'
#!/usr/bin/env bash
exit 1
EOF
  chmod +x "$tmp/bin/egress"
}

roda_runner() {
  # roda_runner <tmp> <run_id>: roda o executor com o
  # ambiente que o chamador preparou (DRV_A/DRV_B...).
  local tmp=$1 run=$2
  PATH="$tmp/bin:$PATH" \
    E2E_RUN_ID="$run" \
    E2E_PULAR_PROVISIONAMENTO=1 \
    E2E_SAIDA_DIR="$tmp/saida" \
    E2E_TABELA="$tmp/tabela.md" \
    E2E_SONDA_EGRESS="$tmp/bin/egress" \
    E2E_SUT="${E2E_SUT:-trama}" \
    E2E_COREOGRAFIA="${E2E_COREOGRAFIA:-padrao}" \
    E2E_GTS_DIRETORIO="$tmp/h-gts" \
    E2E_TRAMA_DIRETORIO="$tmp/h-trama" \
    E2E_ARCHELON_DIRETORIO="$tmp/h-archelon" \
    E2E_MASTODON_DIRETORIO="$tmp/h-mastodon" \
    E2E_PIXELFED_DIRETORIO="$tmp/h-pixelfed" \
    E2E_MISSKEY_DIRETORIO="$tmp/h-misskey" \
    E2E_LEMMY_DIRETORIO="$tmp/h-lemmy" \
    E2E_MEM_LIVRE_MB="${E2E_TESTE_MEM_LIVRE_MB:-999999}" \
    E2E_ESPERA_INTERVALO=0.2 \
    E2E_TIMEOUT_PROPAGACAO=15 E2E_TIMEOUT_CONTAGEM=10 \
    E2E_TIMEOUT_NEGATIVO=3 E2E_TIMEOUT_BOOT=10 \
    bash "$RODADA" 2>"$tmp/runner.err"
}

roda_runner_real() {
  # roda_runner_real <tmp> <run_id>: o executor SEM
  # pular o provisionamento (ticket #37) — os dois
  # provisionamentos rodam sobre o stub do docker, os
  # wrappers gerados falam com os stubs de API de cada
  # lado (o despacho é pelo compose, no stub do docker)
  # e os drivers reais executam a coreografia.
  local tmp=$1 run=$2
  PATH="$tmp/bin:$PATH" \
    TMPDIR="$tmp/host-tmp" \
    E2E_RUN_ID="$run" \
    E2E_SAIDA_DIR="$tmp/saida" \
    E2E_TABELA="$tmp/tabela.md" \
    E2E_SONDA_EGRESS="$tmp/bin/egress" \
    E2E_SUT="${E2E_SUT:-trama}" \
    E2E_GTS_DIRETORIO="$tmp/h-gts" \
    E2E_TRAMA_DIRETORIO="$tmp/h-trama" \
    E2E_ARCHELON_DIRETORIO="$tmp/h-archelon" \
    E2E_MASTODON_DIRETORIO="$tmp/h-mastodon" \
    E2E_PIXELFED_DIRETORIO="$tmp/h-pixelfed" \
    E2E_MISSKEY_DIRETORIO="$tmp/h-misskey" \
    E2E_LEMMY_DIRETORIO="$tmp/h-lemmy" \
    E2E_GTS_DRIVER="$DRV_GTS" \
    E2E_TRAMA_DRIVER="$DRV_TRAMA" \
    E2E_ARCHELON_DRIVER="$DRV_ARCH" \
    E2E_MASTODON_DRIVER="$DRV_MAST" \
    E2E_PIXELFED_DRIVER="$DRV_PIX" \
    E2E_MISSKEY_DRIVER="$DRV_MIS" \
    E2E_LEMMY_DRIVER="$DRV_LEM" \
    E2E_GTS_STUB_REDE="$tmp/rede" \
    E2E_TRAMA_STUB_REDE="$tmp/rede" \
    E2E_ARCHELON_STUB_REDE="$tmp/rede" \
    E2E_MASTODON_STUB_REDE="$tmp/rede" \
    E2E_PIXELFED_STUB_REDE="$tmp/rede" \
    E2E_MISSKEY_STUB_REDE="$tmp/rede" \
    E2E_LEMMY_STUB_REDE="$tmp/rede" \
    E2E_GTS_STUB_CURL="$STUB_GTS" \
    E2E_TRAMA_STUB_CURL="$STUB_TRAMA" \
    E2E_ARCHELON_STUB_CURL="$STUB_ARCH" \
    E2E_MASTODON_STUB_CURL="$STUB_MAST" \
    E2E_PIXELFED_STUB_CURL="$STUB_PIX" \
    E2E_MISSKEY_STUB_CURL="$STUB_MIS" \
    E2E_LEMMY_STUB_CURL="$STUB_LEM" \
    E2E_LEMMY_STUB_DIR="$tmp/h-lemmy" \
    E2E_TRAMA_STUB_DIR="$tmp/h-trama" \
    E2E_ARCHELON_STUB_DIR="$tmp/h-archelon" \
    E2E_MASTODON_STUB_DIR="$tmp/h-mastodon" \
    E2E_PIXELFED_STUB_DIR="$tmp/h-pixelfed" \
    E2E_MISSKEY_STUB_DIR="$tmp/h-misskey" \
    E2E_MEM_LIVRE_MB=999999 \
    E2E_ESPERA_INTERVALO=0.2 \
    E2E_TIMEOUT_PROPAGACAO=15 E2E_TIMEOUT_CONTAGEM=10 \
    E2E_TIMEOUT_NEGATIVO=3 E2E_TIMEOUT_BOOT=15 \
    bash "$RODADA" 2>"$tmp/runner.err"
}

# ================================================================
# Configuração 1: falso × falso — tudo passa
# ================================================================

T1=$(mktemp -d)
mundo "$T1"
ANTES1=$(linhas_tabela "$T1/tabela.md")
mkdir -p "$T1/rede"
cat >"$T1/bin/drv-a" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T1/rede
exec $DRV_FALSO "\$@"
EOF
cat >"$T1/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T1/rede
exec $DRV_FALSO "\$@"
EOF
chmod +x "$T1/bin/drv-a" "$T1/bin/drv-b"

OUT=$(E2E_DRV_A="$T1/bin/drv-a" E2E_DRV_B="$T1/bin/drv-b" \
  E2E_TEST_SERVER_NOME="Falso" E2E_SUT_NOME="Falso" \
  roda_runner "$T1" rodada-falso-1) && RC=0 || RC=$?
PACOTE=$T1/saida/rodada-rodada-falso-1

confere "falso×falso: o runner sai 0" "$RC" "0"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "falso×falso: o pacote existe com passos.jsonl"
  confere "falso×falso: 11 passos registrados" \
    "$(wc -l <"$PACOTE/passos.jsonl" | tr -d ' ')" "11"
  for p in 0 1 2 3 4 5 6 7 8 9 10; do
    confere "falso×falso: passo $p passa" \
      "$(veredito "$PACOTE" "$p")" "passa"
  done
  # no modo sem provisionamento o runner não subiu
  # nada: a derrubada estrutural é no-op (a marca
  # SUBIU guarda a função derruba) e nenhum down é
  # invocado — quem não subiu não derruba
  confere "falso×falso: sem subida, nenhum down é invocado" \
    "$(ordem_down "$T1/rede/docker.log")" ""
else
  falha "falso×falso: pacote não foi gerado: $OUT / $(cat "$T1/runner.err")"
fi
if [ -f "$PACOTE/rodada.json" ] \
  && [ "$(jq -r .run_id "$PACOTE/rodada.json")" = "rodada-falso-1" ] \
  && [ "$(jq -r .estagio "$PACOTE/rodada.json")" = "R" ]; then
  ok "falso×falso: rodada.json com run_id e estágio R"
else
  falha "falso×falso: rodada.json"
fi
if [ -f "$PACOTE/corpus/P1.txt" ] \
  && grep -q "rodada-falso-1" "$PACOTE/corpus/P1.txt"; then
  ok "falso×falso: o corpus do pacote vem renderizado com o run_id"
else
  falha "falso×falso: corpus renderizado"
fi
if [ -s "$PACOTE/transcricao/a.log" ] \
  && [ -d "$PACOTE/logs" ]; then
  ok "falso×falso: transcrição e logs no pacote"
else
  falha "falso×falso: transcrição/logs"
fi
confere "falso×falso: a tabela ganhou exatamente uma linha" \
  "$(linhas_tabela "$T1/tabela.md")" "$((ANTES1 + 1))"
rm -rf "$T1"

# ================================================================
# Configuração 2: gotosocial × trama — a rodada real
# ================================================================

T2=$(mktemp -d)
mundo "$T2"
ANTES2=$(linhas_tabela "$T2/tabela.md")
mkdir -p "$T2/rede/contas" "$T2/rede/tokens" "$T2/estado-a" "$T2/estado-b"
# o mundo do stub do GoToSocial: a alice existe e tem token
printf 'alice\n' >"$T2/rede/contas/alice"
TOK_A=$(printf 'token-%s' alice)
TOK_B=$(printf 'token-%s' bia)
printf 'alice@probe.local\n' >"$T2/rede/tokens/$TOK_A"
printf 'bia@tested.local\n' >"$T2/rede/tokens/$TOK_B"
printf '1\n' >"$T2/rede/contador"
cat >"$T2/bin/drv-a" <<EOF
#!/usr/bin/env bash
export E2E_GTS_URL=https://probe.local
export E2E_GTS_TOKEN=$TOK_A
export E2E_GTS_ESTADO=$T2/estado-a
export E2E_GTS_CURL=$STUB_GTS
export E2E_GTS_STUB_REDE=$T2/rede
exec $DRV_GTS "\$@"
EOF
cat >"$T2/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_TRAMA_URL=https://tested.local
export E2E_TRAMA_TOKEN=$TOK_B
export E2E_TRAMA_ESTADO=$T2/estado-b
export E2E_TRAMA_CURL=$STUB_TRAMA
export E2E_TRAMA_STUB_REDE=$T2/rede
export E2E_GTS_STUB_REDE=$T2/rede
exec $DRV_TRAMA "\$@"
EOF
chmod +x "$T2/bin/drv-a" "$T2/bin/drv-b"

OUT=$(E2E_DRV_A="$T2/bin/drv-a" E2E_DRV_B="$T2/bin/drv-b" \
  E2E_TEST_SERVER_NOME="GoToSocial" E2E_SUT_NOME="Trama" \
  roda_runner "$T2" rodada-real-1) && RC=0 || RC=$?
PACOTE=$T2/saida/rodada-rodada-real-1

confere "gts×trama: o runner sai 0 (não suportado não é falha)" "$RC" "0"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "gts×trama: o pacote existe com passos.jsonl"
  confere "gts×trama: passo 0 passa (rede selada)" \
    "$(veredito "$PACOTE" 0)" "passa"
  confere "gts×trama: passo 1 passa (alice posta P1)" \
    "$(veredito "$PACOTE" 1)" "passa"
  confere "gts×trama: passo 2 é não suportado (seguir, trama#101)" \
    "$(veredito "$PACOTE" 2)" "não suportado"
  confere "gts×trama: passo 5 é não suportado por dependência" \
    "$(veredito "$PACOTE" 5)" "não suportado"
  confere "gts×trama: passo 9 é não suportado por dependência" \
    "$(veredito "$PACOTE" 9)" "não suportado"
  confere "gts×trama: passo 10 passa (derrubada)" \
    "$(veredito "$PACOTE" 10)" "passa"
  confere "gts×trama: sem subida, nenhum down é invocado" \
    "$(ordem_down "$T2/rede/docker.log")" ""
  NOTA2=$(jq -r 'select(.passo == 2) | .evidencia' "$PACOTE/passos.jsonl")
  case $NOTA2 in
    *seguir*) ok "gts×trama: a nota do passo 2 nomeia a operação" ;;
    *) falha "gts×trama: nota do passo 2: $NOTA2" ;;
  esac
else
  falha "gts×trama: pacote não foi gerado: $OUT / $(cat "$T2/runner.err")"
fi
confere "gts×trama: a tabela ganhou exatamente uma linha" \
  "$(linhas_tabela "$T2/tabela.md")" "$((ANTES2 + 1))"
if grep '^| 20' "$T2/tabela.md" | grep -q 'não suportado'; then
  ok "gts×trama: a linha da tabela registra os não suportados"
else
  falha "gts×trama: linha da tabela: $(grep '^| 20' "$T2/tabela.md")"
fi
rm -rf "$T2"

# ================================================================
# Configuração 3: provisionamento REAL sobre os stubs —
# o pacote sem segredo do ticket #37 (por construção)
# ================================================================
# A rodada inaugural de verdade provisiona os dois
# lados antes de rodar — e a primeira versão do
# monta_drivers gravava os tokens dos dois drivers EM
# TEXTO PLANO nos wrappers do pacote, que é o artefato
# que se anexa a ticket. Aqui os dois provisionamentos
# rodam sobre os stubs (docker + APIs), com senhas
# CANÁRIO nos .env: a rodada tem que fechar verde e
# NENHUM arquivo do pacote pode conter canário nem os
# tokens que os provisionamentos gerarem — os wrappers
# do pacote resolvem o token na invocação, lendo o .env
# do harness, que mora fora do pacote.

T3=$(mktemp -d)
mundo "$T3"
ANTES3=$(linhas_tabela "$T3/tabela.md")
mkdir -p "$T3/host-tmp" "$T3/trama-fake"
# a rede da bancada existe quando o harness do
# GoToSocial sobe (o compose a cria no up real; o stub
# do docker não cria redes — a marca é a simulação)
touch "$T3/rede/rede-bancada"
git -C "$T3/trama-fake" init -q
printf 'trama de mentira\n' >"$T3/trama-fake/README.md"
git -C "$T3/trama-fake" add README.md
git -C "$T3/trama-fake" -c user.email=t@t -c user.name=t \
  commit -qm 'commit pinado'
PINO3=$(git -C "$T3/trama-fake" rev-parse HEAD)
CAN_A='canario-37-senha-alice'
CAN_B='canario-37-senha-bia'
printf 'E2E_GTS_SENHA_ALICE=%s\nE2E_GTS_TOKEN=\n' "$CAN_A" \
  >"$T3/h-gts/.env"
{
  printf 'E2E_TRAMA_REPO=%s\n' "$T3/trama-fake"
  printf 'E2E_TRAMA_COMMIT=%s\n' "$PINO3"
  printf 'E2E_TRAMA_SENHA_BIA=%s\n' "$CAN_B"
  printf 'E2E_TRAMA_TOKEN=\n'
} >"$T3/h-trama/.env"

OUT=$(roda_runner_real "$T3" rodada-canario-1) && RC=0 || RC=$?
PACOTE=$T3/saida/rodada-rodada-canario-1

confere "canário: a rodada com provisionamento real sai 0" "$RC" "0"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "canário: o pacote existe com passos.jsonl"
  confere "canário: passo 1 passa (provisionamento + P1)" \
    "$(veredito "$PACOTE" 1)" "passa"
  confere "canário: passo 10 passa (derrubada)" \
    "$(veredito "$PACOTE" 10)" "passa"
  # e a derrubada rodou UMA vez só (reforço da ph7 do
  # ticket #39): o passo 10 derruba pela função
  # estrutural e o trap de saída, armado desde a
  # subida, é no-op depois dela — sem a marca, a
  # rodada feliz registraria down -v em dobro
  NDOWNS3=$(grep -c 'seq down$' "$T3/rede/docker.log" || true)
  confere "canário: a derrubada rodou uma vez só (down -v ×2)" \
    "$NDOWNS3" "2"
  # e o pacote fechado NÃO é reescrito pela
  # colheita do abort (ticket #104): o rodada.json
  # do caminho feliz não carrega a marca da
  # abortada — quem entrou em fecha_pacote fecha
  # por ele, e no trap só resta a derrubada (no-op)
  confere "canário: o rodada.json do caminho feliz não é pacote de abort" \
    "$(jq -r .abortada "$PACOTE/rodada.json")" "null"
  # e na ordem do ticket #41: o Trama desce antes do
  # GoToSocial — quem usa a rede externa sai antes
  # de quem a possui, senão a rede fica órfã (a
  # rodada inaugural na main 909c472 deixou uma)
  confere "canário: a ordem da derrubada é Trama antes de GtS" \
    "$(ordem_down "$T3/rede/docker.log")" "h-trama h-gts "
  # o append e o restart conjunto aconteceram (ticket
  # #45): com a raiz de CA distinta por harness, a
  # linha da CA do Trama NÃO consta do bundle do GtS —
  # o runner a anexa e reinicia o daemon. É o segundo
  # restart da sequência (o primeiro é o do create da
  # alice, ticket #27). Sem raízes distintas, este
  # caminho inteiro era invisível offline.
  if grep -q 'raiz-de-ca-de-mentira-da-bancada-h-trama' \
    "$T3/h-gts/.bancada/ca-raiz.crt"; then
    ok "canário: a CA do Trama foi anexada ao bundle do GtS"
  else
    falha "canário: a CA do Trama não está no bundle do GtS"
  fi
  NRESTART3=$(grep -c 'seq restart gotosocial' "$T3/rede/docker.log" || true)
  confere "canário: o restart conjunto é o segundo restart do GtS" \
    "$NRESTART3" "2"
  # a coleta de logs vem ANTES da derrubada (ticket
  # #45): coletar depois do down -v é coletar de
  # contêiner removido — os logs do pacote da rodada
  # inaugural na main 29887a7 saíram com 0 bytes. A
  # ordem é a da sequência do stub, e o conteúdo dos
  # logs do pacote é o que o stub serviu.
  LINHA_LOG3=$(grep -n 'seq logs projeto=' "$T3/rede/docker.log" \
    | head -n 1 | cut -d: -f1)
  LINHA_DOWN3=$(grep -n 'seq down projeto=' "$T3/rede/docker.log" \
    | head -n 1 | cut -d: -f1)
  if [ -n "$LINHA_LOG3" ] && [ -n "$LINHA_DOWN3" ] \
    && [ "$LINHA_LOG3" -lt "$LINHA_DOWN3" ]; then
    ok "canário: os logs são coletados antes da derrubada"
  else
    falha "canário: ordem logs×down (logs na linha ${LINHA_LOG3:-nenhuma}, down na ${LINHA_DOWN3:-nenhuma})"
  fi
  NLOGS3=$(grep -c 'seq logs projeto=' "$T3/rede/docker.log" || true)
  confere "canário: os logs dos dois projetos foram coletados" \
    "$NLOGS3" "2"
  if grep -q 'stub: log falso do projeto' "$PACOTE/logs/gotosocial.log" \
    && grep -q 'stub: log falso do projeto' "$PACOTE/logs/trama.log"; then
    ok "canário: os logs do pacote têm o conteúdo dos serviços"
  else
    falha "canário: logs do pacote sem o conteúdo dos serviços"
  fi
else
  falha "canário: pacote não foi gerado: $OUT / $(cat "$T3/runner.err")"
fi
TOK_A3=$(sed -n 's/^E2E_GTS_TOKEN=//p' "$T3/h-gts/.env" | tail -n 1)
TOK_B3=$(sed -n 's/^E2E_TRAMA_TOKEN=//p' "$T3/h-trama/.env" | tail -n 1)
if [ -n "$TOK_A3" ] && [ -n "$TOK_B3" ]; then
  ok "canário: os provisionamentos geraram os dois tokens"
else
  falha "canário: tokens nos .env (gts='$TOK_A3', trama='$TOK_B3')"
fi
for SEGREDO in "$CAN_A" "$CAN_B" "$TOK_A3" "$TOK_B3"; do
  [ -n "$SEGREDO" ] || continue
  if grep -rqF "$SEGREDO" "$PACOTE" 2>/dev/null; then
    falha "canário: o pacote contém um segredo da rodada ($SEGREDO)"
  else
    ok "canário: o pacote não contém um dos segredos da rodada"
  fi
done
if [ -x "$PACOTE/bin/drv-a" ] && [ -x "$PACOTE/bin/drv-b" ]; then
  ok "canário: os wrappers do pacote existem e são executáveis"
else
  falha "canário: wrappers do pacote"
fi
# e a forma da construção fica fixada (reforço da ph7):
# o wrapper do pacote RESOLVE o token do .env do harness
# na invocação — se um refactor voltar a embutir valor,
# esta asserção cai antes mesmo da varredura
if grep -q "sed -n 's/^E2E_GTS_TOKEN=" "$PACOTE/bin/drv-a" \
  && grep -q "sed -n 's/^E2E_TRAMA_TOKEN=" "$PACOTE/bin/drv-b"; then
  ok "canário: os wrappers resolvem o token do .env na invocação"
else
  falha "canário: os wrappers não resolvem o token na invocação"
fi
confere "canário: a tabela ganhou exatamente uma linha" \
  "$(linhas_tabela "$T3/tabela.md")" "$((ANTES3 + 1))"
rm -rf "$T3"

# ================================================================
# Configuração 4: o vazamento plantado — ERR_PACOTE_SEGREDO
# (a varredura do ticket #37, nos dois modos do runner)
# ================================================================
# Mesmo com wrappers limpos por construção, um driver
# pode VAZAR um segredo na transcrição (um eco, um log
# verboso). A varredura do fechamento é a segunda
# tranca: ela lê os .env dos dois harnesses — inclusive
# no modo E2E_PULAR_PROVISIONAMENTO, em que o runner
# não monta wrapper nenhum — e morre nomeada ANTES da
# linha da tabela, sem escrever o valor no erro.

T4=$(mktemp -d)
mundo "$T4"
ANTES4=$(linhas_tabela "$T4/tabela.md")
mkdir -p "$T4/rede"
CAN_TOK='canario-37-token-gts'
printf 'E2E_GTS_SENHA_ALICE=canario-37-senha-alice\nE2E_GTS_TOKEN=%s\n' \
  "$CAN_TOK" >"$T4/h-gts/.env"
printf 'E2E_TRAMA_SENHA_BIA=canario-37-senha-bia\nE2E_TRAMA_TOKEN=canario-37-token-trama\n' \
  >"$T4/h-trama/.env"
# o driver A vaza: despeja o token do .env no stderr, e
# o stderr de driver é evidência — vai pra transcrição
# do pacote, como iria um vazamento de verdade
cat >"$T4/bin/drv-a" <<EOF
#!/usr/bin/env bash
sed -n 's/^E2E_GTS_TOKEN=/eco do vazamento: /p' "$T4/h-gts/.env" >&2
export E2E_FALSO_REDE=$T4/rede
exec $DRV_FALSO "\$@"
EOF
cat >"$T4/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T4/rede
exec $DRV_FALSO "\$@"
EOF
chmod +x "$T4/bin/drv-a" "$T4/bin/drv-b"

OUT=$(E2E_DRV_A="$T4/bin/drv-a" E2E_DRV_B="$T4/bin/drv-b" \
  E2E_TEST_SERVER_NOME="Falso" E2E_SUT_NOME="Falso" \
  roda_runner "$T4" rodada-vazamento-1) && RC=0 || RC=$?

confere "vazamento: a rodada morre com saída 2" "$RC" "2"
if grep -q 'ERR_PACOTE_SEGREDO' "$T4/runner.err"; then
  ok "vazamento: a morte é nomeada ERR_PACOTE_SEGREDO"
else
  falha "vazamento: stderr sem o erro nomeado: $(cat "$T4/runner.err")"
fi
if grep -qF "$CAN_TOK" "$T4/runner.err"; then
  falha "vazamento: o erro nomeado escreveu o valor do segredo"
else
  ok "vazamento: o erro nomeado não carrega o valor do segredo"
fi
confere "vazamento: a tabela NÃO ganhou linha de pacote sujo" \
  "$(linhas_tabela "$T4/tabela.md")" "$ANTES4"
rm -rf "$T4"

# ================================================================
# Configuração 5: a falha plantada no provisionamento
# do segundo lado — a derrubada estrutural do ticket
# #39 (o trap, não o passo 10)
# ================================================================
# No desenho original, quem derrubava era o passo 10 —
# que só executa se a rodada CHEGAR a ele. Com o
# provisionamento do Trama falhando, o runner saía
# ERR_BANCADA_PROVISIONAMENTO antes do passo 10 e o
# GoToSocial, já de pé, ficava na área: foi o resíduo
# da rodada inaugural redespachada (tulipa-infra#378).
# Aqui a falha é plantada (o pino do Trama divergente,
# com o outro lado provisionando verde sobre os
# stubs): a rodada tem que morrer nomeada, com a saída
# 2 da falha original — e o registro do stub tem que
# mostrar o down -v dos DOIS projetos, executado pelo
# trap, sem veredito de passo 10 no passos.jsonl.

T5=$(mktemp -d)
mundo "$T5"
ANTES5=$(linhas_tabela "$T5/tabela.md")
mkdir -p "$T5/host-tmp" "$T5/trama-fake"
touch "$T5/rede/rede-bancada"
git -C "$T5/trama-fake" init -q
printf 'trama de mentira\n' >"$T5/trama-fake/README.md"
git -C "$T5/trama-fake" add README.md
git -C "$T5/trama-fake" -c user.email=t@t -c user.name=t \
  commit -qm 'commit pinado'
printf 'E2E_GTS_SENHA_ALICE=canario-39-senha-alice\nE2E_GTS_TOKEN=\n' \
  >"$T5/h-gts/.env"
{
  printf 'E2E_TRAMA_REPO=%s\n' "$T5/trama-fake"
  # a falha plantada: o pino não é o HEAD do checkout
  printf 'E2E_TRAMA_COMMIT=0000000000000000000000000000000000000000\n'
  printf 'E2E_TRAMA_SENHA_BIA=canario-39-senha-bia\n'
  printf 'E2E_TRAMA_TOKEN=\n'
} >"$T5/h-trama/.env"

OUT=$(roda_runner_real "$T5" rodada-falha-prov-1) && RC=0 || RC=$?
PACOTE=$T5/saida/rodada-rodada-falha-prov-1

confere "falha de provisionamento: a rodada morre com a saída 2 original" \
  "$RC" "2"
if grep -q 'ERR_BANCADA_PROVISIONAMENTO' "$T5/runner.err"; then
  ok "falha de provisionamento: a morte é nomeada ERR_BANCADA_PROVISIONAMENTO"
else
  falha "falha de provisionamento: stderr sem o erro nomeado: $(cat "$T5/runner.err")"
fi
NUPS5=$(grep -c 'seq up$' "$T5/rede/docker.log" || true)
if [ "$NUPS5" -ge 1 ]; then
  ok "falha de provisionamento: o primeiro lado chegou a subir ($NUPS5 ups no stub)"
else
  falha "falha de provisionamento: nada subiu — o cenário não exercita o resíduo"
fi
NDOWNS5=$(grep -c 'seq down$' "$T5/rede/docker.log" || true)
confere "falha de provisionamento: o trap derrubou os dois projetos (down -v ×2)" \
  "$NDOWNS5" "2"
# e na ordem do ticket #41: mesmo pelo trap, o Trama
# desce antes do GoToSocial — a rede externa é do
# GtS, e quem a usa sai antes de quem a possui
confere "falha de provisionamento: a ordem da derrubada é Trama antes de GtS" \
  "$(ordem_down "$T5/rede/docker.log")" "h-trama h-gts "
# o passo 10 NÃO executou — a derrubada foi do trap.
# Com a colheita do ticket #104, o passos.jsonl do
# abort registra os passos sem veredito como "não
# executado": é esse veredito nomeado, e não a
# ausência de linha, que guarda a distinção (a
# configuração 16 confere o pacote parcial inteiro)
if [ -f "$PACOTE/passos.jsonl" ] \
  && [ "$(veredito "$PACOTE" 10)" = "não executado" ]; then
  ok "falha de provisionamento: o passo 10 é \"não executado\" (a derrubada foi do trap)"
else
  falha "falha de provisionamento: passos.jsonl inesperado: $(cat "$PACOTE/passos.jsonl" 2>/dev/null)"
fi
confere "falha de provisionamento: a tabela NÃO ganhou linha de rodada morta" \
  "$(linhas_tabela "$T5/tabela.md")" "$ANTES5"
rm -rf "$T5"

# ================================================================
# Configuração 6: o boot pós-restart conjunto — a
# espera nomeada do ticket #45, com a janela de boot
# armada (E2E_STUB_BOOT_FALHA_ATE)
# ================================================================
# O provisiona() do runner anexa a CA do Trama ao
# bundle do GtS e reinicia o daemon — e a primeira
# versão voltava no Started, sem esperar o boot: o
# passo 1 batia no Caddy com o GtS ainda subindo e
# levava 503 (a rodada inaugural na main 29887a7:
# 2 passam, 9 falham, todos dependentes do passo 1).
# Aqui a rodada é a de provisionamento real da
# configuração 3, com o knob armado: depois de cada
# restart do gotosocial, a API do stub responde 503
# em tudo até as sondas de /api/v1/instance
# consumirem a janela. Sem a espera
# GTS_REINICIO_CONJUNTO do runner, é o passo 1 quem
# encontra o 503; com ela, a rodada só avança com o
# boot confirmado e fecha verde.

T6=$(mktemp -d)
mundo "$T6"
mkdir -p "$T6/host-tmp" "$T6/trama-fake"
touch "$T6/rede/rede-bancada"
git -C "$T6/trama-fake" init -q
printf 'trama de mentira\n' >"$T6/trama-fake/README.md"
git -C "$T6/trama-fake" add README.md
git -C "$T6/trama-fake" -c user.email=t@t -c user.name=t \
  commit -qm 'commit pinado'
PINO6=$(git -C "$T6/trama-fake" rev-parse HEAD)
printf 'E2E_GTS_SENHA_ALICE=canario-45-senha-alice\nE2E_GTS_TOKEN=\n' \
  >"$T6/h-gts/.env"
{
  printf 'E2E_TRAMA_REPO=%s\n' "$T6/trama-fake"
  printf 'E2E_TRAMA_COMMIT=%s\n' "$PINO6"
  printf 'E2E_TRAMA_SENHA_BIA=canario-45-senha-bia\n'
  printf 'E2E_TRAMA_TOKEN=\n'
} >"$T6/h-trama/.env"

export E2E_STUB_BOOT_FALHA_ATE=2
OUT=$(roda_runner_real "$T6" rodada-boot-1) && RC=0 || RC=$?
unset E2E_STUB_BOOT_FALHA_ATE
PACOTE=$T6/saida/rodada-rodada-boot-1

confere "boot: a rodada com a janela de boot armada sai 0" "$RC" "0"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "boot: o pacote existe com passos.jsonl"
  confere "boot: passo 1 passa (o postar só bate com o daemon de pé)" \
    "$(veredito "$PACOTE" 1)" "passa"
  confere "boot: passo 10 passa (derrubada)" \
    "$(veredito "$PACOTE" 10)" "passa"
else
  falha "boot: pacote não foi gerado: $OUT / $(cat "$T6/runner.err")"
fi
NRESTART6=$(grep -c 'seq restart gotosocial' "$T6/rede/docker.log" || true)
confere "boot: o restart conjunto aconteceu (2 restarts na sequência)" \
  "$NRESTART6" "2"
# e a espera nomeada fica registrada no pacote
# (reforço da ph7): o registro do esperar mora no
# log de provisionamento do pacote — é a evidência
# de que a rodada esperou o boot, e com o gatilho
# nomeado, não um sleep disfarçado
if grep -q 'GTS_REINICIO_CONJUNTO: confirmado' \
  "$PACOTE/logs/provisionamento.log"; then
  ok "boot: a espera GTS_REINICIO_CONJUNTO está registrada no pacote"
else
  falha "boot: sem o registro da espera nomeada no log do pacote"
fi
# as sondas de instance da rodada: o boot do
# provisionamento (1, sem janela), o reinício
# pós-create com a janela armada (2 falhas + a
# confirmação) e o reinício conjunto, idem — sem a
# espera do runner, as três últimas não existem e é
# o passo 1 quem encontra o 503
NINST6=$(grep -c 'url https://probe.local/api/v1/instance' \
  "$T6/rede/chamadas.log" || true)
if [ "$NINST6" -ge 7 ]; then
  ok "boot: as sondas de instance consumiram as duas janelas ($NINST6 chamadas)"
else
  falha "boot: sondas de instance de menos ($NINST6; esperado ≥ 7)"
fi
rm -rf "$T6"

# ================================================================
# Configuração 7: a causa nomeada viaja pelo arquivo
# .err (ticket #45)
# ================================================================
# A ação de driver roda em subshell (a substituição
# de comando que captura a saída): a variável de
# último erro que o _drv gravava não persistia no
# pai, e o passos.jsonl registrava "ação saiu 2: "
# SEM a causa — e a leitura alternativa, head -n 1
# do stderr, pegaria o ruído do compose antes do
# erro. Aqui o driver A falha no postar com o ruído
# ("Creating …") ANTES da linha nomeada: a evidência
# do passo 1 e a linha da tabela têm que carregar a
# causa ERR_DRIVER_ESTADO, lida do arquivo
# transcricao/.a.err — nem o vazio, nem o ruído.

T7=$(mktemp -d)
mundo "$T7"
mkdir -p "$T7/rede"
cat >"$T7/bin/drv-a" <<EOF
#!/usr/bin/env bash
if [ "\$1" = postar ]; then
  printf ' Container bancada-sonda  Creating\n' >&2
  printf ' Container bancada-sonda  Created\n' >&2
  printf 'ERR_DRIVER_ESTADO: HTTP 503 (falha plantada do ticket #45)\n' >&2
  exit 2
fi
export E2E_FALSO_REDE=$T7/rede
exec $DRV_FALSO "\$@"
EOF
cat >"$T7/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T7/rede
exec $DRV_FALSO "\$@"
EOF
chmod +x "$T7/bin/drv-a" "$T7/bin/drv-b"

OUT=$(E2E_DRV_A="$T7/bin/drv-a" E2E_DRV_B="$T7/bin/drv-b" \
  E2E_TEST_SERVER_NOME="Falso" E2E_SUT_NOME="Falso" \
  roda_runner "$T7" rodada-causa-1) && RC=0 || RC=$?
PACOTE=$T7/saida/rodada-rodada-causa-1

confere "causa: a rodada com passo falho sai 1" "$RC" "1"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "causa: o pacote existe com passos.jsonl"
  confere "causa: passo 1 é falha" \
    "$(veredito "$PACOTE" 1)" "falha"
  EVID7=$(jq -r 'select(.passo == 1) | .evidencia' "$PACOTE/passos.jsonl")
  case $EVID7 in
    *"ERR_DRIVER_ESTADO: HTTP 503"*)
      ok "causa: a evidência do passo 1 é a causa nomeada"
      ;;
    *)
      falha "causa: evidência do passo 1 sem a causa nomeada: '$EVID7'"
      ;;
  esac
else
  falha "causa: pacote não foi gerado: $OUT / $(cat "$T7/runner.err")"
fi
if grep '^| 20' "$T7/tabela.md" | grep -q 'ERR_DRIVER_ESTADO'; then
  ok "causa: a linha da tabela carrega a causa nomeada"
else
  falha "causa: a linha da tabela sem a causa nomeada: $(grep '^| 20' "$T7/tabela.md")"
fi
rm -rf "$T7"

# ================================================================
# Configuração 8: gotosocial × archelon, sem
# provisionamento — o segundo SUT selecionável
# (ticket #50)
# ================================================================
# O mesmo pareamento da configuração 2, com o SUT
# trocado: os drivers reais sobre os stubs, a rede
# compartilhada dos dois mundos. O veredito honesto
# é o OPOSTO do Trama: o archelon declara as 13
# operações, então a coreografia roda inteira e os
# 11 passos passam — nenhum "não suportado". E o
# rodada.json nomeia o SUT pelos PADRÕES do runner
# (sem E2E_SUT_NOME/E2E_SUT_VERSAO no ambiente):
# Archelon, e a versão da release lida do harness.

T8=$(mktemp -d)
mundo "$T8"
ANTES8=$(linhas_tabela "$T8/tabela.md")
mkdir -p "$T8/rede/contas" "$T8/rede/tokens" "$T8/estado-a" "$T8/estado-b"
printf 'alice\n' >"$T8/rede/contas/alice"
TOK_A8=$(printf 'token-%s' alice)
TOK_B8=$(printf 'token-%s' bia)
printf 'alice@probe.local\n' >"$T8/rede/tokens/$TOK_A8"
printf 'bia@tested.local\n' >"$T8/rede/tokens/$TOK_B8"
printf '1\n' >"$T8/rede/contador"
# o .env do harness do archelon, como o
# provisionamento o deixaria: a versão da release e
# o token da bia (a varredura do pacote o lê daqui)
printf 'E2E_ARCHELON_VERSAO=26.12.9\nE2E_ARCHELON_TOKEN=%s\n' \
  "$TOK_B8" >"$T8/h-archelon/.env"
cat >"$T8/bin/drv-a" <<EOF
#!/usr/bin/env bash
export E2E_GTS_URL=https://probe.local
export E2E_GTS_TOKEN=$TOK_A8
export E2E_GTS_ESTADO=$T8/estado-a
export E2E_GTS_CURL=$STUB_GTS
export E2E_GTS_STUB_REDE=$T8/rede
exec $DRV_GTS "\$@"
EOF
cat >"$T8/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_ARCHELON_URL=https://tested.local
export E2E_ARCHELON_TOKEN=$TOK_B8
export E2E_ARCHELON_ESTADO=$T8/estado-b
export E2E_ARCHELON_CURL=$STUB_ARCH
export E2E_ARCHELON_STUB_REDE=$T8/rede
exec $DRV_ARCH "\$@"
EOF
chmod +x "$T8/bin/drv-a" "$T8/bin/drv-b"

OUT=$(E2E_SUT=archelon \
  E2E_DRV_A="$T8/bin/drv-a" E2E_DRV_B="$T8/bin/drv-b" \
  roda_runner "$T8" rodada-archelon-1) && RC=0 || RC=$?
PACOTE=$T8/saida/rodada-rodada-archelon-1

confere "gts×archelon: o runner sai 0" "$RC" "0"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "gts×archelon: o pacote existe com passos.jsonl"
  confere "gts×archelon: 11 passos registrados" \
    "$(wc -l <"$PACOTE/passos.jsonl" | tr -d ' ')" "11"
  for p in 0 1 2 3 4 5 6 7 8 9 10; do
    confere "gts×archelon: passo $p passa" \
      "$(veredito "$PACOTE" "$p")" "passa"
  done
  confere "gts×archelon: placar do rodada.json é 11/0/0" \
    "$(jq -r '"\(.passos.passa)/\(.passos.falha)/\(.passos.nao_suportado)"' "$PACOTE/rodada.json")" \
    "11/0/0"
  confere "gts×archelon: o rodada.json nomeia o SUT pelo padrão (Archelon)" \
    "$(jq -r .sut.software "$PACOTE/rodada.json")" "Archelon"
  confere "gts×archelon: a versão do SUT é a da release do harness" \
    "$(jq -r .sut.versao "$PACOTE/rodada.json")" "26.12.9"
  confere "gts×archelon: sem subida, nenhum down é invocado" \
    "$(ordem_down "$T8/rede/docker.log")" ""
else
  falha "gts×archelon: pacote não foi gerado: $OUT / $(cat "$T8/runner.err")"
fi
confere "gts×archelon: a tabela ganhou exatamente uma linha" \
  "$(linhas_tabela "$T8/tabela.md")" "$((ANTES8 + 1))"
if grep '^| 20' "$T8/tabela.md" | grep -q 'Archelon 26.12.9'; then
  ok "gts×archelon: a linha da tabela nomeia o SUT e a release"
else
  falha "gts×archelon: linha da tabela: $(grep '^| 20' "$T8/tabela.md" | tail -n 1)"
fi
rm -rf "$T8"

# ================================================================
# Configuração 9: provisionamento REAL conjunto com
# o archelon (ticket #50) — o pacote sem segredo, a
# fiação conjunta e a derrubada, com o SUT novo
# ================================================================
# A configuração 3 com o SUT trocado: os dois
# provisionamentos rodam sobre os stubs e a rodada
# fecha verde. O download da release do archelon é
# simulado pelo curl falso no PATH (o tarball de
# mentira cujo sha256 é o pino do .env do harness
# copiado — o molde da suíte do provisionamento).
# As afirmações: o token que o provisionamento do
# archelon gerar NÃO está no pacote (a varredura o
# cobre: no archelon a chave é só o token), a CA do
# archelon é anexada ao bundle do GtS com o restart
# conjunto, os logs do pacote são gotosocial.log +
# archelon.log com conteúdo, coletados antes da
# derrubada, e a ordem da derrubada é archelon antes
# de GtS.

T9=$(mktemp -d)
mundo "$T9"
ANTES9=$(linhas_tabela "$T9/tabela.md")
mkdir -p "$T9/host-tmp" "$T9/pkg"
touch "$T9/rede/rede-bancada"
printf 'E2E_GTS_SENHA_ALICE=canario-50-senha-alice\nE2E_GTS_TOKEN=\n' \
  >"$T9/h-gts/.env"
# o tarball de mentira da release e o curl falso que
# o serve (o molde de tests/provisionar-archelon.sh),
# no layout real da release: o subdiretório de topo
# com o binário dentro (ticket #53)
mkdir -p "$T9/pkg/archelon-26.12.9-linux-amd64"
printf '#!/bin/sh\n# archelon de mentira\n' \
  >"$T9/pkg/archelon-26.12.9-linux-amd64/archelon"
chmod +x "$T9/pkg/archelon-26.12.9-linux-amd64/archelon"
tar -czf "$T9/archelon-release.tar.gz" -C "$T9/pkg" \
  archelon-26.12.9-linux-amd64
PINO9=$(sha256sum "$T9/archelon-release.tar.gz" | cut -d' ' -f1)
cat >"$T9/bin/curl" <<EOF
#!/usr/bin/env bash
destino=""
url=""
while [ \$# -gt 0 ]; do
  case \$1 in
    -o) destino=\$2; shift 2 ;;
    http://*|https://*) url=\$1; shift ;;
    *) shift ;;
  esac
done
case \$url in
  *archelon-*-linux-amd64.tar.gz)
    cp "$T9/archelon-release.tar.gz" "\$destino"
    exit 0
    ;;
esac
printf 'curl falso: URL fora do pino: %s\n' "\$url" >&2
exit 1
EOF
chmod +x "$T9/bin/curl"
{
  printf 'E2E_ARCHELON_VERSAO=26.12.9\n'
  printf 'E2E_ARCHELON_SHA256=%s\n' "$PINO9"
  printf 'E2E_ARCHELON_TOKEN=\n'
} >"$T9/h-archelon/.env"

OUT=$(E2E_SUT=archelon roda_runner_real "$T9" rodada-archelon-real-1) \
  && RC=0 || RC=$?
PACOTE=$T9/saida/rodada-rodada-archelon-real-1

confere "archelon real: a rodada com provisionamento conjunto sai 0" "$RC" "0"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "archelon real: o pacote existe com passos.jsonl"
  confere "archelon real: passo 1 passa (provisionamento + P1)" \
    "$(veredito "$PACOTE" 1)" "passa"
  confere "archelon real: passo 10 passa (derrubada)" \
    "$(veredito "$PACOTE" 10)" "passa"
  confere "archelon real: a ordem da derrubada é archelon antes de GtS" \
    "$(ordem_down "$T9/rede/docker.log")" "h-archelon h-gts "
  if grep -q 'raiz-de-ca-de-mentira-da-bancada-h-archelon' \
    "$T9/h-gts/.bancada/ca-raiz.crt"; then
    ok "archelon real: a CA do archelon foi anexada ao bundle do GtS"
  else
    falha "archelon real: a CA do archelon não está no bundle do GtS"
  fi
  NRESTART9=$(grep -c 'seq restart gotosocial' "$T9/rede/docker.log" || true)
  confere "archelon real: o restart conjunto é o segundo restart do GtS" \
    "$NRESTART9" "2"
  LINHA_LOG9=$(grep -n 'seq logs projeto=' "$T9/rede/docker.log" \
    | head -n 1 | cut -d: -f1)
  LINHA_DOWN9=$(grep -n 'seq down projeto=' "$T9/rede/docker.log" \
    | head -n 1 | cut -d: -f1)
  if [ -n "$LINHA_LOG9" ] && [ -n "$LINHA_DOWN9" ] \
    && [ "$LINHA_LOG9" -lt "$LINHA_DOWN9" ]; then
    ok "archelon real: os logs são coletados antes da derrubada"
  else
    falha "archelon real: ordem logs×down (logs na linha ${LINHA_LOG9:-nenhuma}, down na ${LINHA_DOWN9:-nenhuma})"
  fi
  if grep -q 'stub: log falso do projeto' "$PACOTE/logs/gotosocial.log" \
    && grep -q 'stub: log falso do projeto' "$PACOTE/logs/archelon.log"; then
    ok "archelon real: os logs do pacote são gotosocial.log + archelon.log, com conteúdo"
  else
    falha "archelon real: logs do pacote (gts: $(ls "$PACOTE/logs" 2>/dev/null | tr '\n' ' '))"
  fi
  confere "archelon real: o rodada.json nomeia o SUT pelo padrão (Archelon)" \
    "$(jq -r .sut.software "$PACOTE/rodada.json")" "Archelon"
  confere "archelon real: a versão do SUT é a da release" \
    "$(jq -r .sut.versao "$PACOTE/rodada.json")" "26.12.9"
else
  falha "archelon real: pacote não foi gerado: $OUT / $(cat "$T9/runner.err")"
fi
TOK_B9=$(sed -n 's/^E2E_ARCHELON_TOKEN=//p' "$T9/h-archelon/.env" | tail -n 1)
if [ -n "$TOK_B9" ]; then
  ok "archelon real: o provisionamento gerou o token do archelon"
else
  falha "archelon real: o token não foi gerado no .env do harness"
fi
if [ -n "$TOK_B9" ] && grep -rqF "$TOK_B9" "$PACOTE" 2>/dev/null; then
  falha "archelon real: o pacote contém o token do archelon (a varredura não o cobre)"
else
  ok "archelon real: o pacote não contém o token do archelon"
fi
if grep -q "sed -n 's/^E2E_ARCHELON_TOKEN=" "$PACOTE/bin/drv-b"; then
  ok "archelon real: o wrapper drv-b resolve o token do archelon na invocação"
else
  falha "archelon real: o wrapper drv-b não resolve o token do archelon"
fi
confere "archelon real: a tabela ganhou exatamente uma linha" \
  "$(linhas_tabela "$T9/tabela.md")" "$((ANTES9 + 1))"
rm -rf "$T9"

# ================================================================
# Configuração 10: gotosocial × mastodon, sem
# provisionamento — o terceiro SUT selecionável
# (ticket #69)
# ================================================================
# O mesmo pareamento das configurações 2 e 8, com o
# SUT trocado: os drivers reais sobre os stubs, a
# rede compartilhada dos dois mundos (o mundo do
# stub do Mastodon é o formato da rede falsa, como
# o do archelon). O veredito honesto é o do
# archelon, não o do Trama: o Mastodon declara as
# 13 operações, então a coreografia roda inteira e
# os 11 passos passam — nenhum "não suportado". E o
# rodada.json nomeia o SUT pelos PADRÕES do runner
# (sem E2E_SUT_NOME/E2E_SUT_VERSAO no ambiente):
# Mastodon, e a linha pinada lida do harness.

T10=$(mktemp -d)
mundo "$T10"
ANTES10=$(linhas_tabela "$T10/tabela.md")
mkdir -p "$T10/rede/contas" "$T10/rede/tokens" "$T10/estado-a" "$T10/estado-b"
# o mundo do stub do GoToSocial: a alice existe e
# tem token (o molde da configuração 2)
printf 'alice\n' >"$T10/rede/contas/alice"
# e o mundo do stub do Mastodon: as contas pelo
# handle completo, com o registro dele (o molde de
# tests/mastodon.sh)
printf 'username=alice\ndomain=probe.local\nlocked=false\n' \
  >"$T10/rede/contas/alice@probe.local"
printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
  >"$T10/rede/contas/bia@tested.local"
TOK_A10=$(printf 'token-%s' alice)
TOK_B10=$(printf 'token-%s' bia)
printf 'alice@probe.local\n' >"$T10/rede/tokens/$TOK_A10"
printf 'bia@tested.local\n' >"$T10/rede/tokens/$TOK_B10"
printf '1\n' >"$T10/rede/contador"
# o .env do harness do mastodon, como o
# provisionamento o deixaria: a linha pinada e o
# token da bia (a varredura do pacote o lê daqui)
printf 'E2E_MASTODON_VERSAO=5.0.4\nE2E_MASTODON_TOKEN=%s\n' \
  "$TOK_B10" >"$T10/h-mastodon/.env"
cat >"$T10/bin/drv-a" <<EOF
#!/usr/bin/env bash
export E2E_GTS_URL=https://probe.local
export E2E_GTS_TOKEN=$TOK_A10
export E2E_GTS_ESTADO=$T10/estado-a
export E2E_GTS_CURL=$STUB_GTS
export E2E_GTS_STUB_REDE=$T10/rede
exec $DRV_GTS "\$@"
EOF
cat >"$T10/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_MASTODON_URL=https://tested.local
export E2E_MASTODON_TOKEN=$TOK_B10
export E2E_MASTODON_ESTADO=$T10/estado-b
export E2E_MASTODON_CURL=$STUB_MAST
export E2E_MASTODON_STUB_REDE=$T10/rede
exec $DRV_MAST "\$@"
EOF
chmod +x "$T10/bin/drv-a" "$T10/bin/drv-b"

OUT=$(E2E_SUT=mastodon \
  E2E_DRV_A="$T10/bin/drv-a" E2E_DRV_B="$T10/bin/drv-b" \
  roda_runner "$T10" rodada-mastodon-1) && RC=0 || RC=$?
PACOTE=$T10/saida/rodada-rodada-mastodon-1

confere "gts×mastodon: o runner sai 0" "$RC" "0"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "gts×mastodon: o pacote existe com passos.jsonl"
  confere "gts×mastodon: 11 passos registrados" \
    "$(wc -l <"$PACOTE/passos.jsonl" | tr -d ' ')" "11"
  for p in 0 1 2 3 4 5 6 7 8 9 10; do
    confere "gts×mastodon: passo $p passa" \
      "$(veredito "$PACOTE" "$p")" "passa"
  done
  confere "gts×mastodon: placar do rodada.json é 11/0/0" \
    "$(jq -r '"\(.passos.passa)/\(.passos.falha)/\(.passos.nao_suportado)"' "$PACOTE/rodada.json")" \
    "11/0/0"
  confere "gts×mastodon: o rodada.json nomeia o SUT pelo padrão (Mastodon)" \
    "$(jq -r .sut.software "$PACOTE/rodada.json")" "Mastodon"
  confere "gts×mastodon: a versão do SUT é a linha pinada do harness" \
    "$(jq -r .sut.versao "$PACOTE/rodada.json")" "5.0.4"
  confere "gts×mastodon: sem subida, nenhum down é invocado" \
    "$(ordem_down "$T10/rede/docker.log")" ""
else
  falha "gts×mastodon: pacote não foi gerado: $OUT / $(cat "$T10/runner.err")"
fi
confere "gts×mastodon: a tabela ganhou exatamente uma linha" \
  "$(linhas_tabela "$T10/tabela.md")" "$((ANTES10 + 1))"
if grep '^| 20' "$T10/tabela.md" | grep -q 'Mastodon 5.0.4'; then
  ok "gts×mastodon: a linha da tabela nomeia o SUT e a linha pinada"
else
  falha "gts×mastodon: linha da tabela: $(grep '^| 20' "$T10/tabela.md" | tail -n 1)"
fi
rm -rf "$T10"

# ================================================================
# Configuração 11: provisionamento REAL conjunto
# com o mastodon (ticket #69) — o pacote sem
# segredo, a fiação conjunta e a derrubada, com o
# SUT novo
# ================================================================
# A configuração 9 com o SUT trocado: os dois
# provisionamentos rodam sobre os stubs (o do
# Mastodon com os one-offs de segredo, o db:prepare,
# o tootctl e a dança OAuth do stub do docker) e a
# rodada fecha verde. As afirmações: o token que o
# provisionamento do Mastodon gerar NÃO está no
# pacote — nem o SECRET_KEY_BASE que os one-offs
# gerarem (a varredura cobre as chaves de segredo
# do SUT: o token e os segredos da instância), a CA
# do mastodon é anexada ao bundle do GtS com o
# restart conjunto, os logs do pacote são
# gotosocial.log + mastodon.log com conteúdo,
# coletados antes da derrubada, e a ordem da
# derrubada é mastodon antes de GtS.

T11=$(mktemp -d)
mundo "$T11"
ANTES11=$(linhas_tabela "$T11/tabela.md")
mkdir -p "$T11/host-tmp"
touch "$T11/rede/rede-bancada"
printf 'E2E_GTS_SENHA_ALICE=canario-69-senha-alice\nE2E_GTS_TOKEN=\n' \
  >"$T11/h-gts/.env"
# o .env do harness do mastodon com o trio do pino
# (o par corrente, 5.0.4) e o token vazio: quem o
# preenche é o provisionamento, pela dança
{
  printf 'E2E_MASTODON_VERSAO=5.0.4\n'
  printf 'E2E_MASTODON_DIGEST=43636fa58e4a441c44ad99aa2366de73f970b01517c69f1a32f8664d9067b526\n'
  printf 'E2E_MASTODON_STREAMING_DIGEST=575efd94b36bfd615a3542ee2b61bb3b1355b8e5ed65224410027a1fb4763d52\n'
  printf 'E2E_MASTODON_TOKEN=\n'
} >"$T11/h-mastodon/.env"

OUT=$(E2E_SUT=mastodon roda_runner_real "$T11" rodada-mastodon-real-1) \
  && RC=0 || RC=$?
PACOTE=$T11/saida/rodada-rodada-mastodon-real-1

confere "mastodon real: a rodada com provisionamento conjunto sai 0" "$RC" "0"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "mastodon real: o pacote existe com passos.jsonl"
  confere "mastodon real: passo 1 passa (provisionamento + P1)" \
    "$(veredito "$PACOTE" 1)" "passa"
  confere "mastodon real: passo 10 passa (derrubada)" \
    "$(veredito "$PACOTE" 10)" "passa"
  NDOWNS11=$(grep -c 'seq down$' "$T11/rede/docker.log" || true)
  confere "mastodon real: a derrubada rodou uma vez só (down -v ×2)" \
    "$NDOWNS11" "2"
  confere "mastodon real: a ordem da derrubada é mastodon antes de GtS" \
    "$(ordem_down "$T11/rede/docker.log")" "h-mastodon h-gts "
  if grep -q 'raiz-de-ca-de-mentira-da-bancada-h-mastodon' \
    "$T11/h-gts/.bancada/ca-raiz.crt"; then
    ok "mastodon real: a CA do mastodon foi anexada ao bundle do GtS"
  else
    falha "mastodon real: a CA do mastodon não está no bundle do GtS"
  fi
  NRESTART11=$(grep -c 'seq restart gotosocial' "$T11/rede/docker.log" || true)
  confere "mastodon real: o restart conjunto é o segundo restart do GtS" \
    "$NRESTART11" "2"
  LINHA_LOG11=$(grep -n 'seq logs projeto=' "$T11/rede/docker.log" \
    | head -n 1 | cut -d: -f1)
  LINHA_DOWN11=$(grep -n 'seq down projeto=' "$T11/rede/docker.log" \
    | head -n 1 | cut -d: -f1)
  if [ -n "$LINHA_LOG11" ] && [ -n "$LINHA_DOWN11" ] \
    && [ "$LINHA_LOG11" -lt "$LINHA_DOWN11" ]; then
    ok "mastodon real: os logs são coletados antes da derrubada"
  else
    falha "mastodon real: ordem logs×down (logs na linha ${LINHA_LOG11:-nenhuma}, down na ${LINHA_DOWN11:-nenhuma})"
  fi
  if grep -q 'stub: log falso do projeto' "$PACOTE/logs/gotosocial.log" \
    && grep -q 'stub: log falso do projeto' "$PACOTE/logs/mastodon.log"; then
    ok "mastodon real: os logs do pacote são gotosocial.log + mastodon.log, com conteúdo"
  else
    falha "mastodon real: logs do pacote (gts: $(ls "$PACOTE/logs" 2>/dev/null | tr '\n' ' '))"
  fi
  confere "mastodon real: o rodada.json nomeia o SUT pelo padrão (Mastodon)" \
    "$(jq -r .sut.software "$PACOTE/rodada.json")" "Mastodon"
  confere "mastodon real: a versão do SUT é a linha pinada" \
    "$(jq -r .sut.versao "$PACOTE/rodada.json")" "5.0.4"
else
  falha "mastodon real: pacote não foi gerado: $OUT / $(cat "$T11/runner.err")"
fi
TOK_B11=$(sed -n 's/^E2E_MASTODON_TOKEN=//p' "$T11/h-mastodon/.env" | tail -n 1)
if [ -n "$TOK_B11" ]; then
  ok "mastodon real: o provisionamento gerou o token do mastodon"
else
  falha "mastodon real: o token não foi gerado no .env do harness"
fi
if [ -n "$TOK_B11" ] && grep -rqF "$TOK_B11" "$PACOTE" 2>/dev/null; then
  falha "mastodon real: o pacote contém o token do mastodon (a varredura não o cobre)"
else
  ok "mastodon real: o pacote não contém o token do mastodon"
fi
SEGREDO11=$(sed -n 's/^E2E_MASTODON_SECRET_KEY_BASE=//p' \
  "$T11/h-mastodon/.env" | tail -n 1)
if [ -n "$SEGREDO11" ]; then
  ok "mastodon real: o provisionamento gerou os segredos da instância"
else
  falha "mastodon real: o SECRET_KEY_BASE não foi gerado no .env do harness"
fi
if [ -n "$SEGREDO11" ] && grep -rqF "$SEGREDO11" "$PACOTE" 2>/dev/null; then
  falha "mastodon real: o pacote contém um segredo da instância (a varredura não o cobre)"
else
  ok "mastodon real: o pacote não contém segredo da instância"
fi
if grep -q "sed -n 's/^E2E_MASTODON_TOKEN=" "$PACOTE/bin/drv-b"; then
  ok "mastodon real: o wrapper drv-b resolve o token do mastodon na invocação"
else
  falha "mastodon real: o wrapper drv-b não resolve o token do mastodon"
fi
confere "mastodon real: a tabela ganhou exatamente uma linha" \
  "$(linhas_tabela "$T11/tabela.md")" "$((ANTES11 + 1))"
rm -rf "$T11"

# ================================================================
# Configuração 12: os tetos e a janela da decisão
# do #70 no orçamento do runner (ticket #69)
# ================================================================
# O Mastodon não cabe no envelope dos SUTs leves:
# a decisão do #70 deu teto novo à rodada com ele
# (~3 GiB / 2 CPU) em vez de encolher o SUT. Aqui o
# orçamento é afirmado como DADO, em três leituras:
# (1) a soma dos cinco serviços, lida do compose
# versionado, é a declarada pelo filho A (2944
# MiB / 2,00 CPU) — cabe no teto de 3072 MiB e NÃO
# cabe nos 1024 MiB antigos; (2) o runner APLICA o
# teto novo a esta configuração: com a RAM livre um
# MiB abaixo de teto + reserva (3072 + 1024), a
# pré-checagem morre ERR_BANCADA_SEM_JANELA; no
# exato, a rodada passa pela pré-checagem e roda;
# (3) a janela de boot do provisionamento do
# Mastodon é a orçada em minutos da decisão (600s
# padrão), não os 180s genéricos da lib.

T12=$(mktemp -d)
mundo "$T12"
mkdir -p "$T12/rede"
cat >"$T12/bin/drv-a" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T12/rede
exec $DRV_FALSO "\$@"
EOF
cat >"$T12/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T12/rede
exec $DRV_FALSO "\$@"
EOF
chmod +x "$T12/bin/drv-a" "$T12/bin/drv-b"

# (1) a soma lida do compose versionado (a técnica
# da suíte do provisionamento)
awk '
  /^  [a-z][a-z-]*:$/ { svc = $1; sub(/:$/, "", svc) }
  /mem_limit:/ {
    v = $2; sub(/"$/, "", v); sub(/^"/, "", v)
    if (v ~ /g$/) { n = substr(v, 1, length(v) - 1) * 1024 }
    else if (v ~ /m$/) { n = substr(v, 1, length(v) - 1) }
    else { n = v }
    mem[svc] = n
  }
  /cpus:/ {
    v = $2; sub(/"$/, "", v); sub(/^"/, "", v)
    cpu[svc] = v
  }
  END {
    m5 = mem["web"] + mem["sidekiq"] + mem["streaming"] \
      + mem["db"] + mem["redis"]
    c5 = cpu["web"] + cpu["sidekiq"] + cpu["streaming"] \
      + cpu["db"] + cpu["redis"]
    printf "%d %.2f\n", m5, c5
  }' "$RAIZ/servidores/mastodon/compose.yaml" >"$T12/tetos.txt"
read -r MEM12 CPU12 <"$T12/tetos.txt"
confere "tetos do #70: os cinco serviços somam 2944 MiB" \
  "$MEM12" "2944"
confere "tetos do #70: os cinco serviços somam 2.00 CPU" \
  "$CPU12" "2.00"
if [ "$MEM12" -le 3072 ] && [ "$MEM12" -gt 1024 ]; then
  ok "tetos do #70: a soma cabe no teto da rodada do Mastodon (3072) e não no envelope antigo (1024)"
else
  falha "tetos do #70: a soma de ${MEM12} MiB não discrimina os dois tetos"
fi

# (2) o runner aplica o teto novo a esta
# configuração: um MiB abaixo de teto + reserva, a
# pré-checagem morre nomeada; no exato, passa. E o
# pino do outro lado: o teto novo é DESTA
# configuração — os SUTs leves seguem no envelope
# de 1024 MiB deles (um teto global disfarçado
# passaria as duas sondas do Mastodon e só este
# pino o pega)
OUT=$(E2E_SUT=mastodon E2E_TESTE_MEM_LIVRE_MB=4095 \
  E2E_DRV_A="$T12/bin/drv-a" E2E_DRV_B="$T12/bin/drv-b" \
  roda_runner "$T12" rodada-teto-1) && RC=0 || RC=$?
confere "tetos do #70: livre = teto + reserva − 1 morre na pré-checagem" \
  "$RC" "2"
if grep -q 'ERR_BANCADA_SEM_JANELA' "$T12/runner.err"; then
  ok "tetos do #70: a morte é nomeada ERR_BANCADA_SEM_JANELA"
else
  falha "tetos do #70: stderr sem o erro nomeado: $(cat "$T12/runner.err")"
fi
OUT=$(E2E_SUT=archelon E2E_TESTE_MEM_LIVRE_MB=2047 \
  E2E_DRV_A="$T12/bin/drv-a" E2E_DRV_B="$T12/bin/drv-b" \
  roda_runner "$T12" rodada-teto-2) && RC=0 || RC=$?
confere "tetos do #70: os SUTs leves seguem no envelope deles (2047 morre)" \
  "$RC" "2"
OUT=$(E2E_SUT=archelon E2E_TESTE_MEM_LIVRE_MB=2048 \
  E2E_DRV_A="$T12/bin/drv-a" E2E_DRV_B="$T12/bin/drv-b" \
  roda_runner "$T12" rodada-teto-3) && RC=0 || RC=$?
confere "tetos do #70: os SUTs leves rodam no exato do envelope deles (2048)" \
  "$RC" "0"
# a sonda positiva do Mastodon tem mundo próprio:
# a rodada do archelon acima já viveu no mundo
# compartilhado, e rodada de driver falso sobre
# mundo vivido não é sonda limpa
mkdir -p "$T12/rede2"
cat >"$T12/bin/drv-a2" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T12/rede2
exec $DRV_FALSO "\$@"
EOF
cat >"$T12/bin/drv-b2" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T12/rede2
exec $DRV_FALSO "\$@"
EOF
chmod +x "$T12/bin/drv-a2" "$T12/bin/drv-b2"
OUT=$(E2E_SUT=mastodon E2E_TESTE_MEM_LIVRE_MB=4096 \
  E2E_DRV_A="$T12/bin/drv-a2" E2E_DRV_B="$T12/bin/drv-b2" \
  roda_runner "$T12" rodada-teto-4) && RC=0 || RC=$?
confere "tetos do #70: livre = teto + reserva roda a rodada inteira" \
  "$RC" "0"

# (3) a janela de boot orçada em minutos
BOOT12=$(grep -o 'E2E_TIMEOUT_BOOT:-[0-9]*' \
  "$RAIZ/servidores/mastodon/provisionar.sh" \
  | head -n 1 | cut -d- -f2)
confere "janela do #70: o boot do Mastodon é orçado em 600s" \
  "$BOOT12" "600"
if [ "${BOOT12:-0}" -gt 180 ]; then
  ok "janela do #70: o orçamento de boot é em minutos, não os 180s genéricos"
else
  falha "janela do #70: orçamento de boot de ${BOOT12:-0}s não é o da decisão"
fi
rm -rf "$T12"

# ================================================================
# Configuração 13: gotosocial × pixelfed, sem
# provisionamento — o quarto SUT selecionável
# (ticket #83)
# ================================================================
# O mesmo pareamento das configurações 2, 8 e 10,
# com o SUT trocado: os drivers reais sobre os
# stubs, a rede compartilhada dos dois mundos (o
# mundo do stub do Pixelfed é o formato da rede
# falsa, como o dos outros). O veredito honesto
# NÃO é o placar cheio do archelon e do Mastodon:
# o Pixelfed declara 12 das 13 operações, com o
# postar fora pela divergência nº 1 do mapa do #8
# — os passos 0–3 passam, o passo 4 é "não
# suportado" nomeado pelo portão do contrato e os
# passos 5–9 herdam o veredito como dependentes;
# o passo 10 derruba. Placar 5/0/6, e o runner sai
# 0: "não suportado" não reprova a rodada. E o
# rodada.json nomeia o SUT pelos PADRÕES do runner
# (sem E2E_SUT_NOME/E2E_SUT_VERSAO no ambiente):
# Pixelfed, e a linha pinada lida do harness.

T13=$(mktemp -d)
mundo "$T13"
ANTES13=$(linhas_tabela "$T13/tabela.md")
mkdir -p "$T13/rede/contas" "$T13/rede/tokens" "$T13/estado-a" "$T13/estado-b"
# o mundo do stub do GoToSocial: a alice existe e
# tem token (o molde da configuração 2)
printf 'alice\n' >"$T13/rede/contas/alice"
# e o mundo do stub do Pixelfed: as contas pelo
# handle completo, nascendo abertas (o molde de
# tests/pixelfed.sh)
printf 'username=alice\ndomain=probe.local\nlocked=false\n' \
  >"$T13/rede/contas/alice@probe.local"
printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
  >"$T13/rede/contas/bia@tested.local"
TOK_A13=$(printf 'token-%s' alice)
TOK_B13=$(printf 'token-%s' bia)
printf 'alice@probe.local\n' >"$T13/rede/tokens/$TOK_A13"
printf 'bia@tested.local\n' >"$T13/rede/tokens/$TOK_B13"
printf '1\n' >"$T13/rede/contador"
# o .env do harness do pixelfed, como o
# provisionamento o deixaria: a linha pinada e o
# token da bia (a varredura do pacote o lê daqui)
printf 'E2E_PIXELFED_VERSAO=0.15.2\nE2E_PIXELFED_TOKEN=%s\n' \
  "$TOK_B13" >"$T13/h-pixelfed/.env"
cat >"$T13/bin/drv-a" <<EOF
#!/usr/bin/env bash
export E2E_GTS_URL=https://probe.local
export E2E_GTS_TOKEN=$TOK_A13
export E2E_GTS_ESTADO=$T13/estado-a
export E2E_GTS_CURL=$STUB_GTS
export E2E_GTS_STUB_REDE=$T13/rede
exec $DRV_GTS "\$@"
EOF
cat >"$T13/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_PIXELFED_URL=https://tested.local
export E2E_PIXELFED_TOKEN=$TOK_B13
export E2E_PIXELFED_ESTADO=$T13/estado-b
export E2E_PIXELFED_CURL=$STUB_PIX
export E2E_PIXELFED_STUB_REDE=$T13/rede
exec $DRV_PIX "\$@"
EOF
chmod +x "$T13/bin/drv-a" "$T13/bin/drv-b"

OUT=$(E2E_SUT=pixelfed \
  E2E_DRV_A="$T13/bin/drv-a" E2E_DRV_B="$T13/bin/drv-b" \
  roda_runner "$T13" rodada-pixelfed-1) && RC=0 || RC=$?
PACOTE=$T13/saida/rodada-rodada-pixelfed-1

confere "gts×pixelfed: o runner sai 0 (não suportado não reprova)" "$RC" "0"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "gts×pixelfed: o pacote existe com passos.jsonl"
  confere "gts×pixelfed: 11 passos registrados" \
    "$(wc -l <"$PACOTE/passos.jsonl" | tr -d ' ')" "11"
  for p in 0 1 2 3 10; do
    confere "gts×pixelfed: passo $p passa" \
      "$(veredito "$PACOTE" "$p")" "passa"
  done
  for p in 4 5 6 7 8 9; do
    confere "gts×pixelfed: passo $p é não suportado" \
      "$(veredito "$PACOTE" "$p")" "não suportado"
  done
  confere "gts×pixelfed: o passo 4 nomeia o postar não declarado" \
    "$(jq -r 'select(.passo == 4) | .evidencia' "$PACOTE/passos.jsonl")" \
    "operação postar não declarada pelo lado b (passo 4)"
  confere "gts×pixelfed: os dependentes herdam a causa nomeada" \
    "$(jq -r 'select(.passo == 9) | .evidencia' "$PACOTE/passos.jsonl")" \
    "depende de: operação postar não declarada pelo lado b (passo 4)"
  confere "gts×pixelfed: placar do rodada.json é 5/0/6" \
    "$(jq -r '"\(.passos.passa)/\(.passos.falha)/\(.passos.nao_suportado)"' "$PACOTE/rodada.json")" \
    "5/0/6"
  confere "gts×pixelfed: o rodada.json nomeia o SUT pelo padrão (Pixelfed)" \
    "$(jq -r .sut.software "$PACOTE/rodada.json")" "Pixelfed"
  confere "gts×pixelfed: a versão do SUT é a linha pinada do harness" \
    "$(jq -r .sut.versao "$PACOTE/rodada.json")" "0.15.2"
  confere "gts×pixelfed: sem subida, nenhum down é invocado" \
    "$(ordem_down "$T13/rede/docker.log")" ""
else
  falha "gts×pixelfed: pacote não foi gerado: $OUT / $(cat "$T13/runner.err")"
fi
confere "gts×pixelfed: a tabela ganhou exatamente uma linha" \
  "$(linhas_tabela "$T13/tabela.md")" "$((ANTES13 + 1))"
if grep '^| 20' "$T13/tabela.md" | grep -q 'Pixelfed 0.15.2'; then
  ok "gts×pixelfed: a linha da tabela nomeia o SUT e a linha pinada"
else
  falha "gts×pixelfed: linha da tabela: $(grep '^| 20' "$T13/tabela.md" | tail -n 1)"
fi
rm -rf "$T13"

# ================================================================
# Configuração 14: provisionamento REAL conjunto
# com o pixelfed (ticket #83) — o pacote sem
# segredo, a fiação conjunta e a derrubada, com o
# SUT novo
# ================================================================
# A configuração 11 com o SUT trocado: os dois
# provisionamentos rodam sobre os stubs (o do
# Pixelfed com os segredos gerados no host, os
# one-offs oficiais e a dança Laravel/Passport do
# stub do docker) e a rodada fecha sem falhas. As
# afirmações: o token que o provisionamento do
# Pixelfed gerar NÃO está no pacote — nem o
# APP_KEY nem as senhas do MySQL que ele gerar no
# host (a varredura cobre as chaves de segredo do
# SUT: o token e os segredos da instância), a CA
# do pixelfed é anexada ao bundle do GtS com o
# restart conjunto, os logs do pacote são
# gotosocial.log + pixelfed.log com conteúdo,
# coletados antes da derrubada, e a ordem da
# derrubada é pixelfed antes de GtS.

T14=$(mktemp -d)
mundo "$T14"
ANTES14=$(linhas_tabela "$T14/tabela.md")
mkdir -p "$T14/host-tmp"
touch "$T14/rede/rede-bancada"
printf 'E2E_GTS_SENHA_ALICE=canario-83-senha-alice\nE2E_GTS_TOKEN=\n' \
  >"$T14/h-gts/.env"
# o .env do harness do pixelfed com a linha pinada
# e os três digests, e o token vazio: quem o
# preenche é o provisionamento, pela dança
{
  printf 'E2E_PIXELFED_VERSAO=0.15.2\n'
  printf 'E2E_PIXELFED_DIGEST=e95f23f061d48b5c1d1df57fe7516d05a763679822445ef4b0623f3d9d92447e\n'
  printf 'E2E_PIXELFED_DIGEST_MYSQL=40cbe63f35f4ebcf8261d4bf3eceabce8a7d0043fef38b36315206a0c91a60ea\n'
  printf 'E2E_PIXELFED_DIGEST_REDIS=7c001f908c1ff6b7cb87fabf75dce17abea4de0f4a4a1e26d94a43a7c2a4ddb2\n'
  printf 'E2E_PIXELFED_TOKEN=\n'
} >"$T14/h-pixelfed/.env"

OUT=$(E2E_SUT=pixelfed roda_runner_real "$T14" rodada-pixelfed-real-1) \
  && RC=0 || RC=$?
PACOTE=$T14/saida/rodada-rodada-pixelfed-real-1

confere "pixelfed real: a rodada com provisionamento conjunto sai 0" "$RC" "0"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "pixelfed real: o pacote existe com passos.jsonl"
  confere "pixelfed real: passo 1 passa (provisionamento + P1)" \
    "$(veredito "$PACOTE" 1)" "passa"
  confere "pixelfed real: passo 10 passa (derrubada)" \
    "$(veredito "$PACOTE" 10)" "passa"
  NDOWNS14=$(grep -c 'seq down$' "$T14/rede/docker.log" || true)
  confere "pixelfed real: a derrubada rodou uma vez só (down -v ×2)" \
    "$NDOWNS14" "2"
  confere "pixelfed real: a ordem da derrubada é pixelfed antes de GtS" \
    "$(ordem_down "$T14/rede/docker.log")" "h-pixelfed h-gts "
  if grep -q 'raiz-de-ca-de-mentira-da-bancada-h-pixelfed' \
    "$T14/h-gts/.bancada/ca-raiz.crt"; then
    ok "pixelfed real: a CA do pixelfed foi anexada ao bundle do GtS"
  else
    falha "pixelfed real: a CA do pixelfed não está no bundle do GtS"
  fi
  NRESTART14=$(grep -c 'seq restart gotosocial' "$T14/rede/docker.log" || true)
  confere "pixelfed real: o restart conjunto é o segundo restart do GtS" \
    "$NRESTART14" "2"
  LINHA_LOG14=$(grep -n 'seq logs projeto=' "$T14/rede/docker.log" \
    | head -n 1 | cut -d: -f1)
  LINHA_DOWN14=$(grep -n 'seq down projeto=' "$T14/rede/docker.log" \
    | head -n 1 | cut -d: -f1)
  if [ -n "$LINHA_LOG14" ] && [ -n "$LINHA_DOWN14" ] \
    && [ "$LINHA_LOG14" -lt "$LINHA_DOWN14" ]; then
    ok "pixelfed real: os logs são coletados antes da derrubada"
  else
    falha "pixelfed real: ordem logs×down (logs na linha ${LINHA_LOG14:-nenhuma}, down na ${LINHA_DOWN14:-nenhuma})"
  fi
  if grep -q 'stub: log falso do projeto' "$PACOTE/logs/gotosocial.log" \
    && grep -q 'stub: log falso do projeto' "$PACOTE/logs/pixelfed.log"; then
    ok "pixelfed real: os logs do pacote são gotosocial.log + pixelfed.log, com conteúdo"
  else
    falha "pixelfed real: logs do pacote (gts: $(ls "$PACOTE/logs" 2>/dev/null | tr '\n' ' '))"
  fi
  confere "pixelfed real: o rodada.json nomeia o SUT pelo padrão (Pixelfed)" \
    "$(jq -r .sut.software "$PACOTE/rodada.json")" "Pixelfed"
  confere "pixelfed real: a versão do SUT é a linha pinada" \
    "$(jq -r .sut.versao "$PACOTE/rodada.json")" "0.15.2"
else
  falha "pixelfed real: pacote não foi gerado: $OUT / $(cat "$T14/runner.err")"
fi
TOK_B14=$(sed -n 's/^E2E_PIXELFED_TOKEN=//p' "$T14/h-pixelfed/.env" | tail -n 1)
if [ -n "$TOK_B14" ]; then
  ok "pixelfed real: o provisionamento gerou o token do pixelfed"
else
  falha "pixelfed real: o token não foi gerado no .env do harness"
fi
if [ -n "$TOK_B14" ] && grep -rqF "$TOK_B14" "$PACOTE" 2>/dev/null; then
  falha "pixelfed real: o pacote contém o token do pixelfed (a varredura não o cobre)"
else
  ok "pixelfed real: o pacote não contém o token do pixelfed"
fi
SEGREDO14=$(sed -n 's/^E2E_PIXELFED_APP_KEY=//p' \
  "$T14/h-pixelfed/.env" | tail -n 1)
if [ -n "$SEGREDO14" ]; then
  ok "pixelfed real: o provisionamento gerou os segredos da instância"
else
  falha "pixelfed real: o APP_KEY não foi gerado no .env do harness"
fi
if [ -n "$SEGREDO14" ] && grep -rqF "$SEGREDO14" "$PACOTE" 2>/dev/null; then
  falha "pixelfed real: o pacote contém um segredo da instância (a varredura não o cobre)"
else
  ok "pixelfed real: o pacote não contém segredo da instância"
fi
if grep -q "sed -n 's/^E2E_PIXELFED_TOKEN=" "$PACOTE/bin/drv-b"; then
  ok "pixelfed real: o wrapper drv-b resolve o token do pixelfed na invocação"
else
  falha "pixelfed real: o wrapper drv-b não resolve o token do pixelfed"
fi
confere "pixelfed real: a tabela ganhou exatamente uma linha" \
  "$(linhas_tabela "$T14/tabela.md")" "$((ANTES14 + 1))"
rm -rf "$T14"

# ================================================================
# Configuração 15: os tetos da classe pesada e a
# janela no orçamento do runner (ticket #83)
# ================================================================
# O Pixelfed é classe pesada, como o Mastodon: a
# soma dos cinco serviços do produto é o teto da
# rodada (3072 MiB), não o envelope dos SUTs
# leves. Aqui o orçamento é afirmado como DADO,
# em três leituras: (1) a soma dos cinco serviços,
# lida do compose versionado, é a declarada pelo
# filho A (3072 MiB / 1,90 CPU) — é exatamente o
# teto de 3072 MiB e NÃO cabe nos 1024 MiB dos
# leves; (2) o runner APLICA o teto pesado a esta
# configuração: com a RAM livre um MiB abaixo de
# teto + reserva (3072 + 1024), a pré-checagem
# morre ERR_BANCADA_SEM_JANELA; no exato, a rodada
# passa pela pré-checagem e roda; (3) a janela de
# boot do provisionamento do Pixelfed é a orçada
# em minutos (600s padrão), não os 180s genéricos
# da lib.

T15=$(mktemp -d)
mundo "$T15"
mkdir -p "$T15/rede"
cat >"$T15/bin/drv-a" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T15/rede
exec $DRV_FALSO "\$@"
EOF
cat >"$T15/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T15/rede
exec $DRV_FALSO "\$@"
EOF
chmod +x "$T15/bin/drv-a" "$T15/bin/drv-b"

# (1) a soma lida do compose versionado (a técnica
# da suíte do provisionamento)
awk '
  /^  [a-z][a-z-]*:$/ { svc = $1; sub(/:$/, "", svc) }
  /mem_limit:/ {
    v = $2; sub(/"$/, "", v); sub(/^"/, "", v)
    if (v ~ /g$/) { n = substr(v, 1, length(v) - 1) * 1024 }
    else if (v ~ /m$/) { n = substr(v, 1, length(v) - 1) }
    else { n = v }
    mem[svc] = n
  }
  /cpus:/ {
    v = $2; sub(/"$/, "", v); sub(/^"/, "", v)
    cpu[svc] = v
  }
  END {
    m5 = mem["app"] + mem["horizon"] + mem["scheduler"] \
      + mem["db"] + mem["redis"]
    c5 = cpu["app"] + cpu["horizon"] + cpu["scheduler"] \
      + cpu["db"] + cpu["redis"]
    printf "%d %.2f\n", m5, c5
  }' "$RAIZ/servidores/pixelfed/compose.yaml" >"$T15/tetos.txt"
read -r MEM15 CPU15 <"$T15/tetos.txt"
confere "tetos do pixelfed: os cinco serviços somam 3072 MiB" \
  "$MEM15" "3072"
confere "tetos do pixelfed: os cinco serviços somam 1.90 CPU" \
  "$CPU15" "1.90"
if [ "$MEM15" -le 3072 ] && [ "$MEM15" -gt 1024 ]; then
  ok "tetos do pixelfed: a soma é o teto pesado (3072) e não cabe no envelope dos leves (1024)"
else
  falha "tetos do pixelfed: a soma de ${MEM15} MiB não discrimina os dois tetos"
fi

# (2) o runner aplica o teto pesado a esta
# configuração: um MiB abaixo de teto + reserva, a
# pré-checagem morre nomeada; no exato, passa
OUT=$(E2E_SUT=pixelfed E2E_TESTE_MEM_LIVRE_MB=4095 \
  E2E_DRV_A="$T15/bin/drv-a" E2E_DRV_B="$T15/bin/drv-b" \
  roda_runner "$T15" rodada-teto-pix-1) && RC=0 || RC=$?
confere "tetos do pixelfed: livre = teto + reserva − 1 morre na pré-checagem" \
  "$RC" "2"
if grep -q 'ERR_BANCADA_SEM_JANELA' "$T15/runner.err"; then
  ok "tetos do pixelfed: a morte é nomeada ERR_BANCADA_SEM_JANELA"
else
  falha "tetos do pixelfed: stderr sem o erro nomeado: $(cat "$T15/runner.err")"
fi
# a sonda positiva tem mundo próprio: rodada de
# driver falso sobre mundo vivido não é sonda limpa
mkdir -p "$T15/rede2"
cat >"$T15/bin/drv-a2" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T15/rede2
exec $DRV_FALSO "\$@"
EOF
cat >"$T15/bin/drv-b2" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T15/rede2
exec $DRV_FALSO "\$@"
EOF
chmod +x "$T15/bin/drv-a2" "$T15/bin/drv-b2"
OUT=$(E2E_SUT=pixelfed E2E_TESTE_MEM_LIVRE_MB=4096 \
  E2E_DRV_A="$T15/bin/drv-a2" E2E_DRV_B="$T15/bin/drv-b2" \
  roda_runner "$T15" rodada-teto-pix-2) && RC=0 || RC=$?
confere "tetos do pixelfed: livre = teto + reserva roda a rodada inteira" \
  "$RC" "0"

# (3) a janela de boot orçada em minutos
BOOT15=$(grep -o 'E2E_TIMEOUT_BOOT:-[0-9]*' \
  "$RAIZ/servidores/pixelfed/provisionar.sh" \
  | head -n 1 | cut -d- -f2)
confere "janela do pixelfed: o boot é orçado em 600s" \
  "$BOOT15" "600"
if [ "${BOOT15:-0}" -gt 180 ]; then
  ok "janela do pixelfed: o orçamento de boot é em minutos, não os 180s genéricos"
else
  falha "janela do pixelfed: orçamento de boot de ${BOOT15:-0}s não é o da classe pesada"
fi
rm -rf "$T15"

# ================================================================
# Configuração 16: o pacote parcial do abort do
# provisionamento (ticket #104)
# ================================================================
# O mundo é o da configuração 5 (a falha plantada no
# pino do Trama, com o GtS provisionando verde sobre
# os stubs) — mas o que se afirma aqui é o PACOTE que
# o abort deixa: até o #104, a rodada morta no
# provisionamento deixava só o provisionamento.log e
# um passos.jsonl vazio, e os logs dos dois lados
# morriam com o down -v do trap (foi assim que a
# tentativa 8 do Pixelfed perdeu a linha de erro da
# autenticação federada no log do GtS — a evidência
# que a investigação do #103 precisava). Três
# rodadas: o abort limpo, a colheita quebrada e o
# log vazado.

mundo_aborto() {
  local tmp=$1
  mundo "$tmp"
  mkdir -p "$tmp/host-tmp" "$tmp/trama-fake"
  touch "$tmp/rede/rede-bancada"
  git -C "$tmp/trama-fake" init -q
  printf 'trama de mentira\n' >"$tmp/trama-fake/README.md"
  git -C "$tmp/trama-fake" add README.md
  git -C "$tmp/trama-fake" -c user.email=t@t -c user.name=t \
    commit -qm 'commit pinado'
  printf 'E2E_GTS_SENHA_ALICE=canario-104-senha-alice\nE2E_GTS_TOKEN=\n' \
    >"$tmp/h-gts/.env"
  {
    printf 'E2E_TRAMA_REPO=%s\n' "$tmp/trama-fake"
    # a falha plantada: o pino não é o HEAD do checkout
    printf 'E2E_TRAMA_COMMIT=0000000000000000000000000000000000000000\n'
    printf 'E2E_TRAMA_SENHA_BIA=canario-104-senha-bia\n'
    printf 'E2E_TRAMA_TOKEN=\n'
  } >"$tmp/h-trama/.env"
}

# --- rodada 1: o abort limpo ---
T16=$(mktemp -d)
mundo_aborto "$T16"
ANTES16=$(linhas_tabela "$T16/tabela.md")

OUT=$(roda_runner_real "$T16" rodada-aborto-1) && RC=0 || RC=$?
PACOTE=$T16/saida/rodada-rodada-aborto-1

confere "aborto: a rodada morre com a saída 2 original" "$RC" "2"
if grep -q 'ERR_BANCADA_PROVISIONAMENTO' "$T16/runner.err"; then
  ok "aborto: a morte é nomeada ERR_BANCADA_PROVISIONAMENTO"
else
  falha "aborto: stderr sem o erro nomeado: $(cat "$T16/runner.err")"
fi
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "aborto: o pacote parcial existe com passos.jsonl"
  confere "aborto: 11 passos registrados" \
    "$(wc -l <"$PACOTE/passos.jsonl" | tr -d ' ')" "11"
  confere "aborto: os 11 passos são \"não executado\"" \
    "$(jq -r .veredito "$PACOTE/passos.jsonl" | grep -c '^não executado$' || true)" \
    "11"
  confere "aborto: o passo 10 é \"não executado\" (a derrubada foi do trap)" \
    "$(veredito "$PACOTE" 10)" "não executado"
  EV10=$(jq -r 'select(.passo == 10) | .evidencia' "$PACOTE/passos.jsonl")
  case $EV10 in
    *ERR_BANCADA_PROVISIONAMENTO*)
      ok "aborto: a evidência dos passos nomeia o erro que abortou"
      ;;
    *) falha "aborto: evidência do passo 10: $EV10" ;;
  esac
else
  falha "aborto: pacote parcial não foi gerado: $OUT / $(cat "$T16/runner.err")"
fi
if grep -q 'stub: log falso do projeto' "$PACOTE/logs/gotosocial.log" 2>/dev/null \
  && grep -q 'stub: log falso do projeto' "$PACOTE/logs/trama.log" 2>/dev/null; then
  ok "aborto: os logs dos dois lados foram colhidos pro pacote"
else
  falha "aborto: logs dos dois lados no pacote parcial"
fi
NLOGS16=$(grep -c 'seq logs projeto=' "$T16/rede/docker.log" || true)
confere "aborto: a colheita chamou o logs dos dois projetos" "$NLOGS16" "2"
LINHA_LOG16=$(grep -n 'seq logs projeto=' "$T16/rede/docker.log" \
  | head -n 1 | cut -d: -f1)
LINHA_DOWN16=$(grep -n 'seq down projeto=' "$T16/rede/docker.log" \
  | head -n 1 | cut -d: -f1)
if [ -n "$LINHA_LOG16" ] && [ -n "$LINHA_DOWN16" ] \
  && [ "$LINHA_LOG16" -lt "$LINHA_DOWN16" ]; then
  ok "aborto: a colheita é ANTES da derrubada (logs na linha $LINHA_LOG16, down na $LINHA_DOWN16)"
else
  falha "aborto: ordem logs×down (logs na linha ${LINHA_LOG16:-nenhuma}, down na ${LINHA_DOWN16:-nenhuma})"
fi
confere "aborto: o trap derrubou os dois projetos, Trama antes de GtS" \
  "$(ordem_down "$T16/rede/docker.log")" "h-trama h-gts "
if [ -f "$PACOTE/rodada.json" ]; then
  ok "aborto: o pacote parcial tem rodada.json"
  confere "aborto: o rodada.json marca a rodada abortada" \
    "$(jq -r .abortada "$PACOTE/rodada.json")" "true"
  confere "aborto: o rodada.json conta 11 não executados" \
    "$(jq -r .passos.nao_executado "$PACOTE/rodada.json")" "11"
  confere "aborto: o rodada.json conta 0 passos que passam" \
    "$(jq -r .passos.passa "$PACOTE/rodada.json")" "0"
  ERRO16=$(jq -r .erro "$PACOTE/rodada.json")
  case $ERRO16 in
    *ERR_BANCADA_PROVISIONAMENTO*)
      ok "aborto: o rodada.json carrega o erro nomeado"
      ;;
    *) falha "aborto: erro do rodada.json: $ERRO16" ;;
  esac
else
  falha "aborto: rodada.json do pacote parcial"
fi
if grep -q 'ERR_BANCADA_PROVISIONAMENTO' "$PACOTE/logs/aborto.log" 2>/dev/null; then
  ok "aborto: o registro do abort nomeia o erro (logs/aborto.log)"
else
  falha "aborto: logs/aborto.log sem o erro nomeado"
fi
if [ -f "$PACOTE/corpus/P1.txt" ] \
  && grep -q "rodada-aborto-1" "$PACOTE/corpus/P1.txt"; then
  ok "aborto: o corpus do pacote parcial vem renderizado com o run_id"
else
  falha "aborto: corpus do pacote parcial"
fi
if grep -rqF 'canario-104' "$PACOTE" 2>/dev/null; then
  falha "aborto: o pacote parcial contém um segredo da rodada (canario-104)"
else
  ok "aborto: o pacote parcial não contém segredo da rodada"
fi
confere "aborto: a tabela NÃO ganhou linha de rodada abortada" \
  "$(linhas_tabela "$T16/tabela.md")" "$ANTES16"
rm -rf "$T16"

# --- rodada 2: a colheita quebrada ---
# O logs do stub falha: a colheita não pode mascarar
# o erro original — a rodada segue morrendo com a
# saída 2 e o ERR_BANCADA_PROVISIONAMENTO dele, a
# derrubada acontece, o pacote parcial sai com o que
# houver e a falha da colheita fica registrada nele
# (o texto do logs que falhou é o conteúdo do log
# colhido: é a falha, registrada).
T16B=$(mktemp -d)
mundo_aborto "$T16B"

export E2E_STUB_LOGS_FALHA=1
OUT=$(roda_runner_real "$T16B" rodada-aborto-2) && RC=0 || RC=$?
unset E2E_STUB_LOGS_FALHA
PACOTE=$T16B/saida/rodada-rodada-aborto-2

confere "colheita quebrada: a rodada morre com a saída 2 original" "$RC" "2"
if grep -q 'ERR_BANCADA_PROVISIONAMENTO' "$T16B/runner.err"; then
  ok "colheita quebrada: a morte segue nomeada pelo erro original"
else
  falha "colheita quebrada: stderr sem o erro nomeado: $(cat "$T16B/runner.err")"
fi
confere "colheita quebrada: o trap derrubou os dois projetos" \
  "$(grep -c 'seq down$' "$T16B/rede/docker.log" || true)" "2"
if [ -f "$PACOTE/rodada.json" ] \
  && [ "$(jq -r .abortada "$PACOTE/rodada.json")" = "true" ]; then
  ok "colheita quebrada: o pacote parcial saiu mesmo com a colheita quebrada"
else
  falha "colheita quebrada: pacote parcial: $OUT / $(cat "$T16B/runner.err")"
fi
if grep -q 'stub: logs falhou' "$PACOTE/logs/gotosocial.log" 2>/dev/null; then
  ok "colheita quebrada: a falha da colheita está registrada no pacote"
else
  falha "colheita quebrada: sem o registro da falha da colheita no pacote"
fi
rm -rf "$T16B"

# --- rodada 3: o log vazado ---
# O conteúdo plantado do log carrega a senha canário
# da alice: a varredura do pacote parcial (a mesma do
# fechamento) remove os arquivos ofensores e registra
# a remoção — o pacote sai sem o valor, e o abort
# segue com o erro e a saída originais.
T16C=$(mktemp -d)
mundo_aborto "$T16C"

export E2E_STUB_LOGS_CONTEUDO='eco vazado: canario-104-senha-alice'
OUT=$(roda_runner_real "$T16C" rodada-aborto-3) && RC=0 || RC=$?
unset E2E_STUB_LOGS_CONTEUDO
PACOTE=$T16C/saida/rodada-rodada-aborto-3

confere "log vazado: a rodada morre com a saída 2 original" "$RC" "2"
if grep -rqF 'canario-104' "$PACOTE" 2>/dev/null; then
  falha "log vazado: o pacote parcial contém o segredo vazado (canario-104)"
else
  ok "log vazado: o pacote parcial não contém o segredo vazado"
fi
if [ ! -e "$PACOTE/logs/gotosocial.log" ] \
  && [ ! -e "$PACOTE/logs/trama.log" ]; then
  ok "log vazado: a varredura removeu os logs ofensores do pacote parcial"
else
  falha "log vazado: os logs ofensores seguiram no pacote parcial"
fi
if grep -q 'gotosocial.log' "$PACOTE/logs/aborto.log" 2>/dev/null; then
  ok "log vazado: a remoção está registrada no pacote (logs/aborto.log)"
else
  falha "log vazado: sem o registro da remoção no pacote parcial"
fi
if [ -f "$PACOTE/rodada.json" ] \
  && [ "$(jq -r .abortada "$PACOTE/rodada.json")" = "true" ]; then
  ok "log vazado: o pacote parcial saiu, sem o segredo"
else
  falha "log vazado: pacote parcial: $OUT / $(cat "$T16C/runner.err")"
fi
rm -rf "$T16C"

# ================================================================
# Configuração 17: gotosocial × misskey, sem
# provisionamento — o quinto SUT selecionável
# (ticket #113)
# ================================================================
# O mesmo pareamento das configurações 2, 8, 10 e
# 13, com o SUT trocado: os drivers reais sobre os
# stubs, a rede compartilhada dos dois mundos (o
# mundo do stub do Misskey é o formato da rede
# falsa, como o dos outros). O veredito honesto é
# o do archelon e do Mastodon: o Misskey declara
# as 13 operações, então a coreografia roda
# inteira e os 11 passos passam — nenhum "não
# suportado", que é a régua declarada desta
# configuração. E o rodada.json nomeia o SUT
# pelos PADRÕES do runner (sem E2E_SUT_NOME/
# E2E_SUT_VERSAO no ambiente): Misskey, e a linha
# pinada lida do harness.

T17=$(mktemp -d)
mundo "$T17"
ANTES17=$(linhas_tabela "$T17/tabela.md")
mkdir -p "$T17/rede/contas" "$T17/rede/tokens" "$T17/estado-a" "$T17/estado-b"
# o mundo do stub do GoToSocial: a alice existe e
# tem token (o molde da configuração 2)
printf 'alice\n' >"$T17/rede/contas/alice"
# e o mundo do stub do Misskey: as contas pelo
# handle completo, nascendo abertas (o molde de
# tests/misskey.sh)
printf 'username=alice\ndomain=probe.local\nlocked=false\n' \
  >"$T17/rede/contas/alice@probe.local"
printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
  >"$T17/rede/contas/bia@tested.local"
TOK_A17=$(printf 'token-%s' alice)
TOK_B17=$(printf 'token-%s' bia)
printf 'alice@probe.local\n' >"$T17/rede/tokens/$TOK_A17"
printf 'bia@tested.local\n' >"$T17/rede/tokens/$TOK_B17"
printf '1\n' >"$T17/rede/contador"
# o .env do harness do misskey, como o
# provisionamento o deixaria: a linha pinada e o
# token da bia (a varredura do pacote o lê daqui)
printf 'E2E_MISSKEY_VERSAO=2026.12.0\nE2E_MISSKEY_TOKEN=%s\n' \
  "$TOK_B17" >"$T17/h-misskey/.env"
cat >"$T17/bin/drv-a" <<EOF
#!/usr/bin/env bash
export E2E_GTS_URL=https://probe.local
export E2E_GTS_TOKEN=$TOK_A17
export E2E_GTS_ESTADO=$T17/estado-a
export E2E_GTS_CURL=$STUB_GTS
export E2E_GTS_STUB_REDE=$T17/rede
exec $DRV_GTS "\$@"
EOF
cat >"$T17/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_MISSKEY_URL=https://tested.local
export E2E_MISSKEY_TOKEN=$TOK_B17
export E2E_MISSKEY_ESTADO=$T17/estado-b
export E2E_MISSKEY_CURL=$STUB_MIS
export E2E_GTS_STUB_REDE=$T17/rede
exec $DRV_MIS "\$@"
EOF
chmod +x "$T17/bin/drv-a" "$T17/bin/drv-b"

OUT=$(E2E_SUT=misskey \
  E2E_DRV_A="$T17/bin/drv-a" E2E_DRV_B="$T17/bin/drv-b" \
  roda_runner "$T17" rodada-misskey-1) && RC=0 || RC=$?
PACOTE=$T17/saida/rodada-rodada-misskey-1

confere "gts×misskey: o runner sai 0" "$RC" "0"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "gts×misskey: o pacote existe com passos.jsonl"
  confere "gts×misskey: 11 passos registrados" \
    "$(wc -l <"$PACOTE/passos.jsonl" | tr -d ' ')" "11"
  for p in 0 1 2 3 4 5 6 7 8 9 10; do
    confere "gts×misskey: passo $p passa" \
      "$(veredito "$PACOTE" "$p")" "passa"
  done
  confere "gts×misskey: placar do rodada.json é 11/0/0 (a régua declarada)" \
    "$(jq -r '"\(.passos.passa)/\(.passos.falha)/\(.passos.nao_suportado)"' "$PACOTE/rodada.json")" \
    "11/0/0"
  confere "gts×misskey: o rodada.json nomeia o SUT pelo padrão (Misskey)" \
    "$(jq -r .sut.software "$PACOTE/rodada.json")" "Misskey"
  confere "gts×misskey: a versão do SUT é a linha pinada do harness" \
    "$(jq -r .sut.versao "$PACOTE/rodada.json")" "2026.12.0"
  confere "gts×misskey: sem subida, nenhum down é invocado" \
    "$(ordem_down "$T17/rede/docker.log")" ""
else
  falha "gts×misskey: pacote não foi gerado: $OUT / $(cat "$T17/runner.err")"
fi
confere "gts×misskey: a tabela ganhou exatamente uma linha" \
  "$(linhas_tabela "$T17/tabela.md")" "$((ANTES17 + 1))"
if grep '^| 20' "$T17/tabela.md" | grep -q 'Misskey 2026.12.0'; then
  ok "gts×misskey: a linha da tabela nomeia o SUT e a linha pinada"
else
  falha "gts×misskey: linha da tabela: $(grep '^| 20' "$T17/tabela.md" | tail -n 1)"
fi
rm -rf "$T17"

# ================================================================
# Configuração 18: provisionamento REAL conjunto
# com o misskey (ticket #113) — o pacote sem
# segredo, a fiação conjunta e a derrubada, com o
# SUT novo
# ================================================================
# A configuração 11 com o SUT trocado: os dois
# provisionamentos rodam sobre os stubs (o do
# Misskey sem one-off nenhum — as migrações são do
# boot da imagem — com os segredos gerados no host
# e as contas pela API de administração do stub) e
# a rodada fecha verde. As afirmações: o token da
# bia que o provisionamento receber NÃO está no
# pacote — nem o token da raiz, nem a senha do
# Postgres e o setupPassword que ele gerar no host
# (a varredura cobre as chaves de segredo do SUT),
# a CA do misskey é anexada ao bundle do GtS com o
# restart conjunto, os logs do pacote são
# gotosocial.log + misskey.log com conteúdo,
# coletados antes da derrubada, e a ordem da
# derrubada é misskey antes de GtS.

T18=$(mktemp -d)
mundo "$T18"
ANTES18=$(linhas_tabela "$T18/tabela.md")
mkdir -p "$T18/host-tmp"
touch "$T18/rede/rede-bancada"
printf 'E2E_GTS_SENHA_ALICE=canario-113-senha-alice\nE2E_GTS_TOKEN=\n' \
  >"$T18/h-gts/.env"
# o .env do harness do misskey com a linha pinada
# e os três digests, e os tokens vazios: quem os
# preenche é o provisionamento, pela API de
# administração
{
  printf 'E2E_MISSKEY_VERSAO=2026.12.0\n'
  printf 'E2E_MISSKEY_DIGEST=b8ab7fe234c70c4f43db6c615e296a1cea388fb050430dd7cb980f2793f87db6\n'
  printf 'E2E_MISSKEY_DIGEST_POSTGRES=8b91ad9fee480dd9c050dd82285299bd6922db2a7cf19afb00fdb936ec561ce5\n'
  printf 'E2E_MISSKEY_DIGEST_REDIS=7f7d30b7fdd09467bac58198a1f166dd69789d348d4fe859cccb20e0cf287fbe\n'
  printf 'E2E_MISSKEY_TOKEN=\n'
  printf 'E2E_MISSKEY_TOKEN_RAIZ=\n'
} >"$T18/h-misskey/.env"

OUT=$(E2E_SUT=misskey roda_runner_real "$T18" rodada-misskey-real-1) \
  && RC=0 || RC=$?
PACOTE=$T18/saida/rodada-rodada-misskey-real-1

confere "misskey real: a rodada com provisionamento conjunto sai 0" "$RC" "0"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "misskey real: o pacote existe com passos.jsonl"
  confere "misskey real: passo 1 passa (provisionamento + P1)" \
    "$(veredito "$PACOTE" 1)" "passa"
  confere "misskey real: passo 10 passa (derrubada)" \
    "$(veredito "$PACOTE" 10)" "passa"
  NDOWNS18=$(grep -c 'seq down$' "$T18/rede/docker.log" || true)
  confere "misskey real: a derrubada rodou uma vez só (down -v ×2)" \
    "$NDOWNS18" "2"
  confere "misskey real: a ordem da derrubada é misskey antes de GtS" \
    "$(ordem_down "$T18/rede/docker.log")" "h-misskey h-gts "
  if grep -q 'raiz-de-ca-de-mentira-da-bancada-h-misskey' \
    "$T18/h-gts/.bancada/ca-raiz.crt"; then
    ok "misskey real: a CA do misskey foi anexada ao bundle do GtS"
  else
    falha "misskey real: a CA do misskey não está no bundle do GtS"
  fi
  NRESTART18=$(grep -c 'seq restart gotosocial' "$T18/rede/docker.log" || true)
  confere "misskey real: o restart conjunto é o segundo restart do GtS" \
    "$NRESTART18" "2"
  LINHA_LOG18=$(grep -n 'seq logs projeto=' "$T18/rede/docker.log" \
    | head -n 1 | cut -d: -f1)
  LINHA_DOWN18=$(grep -n 'seq down projeto=' "$T18/rede/docker.log" \
    | head -n 1 | cut -d: -f1)
  if [ -n "$LINHA_LOG18" ] && [ -n "$LINHA_DOWN18" ] \
    && [ "$LINHA_LOG18" -lt "$LINHA_DOWN18" ]; then
    ok "misskey real: os logs são coletados antes da derrubada"
  else
    falha "misskey real: ordem logs×down (logs na linha ${LINHA_LOG18:-nenhuma}, down na ${LINHA_DOWN18:-nenhuma})"
  fi
  if grep -q 'stub: log falso do projeto' "$PACOTE/logs/gotosocial.log" \
    && grep -q 'stub: log falso do projeto' "$PACOTE/logs/misskey.log"; then
    ok "misskey real: os logs do pacote são gotosocial.log + misskey.log, com conteúdo"
  else
    falha "misskey real: logs do pacote (gts: $(ls "$PACOTE/logs" 2>/dev/null | tr '\n' ' '))"
  fi
  confere "misskey real: o rodada.json nomeia o SUT pelo padrão (Misskey)" \
    "$(jq -r .sut.software "$PACOTE/rodada.json")" "Misskey"
  confere "misskey real: a versão do SUT é a linha pinada" \
    "$(jq -r .sut.versao "$PACOTE/rodada.json")" "2026.12.0"
else
  falha "misskey real: pacote não foi gerado: $OUT / $(cat "$T18/runner.err")"
fi
TOK_B18=$(sed -n 's/^E2E_MISSKEY_TOKEN=//p' "$T18/h-misskey/.env" | tail -n 1)
if [ -n "$TOK_B18" ]; then
  ok "misskey real: o provisionamento gerou o token do misskey"
else
  falha "misskey real: o token não foi gerado no .env do harness"
fi
if [ -n "$TOK_B18" ] && grep -rqF "$TOK_B18" "$PACOTE" 2>/dev/null; then
  falha "misskey real: o pacote contém o token do misskey (a varredura não o cobre)"
else
  ok "misskey real: o pacote não contém o token do misskey"
fi
TOK_R18=$(sed -n 's/^E2E_MISSKEY_TOKEN_RAIZ=//p' "$T18/h-misskey/.env" | tail -n 1)
if [ -n "$TOK_R18" ]; then
  ok "misskey real: o provisionamento gerou o token da raiz"
else
  falha "misskey real: o token da raiz não foi gerado no .env do harness"
fi
if [ -n "$TOK_R18" ] && grep -rqF "$TOK_R18" "$PACOTE" 2>/dev/null; then
  falha "misskey real: o pacote contém o token da raiz (a varredura não o cobre)"
else
  ok "misskey real: o pacote não contém o token da raiz"
fi
SEGREDO18=$(sed -n 's/^E2E_MISSKEY_DB_SENHA=//p' \
  "$T18/h-misskey/.env" | tail -n 1)
if [ -n "$SEGREDO18" ]; then
  ok "misskey real: o provisionamento gerou os segredos da instância"
else
  falha "misskey real: a senha do banco não foi gerada no .env do harness"
fi
if [ -n "$SEGREDO18" ] && grep -rqF "$SEGREDO18" "$PACOTE" 2>/dev/null; then
  falha "misskey real: o pacote contém um segredo da instância (a varredura não o cobre)"
else
  ok "misskey real: o pacote não contém segredo da instância"
fi
SETUP18=$(sed -n 's/^E2E_MISSKEY_SETUP_PASSWORD=//p' \
  "$T18/h-misskey/.env" | tail -n 1)
if [ -n "$SETUP18" ] && grep -rqF "$SETUP18" "$PACOTE" 2>/dev/null; then
  falha "misskey real: o pacote contém o setupPassword (a varredura não o cobre)"
else
  ok "misskey real: o pacote não contém o setupPassword"
fi
if grep -q "sed -n 's/^E2E_MISSKEY_TOKEN=" "$PACOTE/bin/drv-b"; then
  ok "misskey real: o wrapper drv-b resolve o token do misskey na invocação"
else
  falha "misskey real: o wrapper drv-b não resolve o token do misskey"
fi
confere "misskey real: a tabela ganhou exatamente uma linha" \
  "$(linhas_tabela "$T18/tabela.md")" "$((ANTES18 + 1))"
rm -rf "$T18"

# ================================================================
# Configuração 19: os tetos da classe pesada e a
# janela no orçamento do runner (ticket #113)
# ================================================================
# O Misskey é classe pesada, como o Mastodon e o
# Pixelfed: a soma dos três serviços do produto
# (2816 MiB) pede o teto de 3072 MiB da rodada, não
# o envelope dos SUTs leves. Aqui o orçamento é
# afirmado como DADO, em três leituras: (1) a soma
# dos três serviços, lida do compose versionado, é
# a declarada pelo filho A (2816 MiB / 1,75 CPU) —
# cabe no teto de 3072 MiB e NÃO cabe nos 1024 MiB
# dos leves; (2) o runner APLICA o teto pesado a
# esta configuração: com a RAM livre um MiB abaixo
# de teto + reserva (3072 + 1024), a pré-checagem
# morre ERR_BANCADA_SEM_JANELA; no exato, a rodada
# passa pela pré-checagem e roda; (3) a janela de
# boot do provisionamento do Misskey é a orçada em
# minutos (600s padrão), não os 180s genéricos da
# lib.

T19=$(mktemp -d)
mundo "$T19"
mkdir -p "$T19/rede"
cat >"$T19/bin/drv-a" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T19/rede
exec $DRV_FALSO "\$@"
EOF
cat >"$T19/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T19/rede
exec $DRV_FALSO "\$@"
EOF
chmod +x "$T19/bin/drv-a" "$T19/bin/drv-b"

# (1) a soma lida do compose versionado (a técnica
# da suíte do provisionamento)
awk '
  /^  [a-z][a-z-]*:$/ { svc = $1; sub(/:$/, "", svc) }
  /mem_limit:/ {
    v = $2; sub(/"$/, "", v); sub(/^"/, "", v)
    if (v ~ /g$/) { n = substr(v, 1, length(v) - 1) * 1024 }
    else if (v ~ /m$/) { n = substr(v, 1, length(v) - 1) }
    else { n = v }
    mem[svc] = n
  }
  /cpus:/ {
    v = $2; sub(/"$/, "", v); sub(/^"/, "", v)
    cpu[svc] = v
  }
  END {
    m3 = mem["web"] + mem["db"] + mem["redis"]
    c3 = cpu["web"] + cpu["db"] + cpu["redis"]
    printf "%d %.2f\n", m3, c3
  }' "$RAIZ/servidores/misskey/compose.yaml" >"$T19/tetos.txt"
read -r MEM19 CPU19 <"$T19/tetos.txt"
confere "tetos do misskey: os três serviços somam 2816 MiB" \
  "$MEM19" "2816"
confere "tetos do misskey: os três serviços somam 1.75 CPU" \
  "$CPU19" "1.75"
if [ "$MEM19" -le 3072 ] && [ "$MEM19" -gt 1024 ]; then
  ok "tetos do misskey: a soma cabe no teto pesado (3072) e não no envelope dos leves (1024)"
else
  falha "tetos do misskey: a soma de ${MEM19} MiB não discrimina os dois tetos"
fi

# (2) o runner aplica o teto pesado a esta
# configuração: um MiB abaixo de teto + reserva, a
# pré-checagem morre nomeada; no exato, passa
OUT=$(E2E_SUT=misskey E2E_TESTE_MEM_LIVRE_MB=4095 \
  E2E_DRV_A="$T19/bin/drv-a" E2E_DRV_B="$T19/bin/drv-b" \
  roda_runner "$T19" rodada-teto-mis-1) && RC=0 || RC=$?
confere "tetos do misskey: livre = teto + reserva − 1 morre na pré-checagem" \
  "$RC" "2"
if grep -q 'ERR_BANCADA_SEM_JANELA' "$T19/runner.err"; then
  ok "tetos do misskey: a morte é nomeada ERR_BANCADA_SEM_JANELA"
else
  falha "tetos do misskey: stderr sem o erro nomeado: $(cat "$T19/runner.err")"
fi
# a sonda positiva tem mundo próprio: rodada de
# driver falso sobre mundo vivido não é sonda limpa
mkdir -p "$T19/rede2"
cat >"$T19/bin/drv-a2" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T19/rede2
exec $DRV_FALSO "\$@"
EOF
cat >"$T19/bin/drv-b2" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T19/rede2
exec $DRV_FALSO "\$@"
EOF
chmod +x "$T19/bin/drv-a2" "$T19/bin/drv-b2"
OUT=$(E2E_SUT=misskey E2E_TESTE_MEM_LIVRE_MB=4096 \
  E2E_DRV_A="$T19/bin/drv-a2" E2E_DRV_B="$T19/bin/drv-b2" \
  roda_runner "$T19" rodada-teto-mis-2) && RC=0 || RC=$?
confere "tetos do misskey: livre = teto + reserva roda a rodada inteira" \
  "$RC" "0"

# (3) a janela de boot orçada em minutos
BOOT19=$(grep -o 'E2E_TIMEOUT_BOOT:-[0-9]*' \
  "$RAIZ/servidores/misskey/provisionar.sh" \
  | head -n 1 | cut -d- -f2)
confere "janela do misskey: o boot é orçado em 600s" \
  "$BOOT19" "600"
if [ "${BOOT19:-0}" -gt 180 ]; then
  ok "janela do misskey: o orçamento de boot é em minutos, não os 180s genéricos"
else
  falha "janela do misskey: orçamento de boot de ${BOOT19:-0}s não é o da classe pesada"
fi
rm -rf "$T19"

# ================================================================
# Configuração 20: gotosocial × lemmy SEM
# provisionamento (ticket #131) — a linha padrão
# com a adaptação-mãe
# ================================================================
# Os drivers REAIS dos dois lados sobre os stubs,
# a rede compartilhada dos dois mundos (o mundo do
# stub do Lemmy é o formato da rede falsa, como o
# dos outros). O veredito honesto NÃO é o placar
# cheio dos SUTs de 13 operações: é a régua
# declarada da linha padrão (docs/lemmy.md, seção
# «Executor») adaptada ao mundo do stub — passam
# 0, 1, 3 (adaptado), 4, 8, 9 e 10; falham 5 e 6
# por desenho; 2 e 7 são "não suportado" nomeados.
# O 9 passa pelo corte de observação do driver (a
# resposta do mundo do stub à medição aberta do
# R3; a rodada viva é quem mede o GtS de verdade).
# E o rodada.json nomeia o SUT pelos PADRÕES do
# runner (sem E2E_SUT_NOME/E2E_SUT_VERSAO no
# ambiente): Lemmy, e a linha pinada lida do
# harness.

T20=$(mktemp -d)
mundo "$T20"
ANTES20=$(linhas_tabela "$T20/tabela.md")
mkdir -p "$T20/rede/contas" "$T20/rede/tokens" "$T20/estado-a" "$T20/estado-b"
# o mundo do stub do GoToSocial: a alice existe e
# tem token (o molde da configuração 2)
printf 'alice\n' >"$T20/rede/contas/alice"
# e o mundo do stub do Lemmy: as contas pelo handle
# completo, nascendo abertas (o molde de
# tests/lemmy.sh) — incluindo a conta do ator Group:
# é o que a criação da comunidade grava na rede
# compartilhada (o stub a registra em
# community/create); sem ela, o seguir da alice não
# tem alvo
printf 'username=alice\ndomain=probe.local\nlocked=false\n' \
  >"$T20/rede/contas/alice@probe.local"
printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
  >"$T20/rede/contas/bia@tested.local"
printf 'username=bancada\ndomain=tested.local\nlocked=false\ngrupo=1\n' \
  >"$T20/rede/contas/bancada@tested.local"
TOK_A20=$(printf 'token-%s' alice)
TOK_B20=$(printf 'token-%s' bia)
printf 'alice@probe.local\n' >"$T20/rede/tokens/$TOK_A20"
printf 'bia@tested.local\n' >"$T20/rede/tokens/$TOK_B20"
printf '1\n' >"$T20/rede/contador"
# o site e a comunidade fixa, como o
# provisionamento os deixaria (o mundo do stub do
# Lemmy mora na rede compartilhada)
printf 'id=1\nname=bancada\ntitle=Bancada\nposting_restricted_to_mods=false\n' \
  >"$T20/rede/comunidade"
printf 'federation_enabled=true\nregistration_mode=Open\ncaptcha_enabled=false\nrequire_email_verification=false\nfederation_signed_fetch=true\n' \
  >"$T20/rede/site"
# a partida vigente desse mundo provisionado (a
# terceira chave do R1, ticket #141): o site-boot
# que o provisionamento deixaria — a partida que
# leu a chave ligada
printf 'federation_signed_fetch=true\n' \
  >"$T20/rede/site-boot"
# o .env do harness do lemmy, como o
# provisionamento o deixaria: a linha pinada e o
# token da bia (a varredura do pacote o lê daqui)
printf 'E2E_LEMMY_VERSAO=0.19.22\nE2E_LEMMY_TOKEN=%s\n' \
  "$TOK_B20" >"$T20/h-lemmy/.env"
cat >"$T20/bin/drv-a" <<EOF
#!/usr/bin/env bash
export E2E_GTS_URL=https://probe.local
export E2E_GTS_TOKEN=$TOK_A20
export E2E_GTS_ESTADO=$T20/estado-a
export E2E_GTS_CURL=$STUB_GTS
export E2E_GTS_STUB_REDE=$T20/rede
exec $DRV_GTS "\$@"
EOF
cat >"$T20/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_LEMMY_URL=https://tested.local
export E2E_LEMMY_TOKEN=$TOK_B20
export E2E_LEMMY_ESTADO=$T20/estado-b
export E2E_LEMMY_CURL=$STUB_LEM
export E2E_GTS_STUB_REDE=$T20/rede
exec $DRV_LEM "\$@"
EOF
chmod +x "$T20/bin/drv-a" "$T20/bin/drv-b"

OUT=$(E2E_SUT=lemmy \
  E2E_DRV_A="$T20/bin/drv-a" E2E_DRV_B="$T20/bin/drv-b" \
  roda_runner "$T20" rodada-lemmy-1) && RC=0 || RC=$?
PACOTE=$T20/saida/rodada-rodada-lemmy-1

confere "gts×lemmy: o runner sai 1 (as falhas declaradas da linha padrão)" \
  "$RC" "1"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "gts×lemmy: o pacote existe com passos.jsonl"
  confere "gts×lemmy: 11 passos registrados" \
    "$(wc -l <"$PACOTE/passos.jsonl" | tr -d ' ')" "11"
  for p in 0 1 4 8 9 10; do
    confere "gts×lemmy: passo $p passa" \
      "$(veredito "$PACOTE" "$p")" "passa"
  done
  confere "gts×lemmy: passo 2 é não suportado (seguir Person não é modelado)" \
    "$(veredito "$PACOTE" 2)" "não suportado"
  NOTA2_20=$(jq -r 'select(.passo == 2) | .evidencia' "$PACOTE/passos.jsonl")
  case $NOTA2_20 in
    *seguir*) ok "gts×lemmy: a nota do passo 2 nomeia a operação" ;;
    *) falha "gts×lemmy: nota do passo 2: $NOTA2_20" ;;
  esac
  confere "gts×lemmy: passo 3 passa (a forma adaptada: a alice assina a comunidade)" \
    "$(veredito "$PACOTE" 3)" "passa"
  confere "gts×lemmy: a confirmação do passo 3 é a assinatura da comunidade" \
    "$(jq -r 'select(.passo == 3) | .sonda' "$PACOTE/passos.jsonl")" \
    "PASSO3_SEGUINDO_COMUNIDADE"
  confere "gts×lemmy: passo 5 falha (a divergência declarada)" \
    "$(veredito "$PACOTE" 5)" "falha"
  NOTA5_20=$(jq -r 'select(.passo == 5) | .evidencia' "$PACOTE/passos.jsonl")
  case $NOTA5_20 in
    *PASSO5_RECEBEU*)
      ok "gts×lemmy: o passo 5 falha na confirmação do recebimento do P2 (não na contagem — a correção do curtidas do driver)"
      ;;
    *)
      falha "gts×lemmy: o passo 5 falhou fora do ponto declarado: $NOTA5_20"
      ;;
  esac
  confere "gts×lemmy: passo 6 falha por dependência do 5" \
    "$(veredito "$PACOTE" 6)" "falha"
  confere "gts×lemmy: o passo 6 herda a causa nomeada do 5" \
    "$(jq -r 'select(.passo == 6) | .evidencia' "$PACOTE/passos.jsonl")" \
    "depende de: passo 5 (confirmação PASSO5_RECEBEU)"
  confere "gts×lemmy: passo 7 é não suportado por declaração (não por cascata do 5)" \
    "$(veredito "$PACOTE" 7)" "não suportado"
  NOTA7_20=$(jq -r 'select(.passo == 7) | .evidencia' "$PACOTE/passos.jsonl")
  case $NOTA7_20 in
    *reposts*) ok "gts×lemmy: a nota do passo 7 nomeia a operação" ;;
    *) falha "gts×lemmy: nota do passo 7: $NOTA7_20" ;;
  esac
  confere "gts×lemmy: placar do rodada.json é 7/2/2 (a régua offline declarada)" \
    "$(jq -r '"\(.passos.passa)/\(.passos.falha)/\(.passos.nao_suportado)"' "$PACOTE/rodada.json")" \
    "7/2/2"
  confere "gts×lemmy: o rodada.json nomeia o SUT pelo padrão (Lemmy)" \
    "$(jq -r .sut.software "$PACOTE/rodada.json")" "Lemmy"
  confere "gts×lemmy: a versão do SUT é a linha pinada do harness" \
    "$(jq -r .sut.versao "$PACOTE/rodada.json")" "0.19.22"
  confere "gts×lemmy: sem subida, nenhum down é invocado" \
    "$(ordem_down "$T20/rede/docker.log")" ""
else
  falha "gts×lemmy: pacote não foi gerado: $OUT / $(cat "$T20/runner.err")"
fi
confere "gts×lemmy: a tabela ganhou exatamente uma linha" \
  "$(linhas_tabela "$T20/tabela.md")" "$((ANTES20 + 1))"
if grep '^| 20' "$T20/tabela.md" | grep -q 'Lemmy 0.19.22'; then
  ok "gts×lemmy: a linha da tabela nomeia o SUT e a linha pinada"
else
  falha "gts×lemmy: linha da tabela: $(grep '^| 20' "$T20/tabela.md" | tail -n 1)"
fi
rm -rf "$T20"

# ================================================================
# Configuração 21: provisionamento REAL conjunto
# com o lemmy (ticket #131) — o pacote sem segredo,
# a fiação conjunta e a derrubada, com o SUT novo
# ================================================================
# A configuração 18 com o SUT trocado: os dois
# provisionamentos rodam sobre os stubs (o do
# Lemmy com o one-off prepara do pictrs e a entrega
# da confiança ao par dentro dele, molde do #106) e
# a rodada completa a coreografia — com os passos
# 5 e 6 falhando DE DECLARADOS, como na
# configuração 20: a rodada sai 1 e o pacote fecha
# mesmo assim. As afirmações: o token da bia que o
# provisionamento receber NÃO está no pacote — nem
# os segredos da instância que ele gerar no host (a
# senha do Postgres, a senha do admin do bloco
# setup e a chave do pictrs; a varredura cobre as
# chaves de segredo do SUT), a CA do lemmy é anexada
# à loja do GtS com o restart conjunto, os logs do
# pacote são gotosocial.log + lemmy.log com
# conteúdo, coletados antes da derrubada, e a ordem
# da derrubada é lemmy antes de GtS.

T21=$(mktemp -d)
mundo "$T21"
ANTES21=$(linhas_tabela "$T21/tabela.md")
mkdir -p "$T21/host-tmp"
touch "$T21/rede/rede-bancada"
printf 'E2E_GTS_SENHA_ALICE=canario-131-senha-alice\nE2E_GTS_TOKEN=\n' \
  >"$T21/h-gts/.env"
# o .env do harness do lemmy com a linha pinada e
# os três digests, e o token vazio: quem o preenche
# é o provisionamento, na resposta do register (o
# JWT vem na criação da conta)
{
  printf 'E2E_LEMMY_VERSAO=0.19.22\n'
  printf 'E2E_LEMMY_DIGEST=313babf09eff312200e5e21db77a80e090adacb9a34cbb478b53fff558f95716\n'
  printf 'E2E_LEMMY_DIGEST_POSTGRES=830a3a68b44ea68ed62cf4410a1dfee3f52e24367e57ca5cfe089a0dcfe5e3bf\n'
  printf 'E2E_LEMMY_DIGEST_PICTRS=6c64d7d282b67931716861b92bce48392791b57b571f5b7bbe132a10b4f0c39e\n'
  printf 'E2E_LEMMY_TOKEN=\n'
} >"$T21/h-lemmy/.env"

OUT=$(E2E_SUT=lemmy roda_runner_real "$T21" rodada-lemmy-real-1) \
  && RC=0 || RC=$?
PACOTE=$T21/saida/rodada-rodada-lemmy-real-1

confere "lemmy real: a rodada com provisionamento conjunto sai 1 (as falhas declaradas)" \
  "$RC" "1"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "lemmy real: o pacote existe com passos.jsonl"
  confere "lemmy real: passo 1 passa (provisionamento + P1)" \
    "$(veredito "$PACOTE" 1)" "passa"
  confere "lemmy real: passo 5 falha (a divergência declarada, também com provisionamento)" \
    "$(veredito "$PACOTE" 5)" "falha"
  confere "lemmy real: passo 10 passa (derrubada)" \
    "$(veredito "$PACOTE" 10)" "passa"
  NDOWNS21=$(grep -c 'seq down$' "$T21/rede/docker.log" || true)
  confere "lemmy real: a derrubada rodou uma vez só (down -v ×2)" \
    "$NDOWNS21" "2"
  confere "lemmy real: a ordem da derrubada é lemmy antes de GtS" \
    "$(ordem_down "$T21/rede/docker.log")" "h-lemmy h-gts "
  if grep -q 'raiz-de-ca-de-mentira-da-bancada-h-lemmy' \
    "$T21/h-gts/.bancada/ca-raiz.crt"; then
    ok "lemmy real: a CA do lemmy foi anexada à loja do GtS"
  else
    falha "lemmy real: a CA do lemmy não está na loja do GtS"
  fi
  NRESTART21=$(grep -c 'seq restart gotosocial' "$T21/rede/docker.log" || true)
  confere "lemmy real: o restart conjunto é o segundo restart do GtS" \
    "$NRESTART21" "2"
  LINHA_LOG21=$(grep -n 'seq logs projeto=' "$T21/rede/docker.log" \
    | head -n 1 | cut -d: -f1)
  LINHA_DOWN21=$(grep -n 'seq down projeto=' "$T21/rede/docker.log" \
    | head -n 1 | cut -d: -f1)
  if [ -n "$LINHA_LOG21" ] && [ -n "$LINHA_DOWN21" ] \
    && [ "$LINHA_LOG21" -lt "$LINHA_DOWN21" ]; then
    ok "lemmy real: os logs são coletados antes da derrubada"
  else
    falha "lemmy real: ordem logs×down (logs na linha ${LINHA_LOG21:-nenhuma}, down na ${LINHA_DOWN21:-nenhuma})"
  fi
  if grep -q 'stub: log falso do projeto' "$PACOTE/logs/gotosocial.log" \
    && grep -q 'stub: log falso do projeto' "$PACOTE/logs/lemmy.log"; then
    ok "lemmy real: os logs do pacote são gotosocial.log + lemmy.log, com conteúdo"
  else
    falha "lemmy real: logs do pacote (gts: $(ls "$PACOTE/logs" 2>/dev/null | tr '\n' ' '))"
  fi
  confere "lemmy real: o rodada.json nomeia o SUT pelo padrão (Lemmy)" \
    "$(jq -r .sut.software "$PACOTE/rodada.json")" "Lemmy"
  confere "lemmy real: a versão do SUT é a linha pinada" \
    "$(jq -r .sut.versao "$PACOTE/rodada.json")" "0.19.22"
else
  falha "lemmy real: pacote não foi gerado: $OUT / $(cat "$T21/runner.err")"
fi
TOK_B21=$(sed -n 's/^E2E_LEMMY_TOKEN=//p' "$T21/h-lemmy/.env" | tail -n 1)
if [ -n "$TOK_B21" ]; then
  ok "lemmy real: o provisionamento gerou o token do lemmy"
else
  falha "lemmy real: o token não foi gerado no .env do harness"
fi
if [ -n "$TOK_B21" ] && grep -rqF "$TOK_B21" "$PACOTE" 2>/dev/null; then
  falha "lemmy real: o pacote contém o token do lemmy (a varredura não o cobre)"
else
  ok "lemmy real: o pacote não contém o token do lemmy"
fi
for CHAVE21 in DB_SENHA ADMIN_SENHA PICTRS_CHAVE; do
  SEGREDO21=$(sed -n "s/^E2E_LEMMY_${CHAVE21}=//p" \
    "$T21/h-lemmy/.env" | tail -n 1)
  if [ -n "$SEGREDO21" ]; then
    ok "lemmy real: o provisionamento gerou o segredo $CHAVE21"
  else
    falha "lemmy real: o segredo $CHAVE21 não foi gerado no .env do harness"
  fi
  if [ -n "$SEGREDO21" ] && grep -rqF "$SEGREDO21" "$PACOTE" 2>/dev/null; then
    falha "lemmy real: o pacote contém o segredo $CHAVE21 (a varredura não o cobre)"
  else
    ok "lemmy real: o pacote não contém o segredo $CHAVE21"
  fi
done
if grep -q "sed -n 's/^E2E_LEMMY_TOKEN=//p'" "$PACOTE/bin/drv-b" 2>/dev/null; then
  ok "lemmy real: o wrapper drv-b resolve o token do lemmy na invocação"
else
  falha "lemmy real: o wrapper drv-b não resolve o token do lemmy"
fi
confere "lemmy real: a tabela ganhou exatamente uma linha" \
  "$(linhas_tabela "$T21/tabela.md")" "$((ANTES21 + 1))"
rm -rf "$T21"

# ================================================================
# Configuração 22: os tetos da classe pesada e a
# janela no orçamento do runner (ticket #131)
# ================================================================
# O Lemmy é classe pesada, como o Mastodon, o
# Pixelfed e o Misskey: a soma dos três serviços do
# produto (1792 MiB) pede o teto de 3072 MiB da
# rodada, não o envelope dos SUTs leves. Aqui o
# orçamento é afirmado como DADO, em três leituras:
# (1) a soma dos três serviços, lida do compose
# versionado, é a declarada pelo filho A (1792 MiB
# / 1,75 CPU) — cabe no teto de 3072 MiB e NÃO cabe
# nos 1024 MiB dos leves; (2) o runner APLICA o teto
# pesado a esta configuração: com a RAM livre um
# MiB abaixo de teto + reserva (3072 + 1024), a
# pré-checagem morre ERR_BANCADA_SEM_JANELA; no
# exato, a rodada passa pela pré-checagem e roda;
# (3) a janela de boot do provisionamento do Lemmy
# é a orçada em minutos (600s padrão), não os 180s
# genéricos da lib.

T22=$(mktemp -d)
mundo "$T22"
mkdir -p "$T22/rede"
cat >"$T22/bin/drv-a" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T22/rede
exec $DRV_FALSO "\$@"
EOF
cat >"$T22/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_FALSO_REDE=$T22/rede
exec $DRV_FALSO "\$@"
EOF
chmod +x "$T22/bin/drv-a" "$T22/bin/drv-b"

# (1) a soma lida do compose versionado (a técnica
# da suíte do provisionamento)
awk '
  /^  [a-z][a-z-]*:$/ { svc = $1; sub(/:$/, "", svc) }
  /mem_limit:/ {
    v = $2; sub(/"$/, "", v); sub(/^"/, "", v)
    if (v ~ /g$/) { n = substr(v, 1, length(v) - 1) * 1024 }
    else if (v ~ /m$/) { n = substr(v, 1, length(v) - 1) }
    else { n = v }
    mem[svc] = n
  }
  /cpus:/ {
    v = $2; sub(/"$/, "", v); sub(/^"/, "", v)
    cpu[svc] = v
  }
  END {
    m3 = mem["lemmy"] + mem["db"] + mem["pictrs"]
    c3 = cpu["lemmy"] + cpu["db"] + cpu["pictrs"]
    printf "%d %.2f\n", m3, c3
  }' "$RAIZ/servidores/lemmy/compose.yaml" >"$T22/tetos.txt"
read -r MEM22 CPU22 <"$T22/tetos.txt"
confere "tetos do lemmy: os três serviços somam 1792 MiB" \
  "$MEM22" "1792"
confere "tetos do lemmy: os três serviços somam 1.75 CPU" \
  "$CPU22" "1.75"
if [ "$MEM22" -le 3072 ] && [ "$MEM22" -gt 1024 ]; then
  ok "tetos do lemmy: a soma cabe no teto pesado (3072) e não no envelope dos leves (1024)"
else
  falha "tetos do lemmy: a soma de ${MEM22} MiB não discrimina os dois tetos"
fi

# (2) o runner aplica o teto pesado a esta
# configuração: um MiB abaixo de teto + reserva, a
# pré-checagem morre nomeada; no exato, passa
OUT=$(E2E_SUT=lemmy E2E_TESTE_MEM_LIVRE_MB=4095 \
  E2E_DRV_A="$T22/bin/drv-a" E2E_DRV_B="$T22/bin/drv-b" \
  roda_runner "$T22" rodada-teto-lem-1) && RC=0 || RC=$?
confere "tetos do lemmy: livre = teto + reserva − 1 morre na pré-checagem" \
  "$RC" "2"
if grep -q 'ERR_BANCADA_SEM_JANELA' "$T22/runner.err"; then
  ok "tetos do lemmy: a morte é nomeada ERR_BANCADA_SEM_JANELA"
else
  falha "tetos do lemmy: stderr sem o erro nomeado: $(cat "$T22/runner.err")"
fi
# a sonda positiva NÃO é de driver falso: a rede
# falsa entrega por follow de AUTOR e não modela
# a distribuição pela comunidade — nesta linha o
# passo 3 adaptado assina a comunidade, e o P1 da
# bia nunca "chegaria" à alice no mundo falso (a
# rodada de mentira mediu exatamente isso na
# primeira corrida desta configuração: o passo 4
# morria por desenho do falso, não do teto). A
# sonda positiva é o mundo da configuração 20
# (drivers reais sobre os stubs): com a RAM no
# exato, a rodada NÃO morre na pré-checagem — ela
# roda inteira e sai 1, com as falhas declaradas
# da linha, e o pacote fecha.
mkdir -p "$T22/rede2/contas" "$T22/rede2/tokens" \
  "$T22/estado-a" "$T22/estado-b"
printf 'alice\n' >"$T22/rede2/contas/alice"
printf 'username=alice\ndomain=probe.local\nlocked=false\n' \
  >"$T22/rede2/contas/alice@probe.local"
printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
  >"$T22/rede2/contas/bia@tested.local"
printf 'username=bancada\ndomain=tested.local\nlocked=false\ngrupo=1\n' \
  >"$T22/rede2/contas/bancada@tested.local"
printf 'alice@probe.local\n' >"$T22/rede2/tokens/token-alice"
printf 'bia@tested.local\n' >"$T22/rede2/tokens/token-bia"
printf '1\n' >"$T22/rede2/contador"
printf 'id=1\nname=bancada\ntitle=Bancada\nposting_restricted_to_mods=false\n' \
  >"$T22/rede2/comunidade"
printf 'federation_enabled=true\nregistration_mode=Open\ncaptcha_enabled=false\nrequire_email_verification=false\n' \
  >"$T22/rede2/site"
printf 'E2E_LEMMY_VERSAO=0.19.22\nE2E_LEMMY_TOKEN=token-bia\n' \
  >"$T22/h-lemmy/.env"
cat >"$T22/bin/drv-a2" <<EOF
#!/usr/bin/env bash
export E2E_GTS_URL=https://probe.local
export E2E_GTS_TOKEN=token-alice
export E2E_GTS_ESTADO=$T22/estado-a
export E2E_GTS_CURL=$STUB_GTS
export E2E_GTS_STUB_REDE=$T22/rede2
exec $DRV_GTS "\$@"
EOF
cat >"$T22/bin/drv-b2" <<EOF
#!/usr/bin/env bash
export E2E_LEMMY_URL=https://tested.local
export E2E_LEMMY_TOKEN=token-bia
export E2E_LEMMY_ESTADO=$T22/estado-b
export E2E_LEMMY_CURL=$STUB_LEM
export E2E_GTS_STUB_REDE=$T22/rede2
exec $DRV_LEM "\$@"
EOF
chmod +x "$T22/bin/drv-a2" "$T22/bin/drv-b2"
OUT=$(E2E_SUT=lemmy E2E_TESTE_MEM_LIVRE_MB=4096 \
  E2E_DRV_A="$T22/bin/drv-a2" E2E_DRV_B="$T22/bin/drv-b2" \
  roda_runner "$T22" rodada-teto-lem-2) && RC=0 || RC=$?
confere "tetos do lemmy: livre = teto + reserva roda a rodada inteira (sai 1, as falhas declaradas — não a morte da pré-checagem)" \
  "$RC" "1"
if [ -f "$T22/saida/rodada-rodada-teto-lem-2/passos.jsonl" ]; then
  ok "tetos do lemmy: a sonda positiva gerou o pacote (a pré-checagem passou)"
else
  falha "tetos do lemmy: a sonda positiva não gerou pacote: $OUT / $(cat "$T22/runner.err")"
fi

# (3) a janela de boot orçada em minutos
BOOT22=$(grep -o 'E2E_TIMEOUT_BOOT:-[0-9]*' \
  "$RAIZ/servidores/lemmy/provisionar.sh" \
  | head -n 1 | cut -d- -f2)
confere "janela do lemmy: o boot é orçado em 600s" \
  "$BOOT22" "600"
if [ "${BOOT22:-0}" -gt 180 ]; then
  ok "janela do lemmy: o orçamento de boot é em minutos, não os 180s genéricos"
else
  falha "janela do lemmy: orçamento de boot de ${BOOT22:-0}s não é o da classe pesada"
fi
rm -rf "$T22"

# ================================================================
# Configuração 23: gotosocial × lemmy na
# COREOGRAFIA DO LEMMY (ticket #132) — a trilha de
# grupo, desenhada pra passar inteira
# ================================================================
# O mesmo mundo da configuração 20 (drivers reais
# sobre os stubs, sem provisionamento), com a
# coreografia selecionada: E2E_COREOGRAFIA=grupo.
# A régua declarada desta linha é o placar cheio
# (docs/lemmy.md, seção «A coreografia do Lemmy»):
# os 11 passos passam e o runner sai 0 — a
# comunidade distribui, o fio atravessa nos dois
# sentidos, o bloqueio local corta a observação e
# a deleção some dos dois lados. O pacote e a
# tabela registram a escolha. E a seleção errada
# morre nomeada antes de qualquer passo.

T23=$(mktemp -d)
mundo "$T23"
ANTES23=$(linhas_tabela "$T23/tabela.md")
mkdir -p "$T23/rede/contas" "$T23/rede/tokens" "$T23/estado-a" "$T23/estado-b"
# o mundo compartilhado, o molde da configuração
# 20: a alice do GtS, as contas pelo handle
# completo (incluindo o ator Group), os tokens, o
# site aberto e a comunidade fixa
printf 'alice\n' >"$T23/rede/contas/alice"
printf 'username=alice\ndomain=probe.local\nlocked=false\n' \
  >"$T23/rede/contas/alice@probe.local"
printf 'username=bia\ndomain=tested.local\nlocked=false\n' \
  >"$T23/rede/contas/bia@tested.local"
printf 'username=bancada\ndomain=tested.local\nlocked=false\ngrupo=1\n' \
  >"$T23/rede/contas/bancada@tested.local"
TOK_A23=$(printf 'token-%s' alice)
TOK_B23=$(printf 'token-%s' bia)
printf 'alice@probe.local\n' >"$T23/rede/tokens/$TOK_A23"
printf 'bia@tested.local\n' >"$T23/rede/tokens/$TOK_B23"
printf '1\n' >"$T23/rede/contador"
printf 'id=1\nname=bancada\ntitle=Bancada\nposting_restricted_to_mods=false\n' \
  >"$T23/rede/comunidade"
printf 'federation_enabled=true\nregistration_mode=Open\ncaptcha_enabled=false\nrequire_email_verification=false\n' \
  >"$T23/rede/site"
printf 'E2E_LEMMY_VERSAO=0.19.22\nE2E_LEMMY_TOKEN=%s\n' \
  "$TOK_B23" >"$T23/h-lemmy/.env"
cat >"$T23/bin/drv-a" <<EOF
#!/usr/bin/env bash
export E2E_GTS_URL=https://probe.local
export E2E_GTS_TOKEN=$TOK_A23
export E2E_GTS_ESTADO=$T23/estado-a
export E2E_GTS_CURL=$STUB_GTS
export E2E_GTS_STUB_REDE=$T23/rede
exec $DRV_GTS "\$@"
EOF
cat >"$T23/bin/drv-b" <<EOF
#!/usr/bin/env bash
export E2E_LEMMY_URL=https://tested.local
export E2E_LEMMY_TOKEN=$TOK_B23
export E2E_LEMMY_ESTADO=$T23/estado-b
export E2E_LEMMY_CURL=$STUB_LEM
export E2E_GTS_STUB_REDE=$T23/rede
exec $DRV_LEM "\$@"
EOF
chmod +x "$T23/bin/drv-a" "$T23/bin/drv-b"

OUT=$(E2E_SUT=lemmy E2E_COREOGRAFIA=grupo \
  E2E_DRV_A="$T23/bin/drv-a" E2E_DRV_B="$T23/bin/drv-b" \
  roda_runner "$T23" rodada-lemmy-grupo-1) && RC=0 || RC=$?
PACOTE=$T23/saida/rodada-rodada-lemmy-grupo-1

confere "gts×lemmy/grupo: o runner sai 0 (a régua da trilha é passar em todas)" \
  "$RC" "0"
if [ -f "$PACOTE/passos.jsonl" ]; then
  ok "gts×lemmy/grupo: o pacote existe com passos.jsonl"
  confere "gts×lemmy/grupo: 11 passos registrados" \
    "$(wc -l <"$PACOTE/passos.jsonl" | tr -d ' ')" "11"
  for p in 0 1 2 3 4 5 6 7 8 9 10; do
    confere "gts×lemmy/grupo: passo $p passa" \
      "$(veredito "$PACOTE" "$p")" "passa"
  done
  confere "gts×lemmy/grupo: a confirmação do passo 2 é a assinatura da comunidade" \
    "$(jq -r 'select(.passo == 2) | .sonda' "$PACOTE/passos.jsonl")" \
    "GRUPO2_SEGUINDO_COMUNIDADE"
  confere "gts×lemmy/grupo: a confirmação do passo 3 é o recebimento pelo Announce" \
    "$(jq -r 'select(.passo == 3) | .sonda' "$PACOTE/passos.jsonl")" \
    "GRUPO3_RECEBEU"
  confere "gts×lemmy/grupo: a confirmação do passo 4 é a contagem de votos" \
    "$(jq -r 'select(.passo == 4) | .sonda' "$PACOTE/passos.jsonl")" \
    "GRUPO4_CURTIDAS"
  confere "gts×lemmy/grupo: a confirmação do passo 5 é o recebimento do comentário remoto" \
    "$(jq -r 'select(.passo == 5) | .sonda' "$PACOTE/passos.jsonl")" \
    "GRUPO5_RECEBEU"
  confere "gts×lemmy/grupo: a confirmação do passo 6 é a contagem na resposta da alice" \
    "$(jq -r 'select(.passo == 6) | .sonda' "$PACOTE/passos.jsonl")" \
    "GRUPO6_CURTIDAS"
  confere "gts×lemmy/grupo: a confirmação do passo 7 é o recebimento da foto" \
    "$(jq -r 'select(.passo == 7) | .sonda' "$PACOTE/passos.jsonl")" \
    "GRUPO7_RECEBEU"
  confere "gts×lemmy/grupo: a confirmação do passo 8 é o corte do bloqueio" \
    "$(jq -r 'select(.passo == 8) | .sonda' "$PACOTE/passos.jsonl")" \
    "GRUPO8_CORTE"
  confere "gts×lemmy/grupo: a confirmação do passo 9 é a deleção no lado do par" \
    "$(jq -r 'select(.passo == 9) | .sonda' "$PACOTE/passos.jsonl")" \
    "GRUPO9_SUMIU_PAR"
  confere "gts×lemmy/grupo: placar do rodada.json é 11/0/0 (a régua declarada)" \
    "$(jq -r '"\(.passos.passa)/\(.passos.falha)/\(.passos.nao_suportado)"' "$PACOTE/rodada.json")" \
    "11/0/0"
  confere "gts×lemmy/grupo: o rodada.json registra a coreografia" \
    "$(jq -r .coreografia "$PACOTE/rodada.json")" "grupo"
  confere "gts×lemmy/grupo: o rodada.json nomeia o SUT (Lemmy)" \
    "$(jq -r .sut.software "$PACOTE/rodada.json")" "Lemmy"
  confere "gts×lemmy/grupo: sem subida, nenhum down é invocado" \
    "$(ordem_down "$T23/rede/docker.log")" ""
else
  falha "gts×lemmy/grupo: pacote não foi gerado: $OUT / $(cat "$T23/runner.err")"
fi
confere "gts×lemmy/grupo: a tabela ganhou exatamente uma linha" \
  "$(linhas_tabela "$T23/tabela.md")" "$((ANTES23 + 1))"
LINHA23=$(grep '^| 20' "$T23/tabela.md" | tail -n 1)
case $LINHA23 in
  *"coreografia: grupo (trilha T-GRUPO)"*)
    ok "gts×lemmy/grupo: a nota da linha da tabela nomeia a trilha"
    ;;
  *)
    falha "gts×lemmy/grupo: a nota da linha não nomeia a trilha: $LINHA23"
    ;;
esac

# a seleção errada morre nomeada antes de
# qualquer passo: grupo é a trilha do Lemmy, e
# valor desconhecido não é coreografia nenhuma
OUT=$(E2E_SUT=trama E2E_COREOGRAFIA=grupo \
  E2E_DRV_A="$T23/bin/drv-a" E2E_DRV_B="$T23/bin/drv-b" \
  roda_runner "$T23" rodada-grupo-sut-errado) && RC=0 || RC=$?
confere "seleção: grupo com SUT que não é o Lemmy sai 2" "$RC" "2"
if grep -q 'ERR_BANCADA_CONFIG' "$T23/runner.err"; then
  ok "seleção: a morte é nomeada ERR_BANCADA_CONFIG"
else
  falha "seleção: stderr sem o erro nomeado: $(cat "$T23/runner.err")"
fi
OUT=$(E2E_SUT=lemmy E2E_COREOGRAFIA=danada \
  E2E_DRV_A="$T23/bin/drv-a" E2E_DRV_B="$T23/bin/drv-b" \
  roda_runner "$T23" rodada-grupo-desconhecida) && RC=0 || RC=$?
confere "seleção: coreografia desconhecida sai 2" "$RC" "2"
if grep -q 'ERR_BANCADA_CONFIG' "$T23/runner.err"; then
  ok "seleção: a morte da desconhecida é nomeada ERR_BANCADA_CONFIG"
else
  falha "seleção: stderr sem o erro nomeado (desconhecida): $(cat "$T23/runner.err")"
fi
rm -rf "$T23"

printf '%s\n' '---'
printf 'verificações: %d, falhas: %d\n' "$TOTAL" "$FALHAS"
if [ "$FALHAS" -eq 0 ]; then
  printf 'TESTE RUNNER: VERDE\n'
  exit 0
fi
printf 'TESTE RUNNER: VERMELHO\n'
exit 1
