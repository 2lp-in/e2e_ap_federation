# SPEC-001: Protocolo E2E de federação ActivityPub — fundação do instrumento

Ticket #1, fundação do instrumento. Este repo é a casa de um
**projeto separado**: um protocolo de teste E2E que valida
software real de federação ActivityPub em ambiente controlado,
previsível e auditável. O Trama é o primeiro consumidor e o
primeiro *tested server* (o pedido original é o trama#61); o
instrumento não é parte do Trama e serve a qualquer software
que federe.

Histórico que esta SPEC consolida: o material herdado de
setembro/2026 neste repo (stack integrada e caderno de
defeitos das sessões em `docs/sessions/`), o desenho aprovado
no trama#61, as fases 1–3 do trama#64 (SPEC-025, registrada lá
como superseded pelo reenquadramento de 2026-12-19) e as
decisões da Lumen de 2026-12-19. Onde a SPEC-025 e esta SPEC
divergem, vale esta: o instrumento é genérico, e o Trama
aparece nela só como o primeiro SUT.

## Papéis

Toda rodada tem os mesmos papéis, com os mesmos nomes:

- **Test server** — o par de referência da rodada. Sobe já
  pronto: usuária padrão criada e post P1 do corpus publicado.
  É contra ele que o SUT federa.
- **Tested server (SUT)** — o software sob teste. Sobe com a
  usuária padrão dele, cuja primeira ação da coreografia é
  seguir a usuária do test server.
- **Runner** — orquestra a rodada inteira sem intervenção
  manual: pré-checagens, subida, provisionamento, coreografia,
  pacote de auditoria e derrubada. É o único que conhece a
  coreografia.
- **Driver** — adaptador de um software concreto à interface
  única do instrumento (contrato no ticket #4). Cada software
  que entra numa rodada, como test server ou como SUT, ganha
  um driver implementado uma vez, sempre pela CLI/API do
  próprio software, nunca por clique em UI. Trocar o software
  sob teste é trocar o driver; a coreografia não muda.
- **Agente validador** — ator ActivityPub nosso, mínimo e
  estrito, do estágio P (abaixo). Ocupa o papel de test server
  nas rodadas de validação de protocolo.

## Dois estágios: P valida protocolo, R caça idiossincrasia

- **Estágio P (protocolo)** — antes das rodadas reais, o
  agente validador (ticket #3) roda a coreografia como test
  server: WebFinger, documento de ator com chaves fixas
  versionadas, inbox que grava tudo cru (headers, assinatura,
  corpo) antes de responder, outbox que entrega atividades
  assinadas sob comando do runner. Sem UI, sem timeline, sem
  banco além do log da rodada. O estágio P pega desvio de
  especificação com a evidência crua na mão.
- **Estágio R (real)** — rodadas contra implementações de
  verdade, com o software real no papel de test server. É
  aqui que se testam as **idiossincrasias** de cada
  implementação — objetivo central do projeto, com o
  Mastodon à frente (ticket #7). Divergência encontrada no R
  é registrada como idiossincrasia nomeada, não como "falha"
  genérica.
- O estágio P é antessala, não substituto: passar no P não
  dispensa o R, e o P nunca julga comportamento que só existe
  em implementação real.
- **Sanidade do agente**: o agente codifica o nosso
  entendimento da especificação. Antes de julgar qualquer SUT,
  ele roda a coreografia contra um conhecido-bom (o
  GoToSocial pinado do v1); se falhar contra ele, o defeito é
  do agente até prova em contrário.

## Versão 1 e mapa de tickets

O **v1 do instrumento tem o GoToSocial pinado como test
server** (ticket #5: harness do zero, imagem pinada por versão
e digest, sobe provisionado) e a **primeira rodada real é o
Trama como tested server contra ele** (ticket #6). O mapa
completo, todos os tickets criados antes de qualquer código:

| # | Ticket |
| --- | --- |
| #1 | Fundação: esta SPEC |
| #2 | Higiene do material herdado |
| #3 | Estágio P: agente validador de protocolo |
| #4 | Contrato de driver |
| #5 | v1: test server GoToSocial pinado |
| #6 | Rodada inaugural: Trama × GoToSocial |
| #7 | Rodada real: Mastodon (idiossincrasias) |
| #8 | Rodada real: Pixelfed |
| #9 | Rodada real: Misskey |
| #10 | Suíte secundária de variações |
| #11 | Lemmy/BookWyrm — condicional/futuro |

## Identidades e corpus padronizados

Nomes, perfis e conteúdo são os mesmos em toda rodada, pra
comparar rodada com rodada e software com software:

- Usuárias: **`alice@probe.local`** no test server e
  **`bia@tested.local`** no SUT, com avatar e bio fixos
  versionados nos dois lados.
- **Corpus padrão** versionado neste repo:
  - **P1** — texto puro com marcador da rodada (`{{run_id}}`
    no template, normalizado na comparação: conteúdo
    comparável, rodada rastreável);
  - **P2** — menção + hashtag + emoji;
  - **P3** — foto com texto alternativo;
  - **P4** — com CW/spoiler.
- IDs e timestamps variam por natureza e são normalizados na
  comparação; todo o resto compara exato contra o corpus.
- Variações (valores de perfil, formatos e tamanhos de mídia,
  firulas por SUT) são a **suíte secundária** do ticket #10:
  parâmetros sobre a mesma coreografia, nunca um roteiro
  forjado. A rodada padrão não depende de nenhuma variação.

## Coreografia padrão

A bateria é uma coreografia numerada — ação de um lado,
confirmação observável do outro — e não uma lista solta. Se
um passo falha, a rodada para nele e o veredito nomeia o
salto exato em que a federação quebrou.

| # | Quem age | Ação | Quem confirma | Critério |
| --- | --- | --- | --- | --- |
| 0 | runner | tenta alcançar fora da rede | runner | a tentativa **falha** (prova negativa de vazamento) |
| 1 | test server | sobe com alice + P1 já publicado | runner | WebFinger + ator + P1 no outbox |
| 2 | SUT | bia segue alice | test server | Follow recebido (no P: assinado, no inbox cru) |
| 3 | test server | Accept + segue bia de volta | SUT | bia consta seguida por alice |
| 4 | SUT | bia posta P1 | test server | Create recebido, conteúdo igual ao corpus |
| 5 | test server | curte o P1 da bia e posta P2 | SUT | curtida conta 1; P2 observável pela bia |
| 6 | SUT | bia curte P2 e responde P2 | test server | Like + Create com `inReplyTo` = P2 |
| 7 | test server | reposta a reply da bia | SUT | Announce conta no post da bia |
| 8 | SUT | bia deleta P1 | test server | Delete/Tombstone; P1 some do test server |
| 9 | test server | alice bloqueia bia; bia posta P3 | test server | P3 **não** chega (espera com timeout curto) |
| 10 | runner | derruba tudo (`down -v`) | runner | rede e volumes limpos |

Regras da coreografia:

- Toda confirmação é **wait trigger** (seção própria abaixo);
  passo sem confirmação dentro do timeout é falha nomeada,
  não espera infinita nem `sleep` disfarçado.
- Os passos destrutivos (8, deleção; 9, bloqueio) vão no fim
  de propósito: nada depois deles depende do estado que eles
  destroem.
- Veredito por passo: `passa`, `falha` ou `não suportado` —
  este último exige nota justificando (superfície que o
  software não modela), nunca chute. Falha de um passo não
  omite os seguintes do pacote: dependente de passo falho
  recebe `falha` com a dependência nomeada.

## Contrato de driver (resumo; detalhe no #4)

Interface única que todo driver implementa, via CLI/API do
software:

- Ações: `seguir`, `postar(corpus_id)`, `responder`, `curtir`,
  `repostar`, `bloquear`, `deletar`.
- Observações: `recebeu?(corpus_id)`, `seguidoras`, `seguindo`,
  `curtidas(post)`, `reposts(post)`, `sumiu?(corpus_id)`.

O runner fala só com essa interface e com a coreografia. No
estágio P, as confirmações do lado do test server vêm do
inbox cru do agente; no estágio R, das observações do driver
do software real. Driver novo só entra em rodada depois de
passar na suíte de contrato do #4.

## Wait trigger com confirmação (proibido `sleep` fixo)

Toda espera — boot de serviço, propagação de follow, entrega
de post, contagem de reação, propagação de deleção — é
polling com critério observável, nunca tempo fixo. O defeito
central de setembro/2026 foi confiar em `sleep 20`: a fila do
outro lado atrasa um pouco mais e o post nasce antes do follow
existir, indo pro vazio.

Contrato do wait trigger, função única do runner
(`esperar <nome> <sonda> <timeout>`):

- A **sonda** sai 0 só quando o fato esperado é observável:
  observação do driver, API do software, banco dele, ou
  inbox/estado do agente validador no estágio P. Dormir entre
  sondas é intervalo de polling, não sincronização — quem
  libera o passo seguinte é a sonda passar, nunca o relógio.
- Timeouts nomeados por classe de espera (boot, propagação,
  contagem), constantes do runner; cada `esperar` registra
  nome, sonda e tempo decorrido no log da rodada.
- Timeout é falha nomeada (`ERR_ESPERA_<NOME>`), com a última
  saída da sonda no pacote de auditoria.
- `sleep` como sincronização é proibido no runner e nos
  provisionamentos, fora do intervalo interno do polling.

## Ambiente: obizero bare, rede selada

Decisão da Lumen (2026-12-18), forma permanente:

- **Host: obizero, execução bare no host**, com o runtime que
  já serve as stacks da casa (Docker + Compose). A VM da Blau
  é posto de comando/orquestração (sem runtime de contêiner)
  e a sandbox dela no obizero (teto de 1 CPU/1 GiB, sem socket
  do Docker) não é o host da bancada.
- **Um SUT por vez, sobe-roda-derruba**: cada rodada é `up` →
  coreografia → `down -v`, também em caso de falha (o veredito
  é registrado antes de derrubar). Runner recusa rodada nova
  com projeto da bancada ainda de pé (`ERR_BANCADA_OCUPADA`).
  Nenhuma instância da bancada é permanente, em host nenhum.
- **Rede selada, sem vazamento**: rede Docker própria com
  `internal: true`, DNS só pros domínios pré-definidos da
  bancada (`probe.local`, `tested.local`); nenhuma porta
  publicada em interface pública, nenhum domínio da bancada é
  público, nenhum vhost entra no Caddy de produção. Imagens
  são baixadas numa fase anterior e separada da rodada — a
  rodada em si não tem egress. O passo 0 da coreografia prova
  o selamento a cada rodada.
- **TLS de verdade dentro da rede**: Caddy da bancada com
  `tls internal` é a borda única, servindo os domínios
  `*.local` na rede própria; a CA local é injetada na loja de
  confiança de **todos** os contêineres que federam, web **e**
  worker (lição de setembro: o worker do Pixelfed sem a CA
  não federava), seguida de restart e wait trigger de TLS
  antes de qualquer provisionamento. Sem atalho HTTP:
  assinatura e descoberta se comportam diferente sem TLS.
- **O obizero é produção**, então valem limites explícitos e
  janela: tetos de memória/CPU por serviço no Compose de cada
  software, e pré-checagem nomeada antes de subir qualquer
  contêiner — RAM livre do host de pelo menos o teto do
  conjunto **mais 1 GiB de reserva** pros serviços de
  produção; sem janela, aborta com `ERR_BANCADA_SEM_JANELA`.
  Tetos iniciais (a AGY ajusta ao real do host no
  tulipa-infra#188; os finais são os do laudo dele, e mudar
  teto é emendar esta tabela):

  | Conjunto | Teto de RAM | Teto de CPU |
  | --- | --- | --- |
  | GoToSocial (+ SUT e Caddy) | 512 MiB pro alvo; 1 GiB o conjunto | 1 |
  | Mastodon (web + sidekiq + postgres + redis) | 3 GiB | 2 |
  | Pixelfed (web + worker + postgres + redis) | 2 GiB | 2 |
  | Misskey (web + postgres + redis) | 2 GiB | 2 |

- **Dependência de infra nomeada**: provisionar a área da
  bancada no obizero é **lumen/tulipa-infra#188**, executado
  pela AGY pelo processo normal daquele repo. As fases que
  sobem contêiner dependem do fechamento dele; esta SPEC, não.
- **Nenhuma imagem `:latest`**: toda imagem é pinada por tag
  fixa (e digest registrado no pacote da rodada).
- **Senhas de teste fora de script**: `.env` local não
  versionado da rodada; versionado é só o `.env.example`, com
  chaves e nenhum valor. Nenhum segredo de produção entra na
  bancada. A higiene do material herdado é o ticket #2.

## Pacote de auditoria e tabela

Cada rodada gera um **pacote de auditoria** — a prova; a
tabela é só o resumo. Formato do pacote (um diretório por
rodada, fora do versionamento, arquivado onde a rodada rodar):

```text
rodada-<run_id>/
  rodada.json      # id, datas, estágio (P/R), test server e SUT
                   # com versão e digest de imagem, configs usadas
  passos.jsonl     # uma linha por passo da coreografia: ação,
                   # sonda, espera, veredito, evidência nomeada
  transcricao/     # HTTP dos dois lados: no P, o inbox cru do
                   # agente; no R, o que os drivers capturarem
  logs/            # log dos contêineres da rodada
  corpus/          # o que foi postado, já normalizado pra comparação
```

A saída resumida vira **uma linha** na tabela permanente em
**`docs/INTEROPERABILIDADE.md`**: data, estágio, test server
(software + versão), SUT (software + versão), um veredito por
passo da coreografia e notas — idiossincrasia nomeada entra
na nota, não some. Rodada nova **acrescenta** linha, nunca
reescreve a anterior: a tabela é o histórico, não o estado
atual. Falha com dono fora daqui vira ticket no repo do
software (defeito do Trama, no lumen/trama; defeito do
instrumento, aqui).

## Inventário do material herdado (ticket #2)

Em 2026-12-20, a higiene do ticket #2 passou o material de
setembro/2026 pelo inventário testado do tulipa-infra#203 e
por varredura própria do repo. Vereditos:

- **Aproveitado como conhecimento** — é aqui que o material
  vale: a topologia Caddy `tls internal` com injeção da CA nos
  clientes (os `Caddyfile` de `harnesses/`); as receitas de
  provisionamento por alvo; o wait trigger com confirmação
  real em vez de `sleep` (já é desenho nesta SPEC); e o
  caderno de defeitos das sessões (`docs/sessions/`: hotfixes
  do Pixelfed, reply do Mastodon via ResolveURLService,
  bypass do Misskey em `registry_item`), com os tickets
  transcritos do Codeberg em `docs/tickets/`.
- **Corrigido e mantido como referência**: os
  `docker-compose.yml` herdados e os scripts de apoio. Toda
  imagem está pinada por versão e digest (nenhum `:latest`,
  nenhuma referência sem tag); todo segredo saiu dos arquivos
  — os valores vivem no `.env` não versionado da rodada, e o
  versionado é só o `.env.example` de cada stack, com as
  chaves e nenhum valor; o `init-dbs.sql` com senhas virou
  `init-dbs.sh` dirigido por ambiente. Uma correção de
  referência: o BookWyrm não publica imagem no Docker Hub (a
  referência herdada estava morta); a imagem oficial é
  `ghcr.io/bookwyrm-social/bookwyrm`, e o compose foi
  corrigido pra ela, pinada.
- **Descartado**: `setup-federation.sh.orig` (duplicado do
  script); `harnesses/pleroma/` (a imagem
  `badgateway/pleroma` não existe mais no Docker Hub, o
  harness era stub e o Pleroma não está no mapa de tickets
  deste instrumento); `init-dbs.sql` (substituído, acima).
- **Estado real do que fica** (testado no #203, não
  presumido): a stack integrada é referência **não
  executável** — depende de artefatos do indieinabox que não
  estão neste repo e sobe tudo de uma vez, contra o desenho
  de um alvo por vez; os harnesses isolados são **stubs** —
  o `test.sh` deles valida a sintaxe do compose e fixtures
  em memória, sem subir contêiner nem criar usuária ou post.
  Nada disso é a bancada: a bancada nasce nos tickets #3–#6,
  do zero, reusando o conhecimento acima.
- **Nota de histórico**: os valores removidos dos arquivos
  seguem no histórico git anterior a esta higiene. São
  senhas de teste de contas descartáveis da bancada (achado
  do #203); qualquer espelho deste repo carrega esse
  histórico inteiro. A decisão sobre isso é da dona do repo
  e está registrada no ticket #2.

## Decisões recusadas

- **Agente validador como único juiz**: ele codifica o nosso
  entendimento da especificação; sem o estágio R, a bancada
  testaria contra a nossa leitura, não contra o fediverso
  real. O objetivo é justamente o contrário.
- **Mastodon como test server padrão**: é o alvo de
  idiossincrasia, não a referência neutra; e é pesado e pouco
  auditável por dentro pra papel de referência.
- **Fixture/mock em memória como bancada**: foi o andaime de
  setembro (harnesses isolados cujo `test.sh` só validava
  sintaxe). O instrumento valida software real, ou não valida.
- **Instância permanente de qualquer software da bancada**:
  superfície de ataque, moderação e atualização sem benefício.
- **VM da Blau ou sandbox dela como host**: sem runtime / sem
  fôlego, respectivamente — decisão de ambiente acima.
- **Obione como host**: avaliação preliminar registrada e
  cancelada (tulipa-infra#187, substituído pelo #188 antes de
  qualquer execução); vale o obizero bare decidido pela Lumen.

## Fora de escopo desta SPEC

- Implementação de qualquer peça (agente, driver, harness,
  runner): tickets #3–#6 e seguintes, reusando esta fundação
  sem redesenhá-la.
- Higiene do material herdado (#2) e suíte de variações (#10)
  além do enquadramento dado aqui.
- Provisionar a área no obizero (tulipa-infra#188, da AGY).
- Lemmy/BookWyrm (#11), condicionais a superfície futura.

## Aceite do #1

- Esta SPEC na documentação permanente do repo, cobrindo
  papéis, os dois estágios, v1, identidades/corpus,
  coreografia padrão fechada, contrato de driver resumido,
  wait trigger, ambiente/rede selada e o formato do pacote de
  auditoria — com as decisões de 2026-12-19 incorporadas.
- README apontando pra esta SPEC como o desenho vigente do
  projeto (o material herdado passa a ser arquivo de
  referência, não o desenho).
