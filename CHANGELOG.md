# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.0.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

### Changed
- A rede selada da bancada renumerada pra
  faixa **global** `45.148.10.0/24` (#86,
  implementação da decisão do #84): a subnet
  muda na definição única do dono (compose do
  GoToSocial) e as knobs a acompanham em
  lockstep — `GTS_TRUSTED_PROXIES` e
  `GTS_HTTP_CLIENT_ALLOW_IPS` no test server,
  `ALLOWED_PRIVATE_ADDRESSES` ×2 no Mastodon
  (inertes com IP global; a guarda passa a ser
  a coerência, afirmada nos preflights e nas
  suítes, com a literal canônica fixada na
  suíte do dono contra a deriva conjunta).
  Com a faixa global, o Pixelfed federa com o
  SUT intocado — sem bypass, sem remendo — e
  o bloqueio do trama#103 se dissolve no
  ambiente da bancada. A documentação viva
  registra a decisão, a razão medida e o
  risco residual (espaço de terceiro, seguro
  só pela rede `internal: true` sem saída).
  Provas: as 19 suítes verdes sem regressão
  (rc conferido suíte a suíte) e mutação
  matando a deriva conjunta pra faixa privada
  e pra outra faixa global nas duas suítes de
  provisionamento — mutação que também
  expôs e corrigiu a guarda pré-existente
  com a literal antiga escapada, invisível à
  varredura da implementação.

### Added
- A coreografia do Lemmy no executor (#132,
  filho C do #126): `E2E_COREOGRAFIA` seleciona
  o roteiro da rodada — `padrao` (a omissão, a
  linha da SPEC-001) ou `grupo`, a trilha de
  grupo do desenho do #10 instanciada pro Lemmy
  (a comunidade como distribuidora), só com
  `E2E_SUT=lemmy`; valor desconhecido ou grupo
  com outro SUT morre `ERR_BANCADA_CONFIG`
  antes de qualquer passo. Na trilha, a alice
  assina a comunidade, o P1 da bia chega pelo
  `Announce`, o voto conta nos `upvotes`, o fio
  de comentários atravessa nos dois sentidos, a
  foto chega, o bloqueio local da bia corta a
  observação dela e a deleção some dos dois
  lados — a régua declarada é **passar em
  todas** (11/0/0), contra a divergência medida
  da linha padrão. O pacote registra a escolha
  (o campo `coreografia` do `rodada.json`) e a
  nota da linha da tabela nomeia a trilha. O P4
  fica fora, nomeado (o driver o recusa por
  item), e o ban de moderação federado fica
  nomeado como superfície futura — o desenho
  completo mora em `docs/lemmy.md`. A prova
  offline mediu e corrigiu quatro fidelidades
  da rede falsa: a comunidade do comentário é a
  do post pai e o item de fora ganha id local
  numérico (stub do Lemmy); a resposta grava a
  referência canônica do alvo e a busca com
  resolução resolve pela referência gravada,
  qualquer a forma (stub do GoToSocial). Provas:
  `tests/runner.sh` 373 verificações, 0 falhas
  (a configuração 23 fecha a trilha em 11/0/0
  sem regressão nas anteriores), as outras 24
  suítes verdes e mutação manual 5/5 nos pontos
  críticos.
- Lemmy no executor: a integração com o
  runner (#131, filho B do #126) —
  `E2E_SUT=lemmy` seleciona o sexto SUT no
  `runner/rodada.sh`: o diretório do harness
  (`E2E_LEMMY_DIRETORIO`), o provisionamento
  chamado (a entrega de confiança ao par
  acontece dentro do provisionamento do
  Lemmy, molde do #106, e a colheita do
  runner é no-op pra este SUT), o wrapper
  `drv-b` do pacote (prefixo `E2E_LEMMY_*`,
  token resolvido do `.env` do harness na
  invocação), as chaves da varredura de
  segredo do pacote (o token da bia e os
  três segredos da instância) e o nome/versão
  do SUT no pacote (padrão: `Lemmy` e a linha
  pinada 0.19.22 lida do harness pela
  `E2E_LEMMY_VERSAO`). O teto do conjunto é
  o da classe pesada, 3072 MiB — a soma dos
  três serviços (1792 MiB / 1,75 CPU) não
  cabe no envelope dos leves. A linha é a
  **padrão, sem dobrar** (decisão da Lumen no
  #126): a adaptação-mãe é o passo 3 — a
  alice assina a comunidade
  `bancada@tested.local` (confirmação
  `PASSO3_SEGUINDO_COMUNIDADE` pelo
  `seguindo` dela), porque é a comunidade
  quem distribui o que a bia posta; o passo 2
  registra o não suportado nomeado **sem**
  armar a cascata da máquina genérica (o
  vínculo nasce no 3); o passo 7 é não
  suportado por declaração, não por cascata;
  e a falha declarada do passo 5 (o post
  avulso de Person não é ingerido) é liberada
  pros passos 8 e 9 — o único dependente dela
  é o 6, que a herda nomeado. A régua
  declarada da rodada viva: 6 passam / 2
  falham (5 e 6, por desenho) / 2 não
  suportados (2 e 7) / 1 a medir (o 9: qual
  identidade o GoToSocial honra no anúncio do
  P3, que sai do ator comunidade); no mundo
  offline dos stubs, o 9 passa pelo corte
  local do bloqueio e o placar é 7/2/2. A
  integração corrigiu o driver do filho A
  num ponto de contrato: o `curtidas`
  resolvia pelo corpus o post **do par**, e a
  SPEC-001 (§ Referências de post) manda o
  post **próprio** nas contagens — a
  resolução nova lê o estado e as listagens
  da comunidade com a autoria da usuária.
  Provas: a suíte do runner verde com 341
  verificações (as configurações novas
  20/21/22 — a linha padrão sobre os stubs,
  o provisionamento real conjunto e os
  tetos — e nenhuma regressão nas 1–19), a
  suíte do driver verde com a verificação
  nova da resolução própria, a suíte do
  harness verde e mutação manual 6/6 nos
  pontos críticos (a forma do passo 2, o alvo
  do passo 3, a liberação do passo 5, o
  veredito do passo 7, a resolução do driver
  e o teto). A rodada viva é despacho
  posterior ao merge, junto da linha da
  coreografia do Lemmy (filho C, #132).
- Lemmy como SUT: harness e driver (#130,
  filho A do #126) — `servidores/lemmy/` com a
  composição da 0.19.22 pinada (backend,
  Postgres via pgautoupgrade e pictrs; pinos
  por versão + digest conferidos no registro),
  rede interna própria selada e tetos somando
  1792 MiB / 1,75 CPU nos três serviços (dentro
  do envelope); provisionamento sem UI: o admin
  nasce do bloco `setup` da config e entra pelo
  login, a comunidade fixa
  `bancada@tested.local` é criada e lida de
  volta, e a bia nasce pelo
  `POST /api/v3/user/register` com o JWT na
  resposta — sem dança de navegador. A guarda
  do R1 do mapa do #126: as duas chaves que
  nascem contra a bancada (`federation_enabled`
  desligada e `registration_mode` em
  RequireApplication) são estado do site, não
  da config — o provisionamento as corrige pelo
  EditSite e as **lê de volta** pelo
  `/api/v3/site`, morrendo nomeado
  (`ERR_PROVISIONAMENTO_FEDERACAO` /
  `ERR_PROVISIONAMENTO_REGISTRO`) fora do
  esperado: ligar sem ler de volta é presumir.
  O driver declara **8 das 13** operações do
  contrato; as 5 sem superfície (seguir Person,
  repostar, seguidoras, seguindo, reposts —
  o Lemmy não modela a usuária como nó social)
  respondem `ERR_DRIVER_NAO_SUPORTADO` nomeado.
  Divergências nomeadas: curtir é voto (o Like
  federado de score 1) e `curtidas` lê
  `counts.upvotes`, nunca o `score` (que é
  up − down); postar exige título, que o driver
  tira da primeira linha do corpo; o P3 leva o
  alt no `alt_text`; o P4 é nomeado por item
  (não há CW com texto, só o `nsfw` booleano);
  bloquear é só local, com corte de observação.
  Provas: as suítes do harness e do driver
  verdes, as 22 suítes pré-existentes sem
  regressão e mutação manual 2/2 nos pontos
  críticos (a leitura de volta da federação e
  os upvotes × score). A integração com o
  runner é o filho B (#131); a coreografia do
  Lemmy, o filho C (#132); a rodada viva,
  despacho posterior ao merge.
- Misskey no executor: a integração com o
  runner (#113, filho B do #9) —
  `E2E_SUT=misskey` seleciona o quinto SUT no
  `runner/rodada.sh`, nos cinco pontos que a
  seleção troca: o diretório do harness
  (`E2E_MISSKEY_DIRETORIO`), o provisionamento
  chamado (com a âncora `E2E_MISSKEY_DRIVER` e
  a CA do GoToSocial como extra do bundle; a
  entrega de confiança ao par acontece dentro
  do provisionamento do Misskey, molde do
  #106, e a colheita do runner é no-op pra
  este SUT), o wrapper `drv-b` do pacote
  (prefixo `E2E_MISSKEY_*`, token resolvido do
  `.env` do harness na invocação), as chaves
  da varredura de segredo do pacote (o token
  da bia, o token da raiz, a senha do Postgres
  e o `setupPassword`) e o nome/versão do SUT
  no pacote e na tabela (padrão: `Misskey` e a
  linha pinada 2026.12.0 lida do harness pela
  `E2E_MISSKEY_VERSAO`). O teto do conjunto
  desta configuração é o da classe pesada,
  3072 MiB — a soma dos três serviços do
  produto (2816 MiB / 1,75 CPU) não cabe no
  envelope dos leves, e a pré-checagem o
  afirma como dado (a fronteira de
  teto + reserva é verificação nomeada da
  suíte). A régua declarada da rodada é o
  placar cheio (11/0/0): o driver declara as
  13 operações, nenhum passo nasce «não
  suportado». Provas: a suíte do runner verde
  com 284 verificações (as configurações
  novas 17/18/19 — sem provisionamento, o
  provisionamento real conjunto e os tetos —
  e nenhuma regressão nas 1–16), as outras 21
  suítes verdes e mutação manual 5/6 nos
  pontos críticos (o mutante sobrevivente é o
  da âncora do driver, com a leitura
  registrada no commit da ph7). A integração
  também corrigiu um defeito do stub do filho
  A que a certificação dele não exercia: a
  conta criada pelo `admin/accounts/create`
  só existia no mundo da instância, e o
  lookup do GoToSocial procura a conta remota
  no mundo compartilhado — o passo 3 da
  rodada conjunta morria `ERR_DRIVER_ALVO`; o
  stub agora registra a conta também na rede
  compartilhada, na forma canônica dela. A
  rodada viva GtS × Misskey é pendência
  pós-merge, em veículo próprio.
- Misskey como SUT: harness e driver (#112,
  filho A do #9) — `servidores/misskey/` com a
  composição da 2026.12.0 (web Node processo
  único, Postgres 18, Redis 7; pinos por versão
  + digest conferidos no registro), CA da
  bancada no processo web via
  `NODE_EXTRA_CA_CERTS`, rede interna própria
  selada e tetos somando 2816 MiB / 1,75 CPU
  nos três serviços (3008 MiB com Caddy e
  sonda, dentro do envelope pesado);
  provisionamento determinístico com o bypass
  oficial do wizard (`setupPassword` +
  `admin/accounts/create`, que devolve o token
  nativo), a bia pela mesma porta afirmada
  aberta pelo `/api/i` e a guarda do R1 do
  mapa: a federação nasce DESLIGADA no produto
  (o default `none` da tabela `meta`), o
  provisionamento liga com `admin/update-meta`,
  lê de volta com `admin/meta` e morre nomeado
  (`ERR_PROVISIONAMENTO_FEDERACAO`) fora de
  `all`; no contexto conjunto, a colheita da
  raiz precede a afirmação pela resolução da
  alice (o molde do #106). O driver declara as
  13 operações do contrato — as 13 com
  superfície real nesta API POST JSON uniforme
  (token no corpo, campo `i`): curtir é a
  reação ❤️ (`notes/reactions/create`) e
  `curtidas` é a soma do mapa `reactions`; o
  CW é o campo nativo `cw` do `notes/create`;
  a mídia sobe por `drive/files/create` com o
  alt no `comment` do arquivo; a resolução
  remota é o `users/show` com `host`, com o
  `FAILED_TO_RESOLVE_REMOTE_USER` nomeado.
  Provas: certificação verde nas 3 combinações
  (9/9 passos em cada), suítes do driver e do
  provisionamento verdes, as outras 19 suítes
  sem regressão e mutação manual 7/7 nos
  pontos críticos. A integração com o runner é
  o filho B (#113); a rodada viva, despacho
  posterior ao merge.
- Pixelfed selecionável no runner (#83, filho B
  do #8): `E2E_SUT=pixelfed` no
  `runner/rodada.sh`, no molde dos filhos B do
  archelon (#50) e do Mastodon (#69) — a
  coreografia padrão roda GoToSocial × Pixelfed
  compondo `servidores/pixelfed/` +
  `drivers/pixelfed/` + o corpus canônico, e o
  pacote nomeia o SUT pelos padrões do runner
  (Pixelfed, a linha pinada 0.15.2). O placar
  que a declaração do driver promete é o
  veredito honesto da configuração, nomeado na
  suíte: o `postar` fora da declaração (a
  divergência nº 1 do mapa do #8) faz os passos
  0–3 passarem, o passo 4 ser "não suportado"
  nomeado e os passos 5–9 herdarem o veredito
  como dependentes — **5 passam / 0 falham / 6
  não suportados**, rodada sem falhas. Os tetos
  da classe pesada (3072 MiB) entram no
  orçamento do runner na forma por SUT do #69,
  e a varredura do pacote cobre o token e os
  segredos da instância (o `APP_KEY` e as senhas
  do MySQL). Nenhum bypass da barreira da rede
  selada: a integração roda sobre os stubs e a
  rodada viva segue esperando a decisão do
  #84. Provas: suíte do runner com 204
  verificações verdes (as configurações 13–15
  novas, sem regressão nas 1–12), as demais 18
  suítes verdes e mutação manual 4/4 nos pontos
  críticos.
- Pixelfed como SUT: harness e driver (#82,
  filho A do #8), no molde dos filhos A do
  archelon e do Mastodon — `servidores/pixelfed/`
  com a composição oficial da 0.15.2 (app
  FrankenPHP, horizon, scheduler, MySQL 9, Redis
  8; pinos por versão + digest conferidos no
  registro, sem build em runtime), CA da bancada
  nos três processos PHP e tetos da classe pesada
  somando 3072 MiB / 1,90 CPU;
  provisionamento determinístico com segredos
  gerados no host, migrações afirmadas pelo
  `migrate:status`, one-offs oficiais
  (`instance:actor`, `passport:keys`,
  `passport:client`), conta pelo `user:create`
  com a bia afirmada aberta e token pela dança do
  authorization code (Laravel/Passport). O driver
  declara **12 das 13** operações do contrato:
  `postar` fica fora da declaração, com
  `ERR_DRIVER_NAO_SUPORTADO` nomeado — o produto
  recusa post de topo sem mídia com 403 (a
  divergência nº 1 do mapa do #8, julgada no
  #82); a publicação é o `responder` (reply em
  texto pleno, mídia assíncrona com a espera
  `PIXELFED_MIDIA`, CW com `sensitive=true`).
  Nenhum bypass da barreira da rede selada: a
  rodada viva espera a decisão do #84, e a
  integração com o runner é o filho B (#83).
  Provas offline: certificação de contrato nas 3
  combinações, suíte do driver e suíte do
  provisionamento verdes, mutação 6/6 nos pontos
  críticos, sem regressão nas demais suítes.
- Linha da rodada completa do Misskey na
  tabela de interoperabilidade (#124, no molde
  dos #47/#66/#79/#110), gravada dos dados do
  pacote de auditoria arquivado no #9 (asset
  68, SHA-256 conferido, varredura de segredos
  limpa): 6ª tentativa do tulipa-infra#524,
  **RODADA: SEM FALHAS** — GoToSocial 0.22.6 ×
  Misskey 2026.12.0, 11 passam / 0 falham / 0
  não suportados, 3m12s; o registro das seis
  tentativas (a escalada #116 → #118 → #120 →
  flake de rede sem defeito → #122 → placar
  cheio) entrou no `docs/misskey.md` no mesmo
  ciclo. Sem código.
- Linha da rodada completa do Pixelfed na
  tabela de interoperabilidade (#110, no molde
  dos #47/#66/#79), gravada dos dados do pacote
  de auditoria arquivado no #8 (asset 56,
  SHA-256 conferido, varredura de segredos
  limpa): 11ª tentativa do tulipa-infra#475,
  **RODADA: SEM FALHAS** — GoToSocial 0.22.6 ×
  Pixelfed 0.15.2, 5 passam / 0 falham / 6 não
  suportados (o passo 4 nomeado: `postar` não
  declarada — o post de topo sem mídia não tem
  superfície no produto; os passos 5–9
  dependentes), 5m57s; o registro das onze
  tentativas (a escalada #89 → #91 → #93 → #95
  → #97 → #99 → #101 → #103/#106 → #108 →
  placar na régua) entrou no `docs/pixelfed.md`
  no mesmo ciclo. Sem código.
- Linha da rodada completa do Mastodon na
  tabela de interoperabilidade (#79, no molde
  dos #47/#66), gravada dos dados do pacote de
  auditoria arquivado no #7 (asset 47, SHA-256
  conferido, varredura de segredos limpa): 4ª
  tentativa do tulipa-infra#461, **RODADA: SEM
  FALHAS** — GoToSocial 0.22.6 × Mastodon
  5.0.4, 11 passam / 0 falham / 0 não
  suportados, 3m50s; o registro das quatro
  tentativas (a escalada #73 → #75 → #77 →
  placar cheio) entrou no `docs/mastodon.md`
  no mesmo ciclo. Sem código.
- Mastodon selecionável no runner (#69, filho B
  do #7): `E2E_SUT=mastodon` no
  `runner/rodada.sh`, no molde do archelon (#50)
  — a coreografia padrão roda GoToSocial ×
  Mastodon compondo `servidores/mastodon/` +
  `drivers/mastodon/` + o corpus canônico, e o
  pacote nomeia o SUT pelos padrões do runner
  (Mastodon e a linha pinada do harness). Os
  tetos da decisão do #70 entram no orçamento
  que o runner afirma pra esta configuração: o
  teto do conjunto é padrão por SUT — 3072 MiB
  pro Mastodon (a soma dos cinco serviços, 2944
  MiB / 2,00 CPU, cabe nele e não no envelope de
  1024 MiB dos SUTs leves, que seguem no deles)
  — e a suíte do runner o afirma como dado, com
  as sondas dos dois lados das duas fronteiras
  (teto + 1 GiB de reserva) e a janela de boot
  de 600s do provisionamento. A suíte ganha as
  configurações do Mastodon (drivers reais sobre
  os stubs com a coreografia inteira verde —
  11/0/0, como o archelon — e o provisionamento
  real conjunto, com a varredura do pacote
  cobrindo o token e os segredos da instância):
  156 verificações, sem regressão nas
  existentes, e a tabela de
  interoperabilidade NÃO muda — a linha do
  Mastodon nasce da rodada viva, pendência
  separada pós-merge (veículo tulipa-infra
  próprio).
- Mastodon como SUT da bancada (#68, filho A do
  #7; a decisão de limites é o #70): harness em
  `servidores/mastodon/` e driver em
  `drivers/mastodon/`, na interface única do
  contrato do #4, com as 13 operações sobre a
  superfície real medida no mapa do #7. O pino é
  PARÂMETRO, não fork: a versão e os digests das
  imagens interpolam do .env (par corrente
  5.0.4; o par 4.7.10 da stack final documentado
  no env.example, pro mesmo harness rodar as
  duas). Os tetos da decisão entram como dado
  afirmado: os cinco serviços da composição
  oficial (web, streaming, sidekiq, db e redis —
  os dois últimos em rede interna própria) somam
  2944 MiB / 2,00 CPU, dentro do teto da rodada
  (~3 GiB / 2 CPU). Provisionamento
  determinístico: segredos por one-off antes do
  boot, db:prepare one-off, CA sob espera
  nomeada, a bia criada pelo tootctl nascendo
  aberta AFIRMADA (ERR_PROVISIONAMENTO_TRANCADA,
  a lição do #62), token pela dança app +
  authorization code com recuperação por
  reset-password e a senha nunca persistida.
  Driver com as divergências nomeadas do mapa:
  resolução remota pela busca com resolve=true
  (o lookup não resolve), mídia assíncrona de
  verdade (202/`url: null`, espera nomeada
  MASTODON_MIDIA sobre `GET /api/v1/media/<id>`)
  e `recebeu?` pela timeline home. Stub da API
  com a semântica medida, certificação de
  contrato nas 3 combinações, suítes diretas do
  driver e do provisionamento e a guarda de
  digests do #39 estendida à forma interpolada
  do pino. A integração com o runner é o filho
  B (#69); a rodada viva vem depois dele.
- Linha da rodada completa do archelon na
  tabela de interoperabilidade (#66, no molde
  do #47), gravada dos dados do pacote de
  auditoria arquivado no #19 (asset 42,
  SHA-256 conferido, varredura de segredos
  limpa): 5ª tentativa do tulipa-infra#406,
  **RODADA: SEM FALHAS** — GoToSocial 0.22.6 ×
  archelon 26.12.9, 11 passam / 0 falham / 0
  não suportados, a primeira rodada de placar
  cheio da bancada; o registro da 5ª tentativa
  entrou no `docs/archelon.md` no mesmo ciclo.
  Sem código.
- Investigação aprofundada no GoToSocial
  (#59, decisão da Lumen de aprofundar antes de
  decidir sobre o par pinado): o mecanismo que
  o #57 não nomeou está identificado na fonte
  oficial da 0.22.6 — a alice nasce
  `locked=true` pelo default por desenho do
  modelo de conta do GtS (a criação pela CLI
  não define o campo e o default do banco é
  `true`), o provisionamento da bancada nunca
  a desbloqueia, e o worker `CreateFollowReq`
  estaciona todo Follow de conta locked como
  follow request pendente, sem relação, sem
  `Accept` e sem erro. Não era um no-op: é
  aprovação manual esperando uma aprovação que
  a coreografia nunca dá. Classificação com
  dono: comportamento por desenho do GtS,
  induzido por condição do provisionamento da
  bancada (dono = instrumento); experimento de
  confirmação ao vivo e cardápio de decisões
  registrados no #59 e no `docs/archelon.md`.
  Sem código.
- Registro da 3ª tentativa da rodada viva do
  archelon (#57, investigação sobre o pacote da
  tentativa, arquivado no e2e#19): com os dois
  provisionamentos verdes e a correção do #55
  provada ao vivo, o Follow da bia foi entregue
  e aceito pelo GoToSocial (202, processamento
  registrado no log dele) — e a relação nunca se
  materializou (sem `Accept`, sem erro, sem
  rastro posterior), num no-op silencioso do
  processamento de Follow do GoToSocial 0.22.6
  pinado. O veredito honesto do passo 2 fica
  falha com a causa medida no test server,
  registrado no `docs/archelon.md`; nenhuma
  correção de código decorre do achado — nem do
  instrumento (a confirmação lê a superfície
  canônica), nem do SUT (o Follow é bem-formado
  na fonte da release pinada 26.12.9).
- Primeira linha da tabela de
  interoperabilidade (#47, entrega do e2e#6): a
  rodada inaugural `trama-gts-inaugural-1`
  (2026-12-24, Trama `63f0293` × GoToSocial
  0.22.6) registrada na
  `docs/INTEROPERABILIDADE.md` a partir do
  pacote de auditoria arquivado no e2e#6 —
  3 passam (passos 0, 1 e 10), 0 falham,
  8 não suportados (passos 2–9; causa raiz:
  operação seguir não declarada pelo lado b).

### Fixed
- Correção pós-rodada viva do Lemmy (#141, da
  tentativa 4 — o 405 morreu, a configuração e
  a resolução atravessaram, e as duas linhas
  abortaram na afirmação da federação): o
  Lemmy buscou `https://probe.local/users/alice`
  e o GoToSocial respondeu **HTTP 401** —
  `AuthenticateFederatedRequest: http request
  wasn't signed or http signature was
  invalid`. O diagnóstico dos pacotes: a
  requisição morreu em 2,1 ms e o GtS **nunca
  buscou a chave pública** no Lemmy — o fetch
  chegou sem assinatura verificável. A fonte
  decidiu o desfecho 1 (há caminho assinado
  suportado): na crate pinada
  `activitypub_federation 0.5.12`, o fetcher
  assina os fetches de resolução **se e
  somente se** a config carrega o ator de
  assinatura, e o Lemmy 0.19.22 o liga **na
  partida**, com o ator do site, quando
  `LocalSite.federation_signed_fetch` é true.
  A chave **nasce false** (migração
  `apub-signed-fetch`) e **não tem setter de
  API nem de config** nesta versão — o
  EditSite nem tem o campo. A correção: o
  provisionamento ganhou o passo da
  **terceira chave do R1** — lê a chave pelo
  `/api/v3/site`; fora de true, grava true no
  estado persistido do site pelo psql da
  própria composição, **reinicia o backend**
  (a config de federação é montada na
  partida) e **relê de volta**, morrendo
  `ERR_PROVISIONAMENTO_FEDERACAO` nomeada
  fora de true; já true, nada se grava nem
  se reinicia (a idempotência). A distinção
  registrada: a vedação a SQL do harness é
  sobre **recuperação** de conta/token; aqui
  a escrita aciona o interruptor que o
  produto modela, documenta e consome. Os
  stubs reproduzem a superfície medida (o
  `site_json` para de fixar a chave ligada —
  a presunção embutida; o canal da virada e
  a leitura da partida modelados; o portão
  da resolução reproduz a tentativa 4
  offline) e as suítes pinam os dois
  sentidos, incluindo o caso da gravação
  que não cola. Provas: as 25 suítes verdes
  e a mutação manual 3/3 mortos (registro no
  cabeçalho de `tests/provisionar-lemmy.sh`).
- Correção pós-rodada viva do Lemmy (#139, da
  tentativa 3 — o fix do EditSite atravessou e
  as duas linhas abortaram um passo depois, no
  `resolve_object`): a afirmação da federação
  chamava `POST /api/v3/resolve_object` e o
  Lemmy 0.19.22 respondeu **HTTP 405** — na
  tabela de rotas da tag (`src/api_routes_http.rs`)
  o recurso é registrado **só como GET**, com o
  `ResolveObject {q}` lido da query; POST sobre
  recurso só-GET é 405 no actix, a assinatura
  medida ao vivo. A presunção (POST porque a
  chamada carrega corpo) morava em **três
  cópias**: a afirmação no provisionamento e
  duas no driver (`resolve_ref` e
  `sonda_recebeu_ref`). A correção: as três
  viram `GET /api/v3/resolve_object?q=` com o
  `q` codificado via `@uri`, o padrão dos
  drivers da casa. O stub do Lemmy reproduz a
  superfície medida — handler GET do
  `resolve_object` lendo o `q` da query e a
  **camada geral de 405 ao método errado em
  caminho modelado** (corpo vazio, a forma do
  actix) — e as suítes pinam a superfície nos
  dois sentidos. **Varredura de método**
  completa (harness + driver contra a tabela
  de rotas da tag; 21 chamadas): o
  `resolve_object` era a única instância. A
  lição registrada no desenho: a varredura do
  #136 julgou esta chamada **pelo corpo**
  contra a struct — e a presunção de método
  nunca foi confrontada com a tabela de rotas;
  corpo confere-se contra a struct, **método
  confere-se contra a tabela de rotas**.
  Provas: as suítes do Lemmy verdes com as
  guardas novas (provisionamento 36/0, driver
  33/0), a regressão completa das 25 suítes
  verde e a mutação manual 3/3 mortos
  (registro no cabeçalho de
  `tests/provisionar-lemmy.sh`).
- Correção pós-rodada viva do Lemmy (#136, da
  tentativa 1 — as duas linhas abortaram no
  provisionamento, antes do passo 0): o Lemmy
  subia e concluía o boot, mas a correção das
  duas chaves do R1 morria com HTTP 400
  `missing field \`name\`` — o provisionamento
  chamava `POST /api/v3/site` com o corpo
  parcial de duas chaves, e o POST desta rota é
  o **CreateSite** (a tabela de rotas da tag
  0.19.22): a desserialização exige o objeto
  completo, a começar pelo `name` obrigatório —
  e, com `name`, a criação cairia em
  `site_already_exists`, porque o site nasce do
  bloco `setup` da config. O defeito era de
  método e de corpo. A correção: o
  provisionamento projeta os **44 campos** da
  struct EditSite a partir do `GET
  /api/v3/site` corrente (os campos do site, do
  `local_site`, do `local_site_rate_limit` e o
  `discussion_languages`; os que a leitura não
  expõe na forma do formulário —
  `allowed_instances`, `blocked_instances`,
  `blocked_urls`, `taglines` — presentes como
  `null`, que no formulário é "sem mudança"),
  aplica `federation_enabled=true` e
  `registration_mode="Open"` por cima e chama o
  **PUT** com o JWT do admin; as leituras de
  volta que afirmam as chaves seguem
  inalteradas. O stub do Lemmy reproduz a
  superfície medida (o POST sem `name` recusa
  com o corpo exato do 400 medido; com `name`,
  `site_already_exists`; o PUT é o EditSite e
  grava o corpo) e a suíte afirma o objeto
  completo — o stub aceitava o payload parcial
  como EditSite: era a presunção do desenho do
  filho A no lugar da superfície medida, a
  classe conhecida desta bancada. Varredura da
  mesma classe no harness do Lemmy (login,
  CreateCommunity, register, resolve_object e
  as chamadas do driver): a chamada do site era
  a única instância. Provas: a suíte do
  provisionamento verde com a guarda nova nos
  dois sentidos, a regressão completa das 25
  suítes verde (o runner com 373 verificações e
  0 falhas) e mutação 3/3 nos pontos (a chamada
  de volta ao POST parcial, um campo fora da
  projeção, o stub sem a recusa).
- Correção pós-rodada viva do Misskey (#122, da
  tentativa 5 — a rodada RODOU, 10/1/0): a
  federação de conteúdo inteira verde ao vivo,
  com as correções dos #116, #118 e #120
  exercitadas na mesma corrida; o passo 9
  morreu na pré-condição — o upload da foto
  (`/api/drive/files/create`) devolveu HTTP
  500 com `EACCES: permission denied, copyfile
  … -> '/misskey/files/…'` no
  `InternalStorageService.saveFromPath`: o
  volume nomeado `arquivos`, montado em
  `/misskey/files`, nasce do daemon como
  root:root, e o processo do `web` é o
  não-root da imagem pinada (uid 991, o `USER
  misskey` do Dockerfile da tag), sem passo de
  entrypoint como root que acerte o volume —
  o P3 nem pôde ser postado; o passo mediu a
  permissão, não o bloqueio. A correção é a
  forma que a bancada já usa pra esta classe
  (o one-off `prepara` do archelon, ticket
  #49): um serviço fora do `up` (profile
  próprio), com a imagem utilitária pinada da
  bancada, que acerta o DONO do volume pro uid
  do processo (`chown 991:991
  /misskey/files`), rodado pelo
  provisionamento via `compose run` antes de
  a composição subir, com morte
  `ERR_PROVISIONAMENTO` nomeada se falhar —
  só o dono se acerta; o modo e os demais
  caminhos ficam intocados. A suíte de
  provisionamento estende a guarda da classe
  da leitura (#120) pra gravação: todo caminho
  montado sem `:ro` no serviço do produto é
  afirmado com a preparação correspondente
  declarada no compose (mesmo volume, mesmo
  destino, `chown` pro uid do processo, fora
  do `up` por profile) e com a corrida do
  preparo registrada antes do `up` da
  composição — declaração sem corrida, ou
  corrida sem declaração, nasce vermelha.
  Provas: a suíte do provisionamento verde na
  íntegra, o runner com 284 verificações e 0
  falhas, as 22 suítes verdes sem regressão e
  mutação manual 2/2 (o `prepara` removido do
  compose — a corrida sem declaração — e a
  corrida removida do provisionamento — a
  declaração sem corrida —, cada um de volta
  à falha única nomeada). A varredura da
  mesma classe: o `arquivos` do Misskey era o
  único volume nomeado gravável de processo
  de produto não-root sem preparo declarado e
  sem prova viva — negativa fundamentada no
  laudo do ticket. A tentativa 6 da rodada
  viva é pendência pós-merge, no mesmo
  veículo.
- Correção pós-rodada viva do Misskey (#120, da
  tentativa 3 — a rodada abortou no
  provisionamento, outra camada abaixo das
  tentativas 1 e 2): a montante inteira verde
  (preflight/env do #116, `db` e `redis`
  Healthy com o volume no ponto novo do #118),
  mas o `web` do Misskey morreu na migration
  com `EACCES` ao abrir
  `/misskey/.config/default.yml` — o
  provisionador gerava o arquivo com modo 600
  do dono do host, montado `:ro` em
  `/misskey/.config`, e o processo não-root do
  contêiner, de outro dono, não lia; a porta
  3000 nunca abriu e o boot morreu no timeout
  (`ERR_ESPERA_MISSKEY_BOOT`). A régua vira
  função de quem lê: o `default.yml` nasce
  **644** pela régua do `garante_modo`
  (montado em contêiner, legível por outro
  dono; não carrega segredo que o próprio
  contêiner não receba) e o diretório
  `.config`, que é a própria montagem, fica
  pinado em **755**; o `.config/docker.env`,
  que o compose lê no host via `env_file` (não
  é montagem), **segue 600** — a assimetria é
  o desenho. A suíte de provisionamento
  afirma a classe ao fim da corrida feliz,
  lendo os três modos. Provas: a suíte do
  provisionamento verde na íntegra, as 22
  suítes verdes sem regressão e mutação
  manual 2/2 (o `default.yml` revertido pra
  600 morre na falha única nomeada; o
  `docker.env` afrouxado pra 644 morre no
  sentido contrário). A varredura da mesma
  classe nos outros cinco harnesses: todo
  600 é `.env` do host, nenhum montado; os
  artefatos gerados que são montados nascem
  644/755 — o `default.yml` era a única
  instância da classe na bancada inteira
  (negativa fundamentada no laudo do ticket).
  A tentativa 4 da rodada viva é pendência
  pós-merge, no mesmo veículo.
- Correção pós-rodada viva do Misskey (#118, da
  tentativa 2 — a rodada abortou no
  provisionamento, uma camada abaixo da
  tentativa 1): o compose do harness montava o
  volume do banco em
  `/var/lib/postgresql/data`, o ponto antigo —
  nas imagens Postgres 18+ o ponto de montagem
  dos dados mudou pra `/var/lib/postgresql` (o
  `PGDATA` vive sob
  `/var/lib/postgresql/<major>/data`) e o
  entrypoint da 18 aborta antes de inicializar
  o banco; o serviço `db` saiu com código 1 com
  todo o provisionamento a montante verde. O
  volume passa a montar em
  `/var/lib/postgresql` e a suíte de
  provisionamento ganha a guarda da classe:
  major pinada e ponto de montagem lidos da
  mesma fonte (o compose) e afirmados coerentes
  — um bump de major sem o ajuste
  correspondente nasce vermelho. Provas: a
  suíte do provisionamento verde, o runner com
  284 verificações e 0 falhas, as 22 suítes
  verdes sem regressão e mutação manual 2/2 (o
  ponto revertido morre na falha única nomeada;
  a major trocada sem ajuste morre nomeada pela
  guarda). A varredura da mesma classe nos
  outros harnesses: o Mastodon (Postgres 14)
  está coerente com o ponto antigo; os demais
  não usam Postgres — negativa fundamentada no
  laudo do ticket. A tentativa 3 da rodada viva
  é pendência pós-merge, no mesmo veículo.
- Correção pós-rodada viva do Misskey (#116, da
  tentativa 1 — a rodada abortou no
  provisionamento, antes do passo 0): o
  preflight do provisionamento rodava
  `compose config -q` ANTES da etapa que gera
  o `.config/docker.env`, e o compose declara
  esse arquivo como `env_file` — o compose
  real resolve o env_file na validação e
  aborta "env file not found" com o compose
  válido; o Misskey não subiu nenhum contêiner
  (o GoToSocial provisionou verde). A correção
  é a ordem: a validação do compose vira o
  passo 2b do provisionamento, depois da
  geração do env, ainda nomeada
  `ERR_PROVISIONAMENTO` e ainda antes de
  qualquer contêiner — e a regra geral fica
  registrada no desenho: preflight que depende
  de artefato gerado roda depois da geração
  desse artefato. O stub do docker se alinha
  à superfície medida (o caso `config` resolve
  os `env_file` declarados e aborta como o
  binário real — sucesso seco era a presunção
  que escondia o defeito) e a suíte afirma a
  ordem no fonte. Provas: a suíte do
  provisionamento verde, o runner com 284
  verificações e 0 falhas (a configuração 18
  verde), as 22 suítes verdes sem regressão e
  mutação manual 1/2 (a ordem revertida morre;
  o stub seco sobrevive, com a leitura
  registrada no commit da ph7). A varredura
  da mesma classe nos outros harnesses: só o
  compose do Misskey declara `env_file` —
  negativa fundamentada no laudo do ticket. A
  tentativa 2 da rodada viva é pendência
  pós-merge, no mesmo veículo.
- Correção pós-rodada viva do Pixelfed (#108, da
  tentativa 10 — a primeira com a federação verde
  ao vivo): o diagnóstico `app:federation`
  devolveu `"healthy": true`, 5 checks ok, e a
  busca do ator assinada respondeu HTTP 200 (a
  correção do #106 ao vivo), mas a rodada abortou
  no PARSER do harness: a afirmação de federação
  entregava o stdout inteiro do `compose run` ao
  `jq`, e o entrypoint da imagem (serversideup/php,
  `AUTORUN_ENABLED=true`) imprime o banner e as
  etapas de inicialização (Runtime, storage:link,
  config:clear, migrate, optimize) ANTES do objeto
  JSON — o `jq` morria no texto pré-JSON e a morte
  saía `ERR_PROVISIONAMENTO_FEDERACAO` com o
  status 'ausente', o diagnóstico verde impresso
  logo acima. A correção é o extrator: o objeto é
  o último bloco da saída iniciado por uma linha
  `{`, validado pelo `jq` contra a forma do
  diagnóstico (o check nomeado em `.results`);
  sem objeto válido, a mesma morte nomeada, com a
  saída inteira impressa — extrair nunca é
  tolerar. A forma recusada está registrada no
  ticket e em `docs/pixelfed.md`: suprimir o
  ruído na origem (entrypoint trocado é
  superfície não medida; desligar só o AUTORUN
  deixa o banner e a saída mista). O stub do
  docker se alinha à saída real medida (ruído +
  objeto, nos mundos feliz e de falha — servir o
  JSON puro era a presunção que escondia o
  defeito), com os mundos sem JSON válido
  (SEM_JSON=1/2) morrendo nomeados. Provas: a
  suíte do provisionamento (48 verificações), as
  19 suítes verdes sem regressão, `cargo test`
  verde e mutação manual 5/5.
- Correção pós-rodada viva do Pixelfed (#106, da
  discriminação do #103 capturada na tentativa 9
  pelo pacote parcial do #104 — a tentativa 8
  provou a correção do #101 item a item e morreu
  na busca do ator, 401 nas duas formas): pra
  verificar a assinatura do Pixelfed, o GtS
  desreferencia a chave pública em
  `tested.local/i/actor` e a verificação TLS
  morre — `certificate signed by unknown
  authority`, com `ECDSA verification failure`
  contra a candidata `Caddy Local Authority -
  2026 ECC Root`, que é a raiz do PRÓPRIO harness
  do GtS (mesmo nome de emissor, outra chave). A
  causa é de ordem na fiação conjunta: a
  confiança do GtS no certificado do SUT é a
  colheita do runner (anexar a raiz do SUT à loja
  do daemon, reiniciar, esperar o boot), que só
  roda DEPOIS do provisionamento — e a afirmação
  de federação do #101 roda DENTRO dele,
  exercitando a direção GtS→Pixelfed antes da
  entrega (archelon e Mastodon nunca pagaram o
  elo: neles a direção só era exercida na
  coreografia, depois da colheita). A correção é
  a colheita análoga no ponto do consumo: no
  contexto conjunto, antes de afirmar, o
  provisionamento do Pixelfed deriva o par da
  posição canônica da CA extra (o arquivo de
  confiança do daemon em
  `<harness do par>/.bancada/ca-raiz.crt` — fora
  da forma, `ERR_PROVISIONAMENTO_CONFIANCA`),
  anexa a própria raiz se ela ainda não consta
  (a guarda de presença do runner), reinicia o
  daemon pelo compose dele e espera o boot
  conjunto pela sonda dele
  (`GTS_REINICIO_CONJUNTO`). O runner não muda:
  a colheita dele vira no-op pro Pixelfed.
  Nenhuma verificação TLS é relaxada em lado
  nenhum. Provas: a suíte do provisionamento
  com a CA extra na forma medida e os mundos do
  par mudo e da forma não canônica (46
  verificações), as 19 suítes verdes sem
  regressão (a configuração 14 do runner segue
  com o restart conjunto como o segundo restart
  do GtS) e mutação manual 5/5.
- O abort do provisionamento não gerava pacote
  (#104, da investigação do #103): o runner
  morria nomeado pelo trap de saída só com a
  derrubada, e os logs dos contêineres dos dois
  lados — onde mora a causa de uma recusa da
  contraparte — morriam com o `down -v` (foi
  assim que a tentativa 8 da rodada do
  Pixelfed perdeu a linha de erro da
  autenticação federada no log do GtS). Agora
  o trap é o `encerra`: antes de derrubar, e só
  quando o fechamento não foi tentado, a
  colheita do abort monta o **pacote parcial**
  no mesmo formato e lugar dos pacotes normais
  — logs dos dois lados colhidos uma única
  vez, passos sem veredito como "não
  executado" com a evidência do erro que
  abortou, corpus renderizado, `rodada.json`
  com a marca da abortada, o erro nomeado e a
  contagem de não executados, e a mesma
  varredura de segredos do fechamento (ofensor
  removido e registrado, nunca o valor). A
  colheita nunca mascara o erro original: o
  abort segue com o erro e o código de saída
  dele mesmo com a colheita quebrada. A tabela
  não ganha linha de rodada abortada.
  Provas: a suíte do runner com a configuração
  16 (três rodadas: abort limpo, colheita
  quebrada, log vazado), 235 verificações
  verdes sem regressão e mutação manual 5/5.
- Correção pós-rodada viva do Pixelfed (#101, da
  tentativa 7 do tulipa-infra#475 — o
  provisionamento fechou, a coreografia rodou,
  placar 3/8/0 de novo, a falha uma camada
  abaixo): com a correção do #99, a resolução
  caiu pro fallback medido — mas
  `GET /api/v2/search?resolve=true` respondeu
  **HTTP 200 com a lista vazia**, e **nenhuma**
  requisição WebFinger ou ActivityPub vinda do
  Pixelfed chegou ao GoToSocial. A medição
  (registrada no ticket, por pacote + fonte da
  tag + framework) discriminou a causa: a
  resolução da busca é **síncrona** e o fetch
  morreu no **handshake TLS** — com
  `verify=true`, o Guzzle pinado (8.3.0) não
  fixa `CURLOPT_CAINFO`, a imagem não define
  `curl.cainfo`/`openssl.cafile`, e a âncora do
  processo PHP dependia só do `SSL_CERT_FILE`,
  o canal do ambiente que nenhum consumidor
  PHP/Guzzle tinha exercido nesta bancada (a
  busca engole a exceção e devolve a lista
  vazia — o silêncio é o modo de falha; a
  impressão digital temporal das 3 tentativas
  do `retry()` no log mediu 1,739s, os 1.500ms
  de esperas entre elas). A correção entrega a
  CA conjunta ao PHP também pelo **ini da
  bancada** (`php-bancada.ini` com
  `curl.cainfo`/`openssl.cafile` pro mesmo
  bundle, montado no conf.d dos três processos
  PHP, mantido o `SSL_CERT_FILE`) e o
  provisionamento ganha a **afirmação nomeada
  da federação de saída**: no contexto conjunto,
  o diagnóstico oficial do produto
  (`app:federation --remote=@alice@probe.local
  --only=remote --json`) é afirmado pelo check
  `WebFinger acct:alice@probe.local` com status
  `ok` no JSON; fora dessa forma, a saída do
  diagnóstico é impressa e a morte é
  `ERR_PROVISIONAMENTO_FEDERACAO` — o pacote
  passa a carregar o erro medido. O stub do
  docker serve a forma medida do diagnóstico e
  a deriva dela (o check em fail, o comando
  saindo 1). Provas: a suíte de provisionamento
  do Pixelfed verde com as guardas novas (a
  afirmação pinada na chamada exata e posterior
  à conta, o ini pinado no compose e no arquivo,
  a morte nomeada na deriva, a afirmação
  desligada fora do conjunto), as 19 suítes
  verdes sem regressão e mutação manual 6/6
  nos pontos críticos.
- Correção pós-rodada viva do Pixelfed (#99, da
  tentativa 6 do tulipa-infra#475 — a primeira
  em que o provisionamento FECHOU e a
  coreografia rodou, placar 3/8/0): os passos
  0, 1 e 10 passaram e o passo 2 (a bia segue
  a alice) falhou na **resolução de handle** —
  o driver chamava `accounts/lookup` esperando
  **HTTP 404** pra conta desconhecida antes de
  cair pro fallback `/api/v2/search?resolve=true`,
  mas o Pixelfed 0.15.2 respondeu **HTTP 400**
  com `{"error":"Record not found"}` e o
  driver abortou antes de tentar a resolução;
  os passos 3–9 caíram por dependência. A
  medição (a fonte da tag v0.15.2,
  `accountLookupById`) provou a forma: o
  handler é busca pura no banco local, sem
  WebFinger, e **todos os ramos de "não achou"
  do método devolvem esse 400 com esse corpo**
  (local inexistente, remoto desconhecido,
  perfil suspenso, handle malformado); os 404
  do método pressupõem o perfil EXISTENTE
  (entidade vazia, domínio banido) e a
  validação do `acct` é 422. A correção: o
  driver trata **código + corpo** (400 com
  `.error == "Record not found"`) como
  desconhecida e cai pra busca; qualquer outro
  código/corpo segue o erro nomeado — aceitar
  qualquer 400 seria largo demais, e o 404
  presumido saiu. A varredura da classe
  conferiu os demais pontos: os outros 404 do
  próprio driver do Pixelfed são reais na
  fonte (statuses da conta, status por id,
  delete) e os drivers do Mastodon/archelon
  presumem um 404 provado ao vivo — só o
  lookup do Pixelfed diverge, porque o
  produto diverge. O stub foi alinhado à
  forma medida, com o knob da deriva
  (`E2E_PIXELFED_STUB_LOOKUP_400_DERIVA=1`)
  servindo um 400 de outro corpo pra guarda:
  400 genérico morre `ERR_DRIVER_ESTADO` sem
  fallback e sem marcar conhecida. O registro
  está em `docs/pixelfed.md` (o bullet do
  `seguir`). Provas: a suíte do driver verde
  com 43 verificações, as 19 suítes verdes
  sem regressão, vermelho da ph4 com 19
  falhas nomeadas da raiz única (a resolução
  morrendo no 400, a falha exata da rodada) e
  mutação manual 5/5 mortos sobre a
  presunção, a largura, o corpo, o stub e a
  deriva. A tentativa 7 da rodada viva é
  pendência separada pós-merge.
- Correção pós-rodada viva do Pixelfed (#97, da
  tentativa 5 do tulipa-infra#475 — abortada no
  provisionamento, placar 0/0/0): as correções
  do #89, #91, #93 e #95 seguraram (boot em
  115s, migrações completas, one-offs não
  interativos, conta da bia criada, login da
  dança OK, formulário de aprovação localizado
  e submetido com `_token`) e a rodada morreu
  na resposta da **aprovação OAuth**: o POST
  devolveu **HTTP 200 em vez do 302 esperado**
  com o `code` no `Location`, e a dança
  encerrou sem access token. A medição (a
  fonte da tag v0.15.2; o pacote de auditoria
  da tentativa não estava anexado ao veículo —
  registrado no ticket) provou a causa: o
  approve do Pixelfed **não é o do Passport** —
  é o controlador próprio do produto
  (`OobAuthorizationController`), e pro
  `redirect_uri` OOB (a URN
  `urn:ietf:wg:oauth:2.0:oob` que a própria
  dança registra no app e pede no authorize)
  ele responde **200 com o código em JSON no
  corpo** (`{code, state}`), sem redirect; o
  302 com o código no `Location` é a forma do
  Passport padrão, que esse controlador
  sobrescreve. O 200 da tentativa era o ramo
  de sucesso: **o código chegou, no corpo da
  resposta — e a dança o descartava**
  (`-o /dev/null`) porque presumia a outra
  forma. A correção: o `submete_formulario`
  aprende a capturar o corpo da resposta e o
  passo da aprovação espera a forma medida —
  200 com o `code` extraído do corpo JSON;
  outro status ou código ausente é
  `ERR_PROVISIONAMENTO_OAUTH` nomeado.
  **Alternativa recusada, nomeada:** aceitar
  as duas formas "por tolerância" — o ramo
  OOB é o único alcançável do controlador real
  pra dança que fixa a URN, e tolerar a outra
  forma é tolerar deriva de superfície em
  silêncio. O stub foi alinhado à superfície
  medida (aprovar OOB → 200 JSON `{code,
  state}`), com o knob da deriva
  (`E2E_PIXELFED_STUB_APROVA_REDIRECT=1`) pra
  guarda: aprovação respondendo 302 faz o
  provisionamento morrer nomeado. O registro
  está em `docs/pixelfed.md` ("A aprovação OOB
  responde 200 com o código em JSON"). Provas:
  a suíte de provisionamento verde com 39
  verificações, as 19 suítes verdes sem
  regressão, vermelho da ph4 com 5 falhas
  nomeadas (a corrida feliz morrendo com "a
  aprovação devolveu HTTP 200 (esperado 302)",
  a falha exata da rodada) e mutação manual
  5/5 mortos sobre a espera, a extração, o
  modelo do stub e a captura do corpo.
- Correção pós-rodada viva do Pixelfed (#95, da
  tentativa 4 do tulipa-infra#475 — abortada no
  provisionamento, placar 0/0/0): o banco do
  #89, a sonda do #91 e os one-offs do #93
  seguraram (boot em 107s, migrações completas,
  conta da bia criada, GtS verde) e a rodada
  morreu na **dança OAuth** — o
  provisionamento procurava o formulário de
  login pela correspondência literal do action
  relativo, mas o template da tag v0.15.2
  renderiza `route('login')` como **URL
  absoluta** (`https://tested.local/login`):
  sem casar o formulário, o `_token` nunca era
  colhido e o login nunca acontecia. A
  medição (os templates da tag e o Passport
  v13.10.0 do `composer.lock` dela) mediu a
  superfície inteira e achou a segunda camada
  antes de ela custar uma tentativa: a página
  de consentimento é a view **própria** do
  produto (`auth/oauth/authorize`, pelo
  `Passport::authorizationView` dela), com o
  formulário de **negar PRIMEIRO** e o de
  **aprovar SEGUNDO** — os dois com o mesmo
  action absoluto — e um terceiro formulário,
  o de logout; o discriminador medido entre
  aprovar e negar é o `_method=DELETE`, que só
  o de negar carrega. A correção aplica o
  princípio do #75 inteiro: a dança **identifica
  cada formulário pelo caminho final do action
  renderizado** (casa absoluto e relativo),
  **extrai o action como a página o entregou e
  posta nele** (relativo resolvido contra a
  base da instância; action de outro host é
  morte nomeada) e **seleciona o aprovar como
  o formulário sem `_method`**. O stub foi
  alinhado à superfície medida (actions
  absolutos, negar primeiro, os campos medidos
  `_token`/`state`/`client_id`/`auth_token` —
  sem os `redirect_uri`/`response_type`/`scope`
  que ele modelava a mais — e o formulário de
  logout presente), e a suíte guarda a fonte do
  provisionamento contra o casamento literal de
  action presumido. O registro está em
  `docs/pixelfed.md` ("A dança casa o formulário
  como a página o entrega"). Provas: a suíte de
  provisionamento verde com 38 verificações, as
  19 suítes verdes sem regressão, vermelho da
  ph4 com 5 falhas nomeadas (a corrida feliz
  morrendo no formulário de login, como na
  rodada) e mutação manual 5/5 mortos sobre o
  casamento, a seleção, a resolução e o modelo
  do stub.
- Correção pós-rodada viva do Pixelfed (#93, da
  tentativa 3 do tulipa-infra#475 — abortada no
  provisionamento, placar 0/0/0): o banco do #89
  e a sonda do #91 seguraram (boot confirmado
  em 118s, migrações completas, GtS
  provisionado, `instance:actor` e
  `passport:keys` concluídos) e a rodada
  morreu no one-off seguinte —
  `passport:client --personal --name
  bancada-e2e` **travou num prompt interativo**
  (*"Which user provider should this client use
  to retrieve users? [users]"*) esperando
  entrada até a interrupção, aos 900s. A
  medição na fonte do **Laravel Passport
  v13.10.0** (a versão que o `composer.lock`
  da tag v0.15.2 fixa) achou a causa: no
  caminho `--personal`, o provider é
  `option('provider') ?: choice(...)` — sem a
  flag, o comando pergunta; o nome só é
  perguntado sem `--name`, que o harness já
  passava. A correção: a chamada ganha
  **`--provider=users` explícito** (o único
  provider do `config/auth.php` da tag), e o
  `oneoff()` ganha a **guarda estrutural
  anti-prompt** — `compose run -T` (sem
  pseudo-TTY), stdin em `/dev/null` (EOF
  imediato: pergunta sem entrada morre com
  `MissingInputException`) e `--no-interaction`
  em toda chamada artisan — pra prompt futuro
  falhar rápido e nomeado, nunca pendurar a
  rodada. Alternativa recusada com a razão
  medida: `--no-interaction` sozinho como
  correção — ele devolve o *padrão* da pergunta
  (`config('auth.guards.api.provider')`), que
  na tag vale `users` por coincidência de
  configuração, não por declaração da chamada;
  ele entra só como cinto, nunca como
  substituto da flag. A varredura da classe
  leu todos os one-offs na fonte:
  `migrate:status` é relatório, `instance:actor`
  não pergunta, `passport:keys` erra rápido por
  desenho e o `user:create` só pergunta no ramo
  sem as quatro opções que o harness passa — o
  `passport:client` era o único com pergunta de
  pé. O stub modela o comando real (sem a flag
  e sem o cinto, imprime a pergunta e morre em
  segundos com o stdin em EOF) e a suíte pina
  os argumentos, o TTY ausente e o cinto
  inteiro na fonte do `oneoff()`. O registro
  está em `docs/pixelfed.md` ("Os one-offs não
  perguntam"). Provas: a suíte de
  provisionamento verde com 36 verificações,
  vermelho da ph4 com 8 falhas nomeadas (a
  corrida feliz morrendo no prompt, como na
  rodada) e mutação manual 6/6 mortos sobre a
  flag, o cinto (as três peças) e o modelo do
  stub.
- Correção pós-rodada viva do Pixelfed (#91, da
  tentativa 2 do tulipa-infra#475 — abortada no
  provisionamento, placar 0/0/0): o banco do #89
  segurou (migrações verdes, FrankenPHP de pé) e
  a rodada morreu na sonda de boot — o harness
  esperava `GET /up` como superfície de saúde e
  a 0.15.2 responde **404**, com o app vivo
  (`GET /api/v1/instance` 200 no mesmo
  instante). A medição na fonte da tag achou a
  causa: o `bootstrap/app.php` declara
  `health: '/up'`, mas registra as rotas por um
  callback `using:` próprio, e no framework
  travado no `composer.lock` da tag
  (laravel/framework v13.38.0) o `withRouting()`
  só registra a rota de saúde quando `using` é
  null — **a rota `/up` não existe na 0.15.2**,
  declaração morta no próprio produto, e o
  compose oficial aponta o `HEALTHCHECK_PATH`
  pra ela (o healthcheck oficial nasce
  quebrado contra a própria tag). A correção: a
  superfície de boot vira
  **`GET /api/v1/instance`** — a pública da API
  (`routes/api.php:138`,
  `ApiV1Controller@instance`), o molde do GtS e
  do Mastodon, medida ao vivo na tentativa, e
  que na primeira resposta consulta o banco e
  grava no cache — na `sonda_boot()` do
  `provisionar.sh` e no `HEALTHCHECK_PATH` do
  compose, com a coerência dos dois afirmada na
  suíte de provisionamento; o stub serve a
  superfície medida inteira (`/up` 404,
  `/api/service/health-check` 200,
  `/api/v1/instance` 200). Alternativa recusada
  com a razão medida: `/api/service/health-check`
  (a rota de saúde dedicada do produto) como
  sonda de boot — o controller devolve uma
  constante sem tocar banco nem cache: prova
  que o Laravel roteia, não que o app serve os
  dados. A idiossincrasia fica registrada em
  `docs/pixelfed.md` ("A superfície de saúde").
  Provas: as 19 suítes verdes sem regressão
  (runner incluído), vermelho da ph4 com 7
  falhas nomeadas (a corrida feliz morrendo na
  espera do boot como na rodada) e mutação
  manual 5/5 mortos sobre a sonda, o
  healthcheck, a guarda de coerência e a
  superfície do stub.
- Correção pós-rodada viva do Pixelfed (#89, da
  tentativa 1 do tulipa-infra#475 — abortada no
  provisionamento, placar 0/0/0): a migration
  `create_pulse_tables` do Laravel Pulse que a
  0.15.2 publica define o `key_hash` das três
  tabelas `pulse_*` como generated column com
  `unhex(md5(`key`))`, e o banco pinado no
  harness era o `mysql:9` do compose oficial —
  cuja tag flutuante resolve pra 9.7.4, e o
  MySQL **9.6.0 removeu `MD5()`/`SHA1()` do
  binário do servidor** (movidos pro componente
  `component_classic_hashing`, que não remedeia
  generated column: função carregável não é
  permitida na expressão, e o servidor responde
  o erro **3763**). O AUTORUN morria na
  migration e o `/up` nunca subia. **O compose
  oficial da 0.15.2 quebra com o próprio banco
  que ele pina** — achado sobre o Pixelfed,
  registrado como idiossincrasia do SUT em
  `docs/pixelfed.md` ("O banco"): o suporte
  documentado pelo produto é "MySQL 8+ ou
  MariaDB 11+", o CI obrigatório roda só com
  SQLite e o CI de matriz de bancos é
  experimental e sem bloqueio. A correção é só
  o pino: **`mysql:8.4`** (a linha LTS, digest
  conferido no registro) no compose, no
  `env.example` e na guarda literal do
  `provisionar.sh` — `MD5()` nativo e permitido
  em generated column, a migration roda como o
  produto a entrega. Alternativa recusada com a
  razão medida: MariaDB 11/12 (troca o
  fornecedor do banco do compose oficial, e o
  strict mode padrão dele é superfície do SUT).
  Provas: as 19 suítes verdes sem regressão
  (runner com 204 verificações) e mutação
  manual 4/4 mortos sobre o pino e a guarda
  dele (tag de volta ao 9, digest velho no
  compose, guarda velha no provisionamento,
  digest velho no env.example).
- Correção pós-rodada viva do Mastodon (#77, da
  tentativa 3 do tulipa-infra#461 — abortada no
  provisionamento, placar 0/0/0): com as
  correções do #73 e do #75 ao vivo, a dança
  OAuth concluiu inteira e o provisionamento
  morreu na espera seguinte, `MASTODON_ATOR`,
  com a sonda vazia pelos 120s inteiros. A
  investigação (pacote da tentativa + fonte
  oficial da v5.0.4) mediu a causa: **a postura
  de federação da 5.0** — o PR #40283 criou o
  valor `actors` pra `AUTHORIZED_FETCH` e ele
  é o padrão da linha: o documento do ator só é
  servido a busca **assinada**, e a sonda da
  bancada, que não é servidor federado e não
  tem chave, recebia **401** a cada sondagem —
  que a sonda capturava sem nunca imprimir: a
  espera expirou sem causa legível (o defeito
  irmão). A correção, em três partes: o harness
  declara a knob do produto,
  `AUTHORIZED_FETCH=none` no web e no sidekiq,
  com **preflight de coerência** no
  provisionamento (compose fora de `none` morre
  `ERR_PROVISIONAMENTO_REDE` antes de qualquer
  contêiner, no molde da subnet × allowlist); as
  sondas do bloco de verificações (WebFinger,
  ator, outbox) **imprimem o observado** —
  código HTTP e trecho do corpo, e a evidência
  no sucesso — pra espera que expira nomear a
  última resposta real, nunca `(vazia)`; e o
  stub da API reproduz a superfície medida (a
  postura sai do compose do harness, entregue
  pelo stub do docker; sem knob, o padrão é o
  medido, `actors`), com a suíte provando a
  corrida em **drift** de postura morrendo na
  espera do ator com o 401 nomeado. A federação
  entre os servidores segue assinada dos dois
  lados, com ou sem a knob. A tentativa 4 da
  rodada viva é pendência separada, pós-merge.
- Correção pós-rodada viva do Mastodon (#75, da
  tentativa 2 do tulipa-infra#461 — abortada no
  provisionamento, placar 0/0/0): com a correção
  do #73 ao vivo, o sign_in passou e a dança
  morreu no POST de aprovação com o mesmo HTTP
  422. A investigação (pacote da tentativa +
  fonte oficial da v5.0.4, do Devise e do
  Doorkeeper 5.9.10) mediu a causa: **a sessão
  descartada** — a sessão do Mastodon é
  `cookie_store` (a sessão inteira viaja no
  `_mastodon_session`) e o Devise reseta o token
  CSRF bruto na autenticação
  (`clean_up_csrf_token_on_authentication`), de
  modo que o `authenticity_token` da página de
  consentimento mora na sessão que a resposta
  dela devolve por `Set-Cookie` — e a busca da
  página de consentimento não guardava esse
  cookie (a da página de login guardava: a
  assimetria explica o sign_in verde e a
  aprovação 422). A correção: a busca da página
  de consentimento guarda o cookie da resposta
  (`-b` E `-c`) e os dois POSTs de formulário da
  dança submetem o formulário **como a página o
  entregou** — extração com escopo de
  formulário, todos os campos ocultos na ordem
  (na aprovação, os sete do formulário real,
  incluindo `state`, `code_challenge` e
  `code_challenge_method`, que a submissão
  reconstruída omitia; e o token do formulário
  de aprovar, não o da negação — a página real
  tem dois formulários com tokens por
  formulário, `per_form_csrf_tokens`). O stub
  da API modela as três camadas (reset de CSRF
  no login com época nova na página seguinte, a
  época viajando no valor do cookie, tokens por
  formulário) e as guardas novas provam a dança
  antiga morta; mutação manual no ponto da
  correção: 4/4 mortos. A tentativa 3 da rodada
  viva é pendência separada pós-merge.
- Correção pós-rodada viva do Mastodon (#73, da
  tentativa 1 do tulipa-infra#461 — abortada no
  provisionamento, placar 0/0/0): a dança OAuth
  morreu no sign_in com HTTP 422. A investigação
  (pacote da tentativa + fonte oficial da
  v5.0.4) mediu a causa: **não era a senha** — a
  captura do tootctl confere com a fonte
  (`New password: <SecureRandom.hex>`), e a
  senha nunca chegou a ser verificada. O
  Mastodon é Rails com `protect_from_forgery
  with: :exception` na aplicação inteira, e a
  dança presumida (herdada do molde do
  GoToSocial, que é Go e não tem CSRF de
  formulário) POSTava email+senha direto, sem o
  `authenticity_token` da sessão — rejeição de
  CSRF em 422 antes do Devise. A dança passa a
  buscar a página de login na mesma sessão e a
  submeter o token colhido dela, e a aprovação
  submete o token colhido da página de
  consentimento (a mesma classe, um passo
  depois); token que não se colhe é
  `ERR_PROVISIONAMENTO_OAUTH` nomeado, nunca
  POST sem ele, e a mensagem do sign_in perde a
  presunção de que a senha foi recusada. O stub
  reproduz a superfície medida (páginas com o
  token amarrado à sessão; POST sem ele morre
  em 422 antes da senha), com guardas na suíte
  pros dois pontos e mutação manual 3/3 mortos
  no ponto da correção.
- Correção pós-rodada viva do archelon (#64, da
  4ª tentativa do tulipa-infra#406 — a primeira
  com a coreografia inteira, 10 passam / 1
  falha): o passo 9 (`postar P3`) morreu com
  `ERR_ESPERA_ARCHELON_MIDIA` porque o driver
  presumia a mídia v2 assíncrona do Mastodon
  (upload 202 com `url: null`, prontidão sondada
  no `GET /api/v2/media/<id>`) — e na 26.12.9 o
  processamento é **síncrono** (o `POST
  /api/v2/media` responde 200 com a mídia
  pronta, `url` preenchida na resposta, como a
  fonte e os testes de contrato do autor
  provam) e **não existe** `GET
  /api/v2/media/{id}`: a espera sondou por 120s
  uma rota inexistente, com a mídia pronta
  desde o upload e o log do archelon sem um
  erro sequer. A prontidão passa a ser lida da
  resposta do upload (`id` + `url` não nula;
  sem ela, `ERR_DRIVER_ESTADO` nomeado, sem
  postar), a espera `ARCHELON_MIDIA` e a sonda
  saem do driver, e o stub reproduz a forma
  medida (POST 200 com `url`; GET na v2 404;
  leitura só na v1; knob
  `E2E_ARCHELON_STUB_MIDIA_SEM_URL=1` pro
  upload sem URL pronta), com pinos diretos da
  forma e pino no nível da chamada (nenhum GET
  de mídia sai do driver). A prosa do autor
  (README e design chamam a v2 de "async",
  contra o código dele) fica registrada no
  `docs/archelon.md` como a origem da
  presunção. A prova viva é o redespacho do
  tulipa-infra#406 pós-merge.
- Correção do provisionamento do GoToSocial
  (#62, da investigação do #59 e da decisão da
  Lumen): a alice nasce `locked` por desenho do
  GtS 0.22.6 (o create via admin não preenche o
  campo e o default do modelo é `true`) e o
  provisionamento nunca a destravava — todo
  Follow pra ela estacionava como FollowRequest
  em silêncio, que foi o bloqueio medido na 3ª
  tentativa da rodada viva do archelon. A seção
  de perfil do provisionamento agora destrava a
  alice pelo `update_credentials` com
  `locked=false` e afirma o resultado pelo
  `verify_credentials` antes de declarar o test
  server pronto: destrave que não pegou é
  `ERR_PROVISIONAMENTO_DESTRAVE`. Os stubs
  modelam o default medido (conta nasce
  `locked=true`; registro sem o campo vale
  `true`; o knob `E2E_GTS_STUB_SEM_DESTRAVE=1`
  simula o destrave que não pega) e a suíte do
  provisionamento afirma o destrave. A varredura
  do mesmo default nos harnesses do archelon e
  do Trama deu negativa com evidência de fonte
  (registrada no #62): só o GtS nasce trancado.
  A prova viva é o redespacho do
  tulipa-infra#406 pós-merge.
- Correção pós-rodada viva do archelon (#55, da
  2ª tentativa do tulipa-infra#406): com os dois
  provisionamentos verdes, o passo 2 (`seguir`)
  morreu porque o driver presumia que o
  `accounts/lookup` resolve handle remoto — ele
  não resolve (fato medido na rodada e provado
  na fonte do archelon 26.12.9: o lookup só
  enxerga conta já conhecida; quem resolve por
  WebFinger é a busca com `resolve=true`). O
  `conta_id_de` do driver — o único ponto de
  resolução de conta por handle, por onde passam
  `seguir`, `bloquear` e a resolução do par —
  agora tenta o lookup e, no 404, resolve pela
  busca (`/api/v2/search?type=accounts&
  resolve=true`), casando a conta pelo handle
  completo. O stub do archelon simula o medido:
  separa quem *existe* no mundo de quem cada
  instância *conhece* — lookup de remota
  desconhecida é 404 sem resolução, e a busca
  com `resolve=true` é quem resolve e marca
  conhecida; a suíte do driver ganhou os mundos
  frescos da remota desconhecida (seguir, curtir
  por corpus, bloquear) e os pinos diretos da
  semântica da busca. O `docs/archelon.md`
  registra o fato medido onde a presunção estava
  escrita.
- Correção pós-rodada viva do archelon (#53, do
  laudo do tulipa-infra#406): o provisionamento
  do archelon baixou o tarball da release pinada
  com o sha conferido e morreu logo após extrair.
  (1) O tarball oficial empacota tudo num
  subdiretório de topo
  `archelon-<versão>-linux-amd64/` e a extração
  presumia o binário na raiz: agora extrai com
  `--strip-components=1` e a checagem do binário
  segue nomeada (`ERR_PROVISIONAMENTO_PINO`); as
  fixtures das suítes (provisionamento e runner)
  reproduzem o layout real — a fixture plana
  escondia o defeito. (2) O temporário do
  download só era removido no caminho feliz:
  a limpeza virou estrutural, um trap de saída
  unificado (`limpa_temporarios`) pros dois
  temporários do script, e a suíte prova que
  aborto na checagem do binário ou no sha
  divergente não deixa órfão.
- Correções pós-rodada inaugural na main `29887a7`
  (#45, do laudo do tulipa-infra#378): a primeira
  rodada com os dois provisionamentos verdes e a
  coreografia executada fechou 2 passam/9 falham por
  três defeitos do runner. (1) O `provisiona()`
  reinicia o GoToSocial depois de anexar a CA do
  Trama ao bundle e voltava no `Started`, **sem
  esperar o boot**: o passo 1 batia no daemon ainda
  subindo (`HTTP 503`) e os passos 2–9 caíam como
  dependentes. Agora a espera nomeada
  `GTS_REINICIO_CONJUNTO` (sonda
  `GET /api/v1/instance` pelo wrapper da sonda)
  segura o provisionamento até o daemon responder;
  boot não confirmado é
  `ERR_BANCADA_PROVISIONAMENTO`. (2) Os logs do
  pacote eram coletados no fechamento, **depois**
  da derrubada do passo 10 — contêiner removido não
  tem log, e `gotosocial.log`/`trama.log` saíram com
  0 bytes; a coleta virou `coleta_logs`, chamada
  pelo passo 10 **antes** de derrubar. (3) A causa
  da falha de driver se perdia: a ação roda em
  subshell e a variável de último erro não persistia
  no pai — o `passos.jsonl` e a tabela registravam
  `ação saiu 2: ` sem causa; o `ultimo_erro` agora
  lê a causa do arquivo `transcricao/.<lado>.err`,
  pela linha nomeada `ERR_*` (ou a última
  significativa), nunca pela primeira cega. As
  guardas: os stubs ganham a raiz de CA distinta por
  harness (com a mesma raiz de mentira, o append e o
  restart conjunto nunca aconteciam offline — o
  caminho era invisível), a janela de boot
  `E2E_STUB_BOOT_FALHA_ATE` (a API responde 503 em
  tudo pós-restart até as sondas de `instance`
  confirmarem), o registro `seq logs projeto=` pra
  ordem coleta×derrubada e a configuração da causa
  nomeada com ruído de compose antes do erro.
- Correção pós-rodada inaugural na main `58b4632`
  (#43, do laudo do tulipa-infra#378): o
  provisionamento do Trama buscava as superfícies
  ActivityPub do SUT (`/ap/actor` e `/ap/outbox`)
  **sem** `Accept: application/activity+json` — e o
  Trama faz negociação de conteúdo: sem o cabeçalho,
  responde 307 pra `/` com corpo vazio. A rodada
  morreu na confirmação do ator com tudo o resto
  verde (identidade criada, WebFinger confirmado):
  a espera `TRAMA_ATOR` queimou os 60s contra o
  redirecionamento e a captura do ator voltou vazia
  (`ERR_PROVISIONAMENTO_ATOR`). As buscas AP do
  provisionamento ganham a `sonda_ap` e o cabeçalho
  na captura, no molde dos chamadores que já o
  mandavam (a busca assinada do ator no harness do
  GoToSocial e o `http_publico` do driver); saúde e
  WebFinger ficam fora da classe. A varredura de
  todas as buscas AP dos dois harnesses (scripts e
  drivers) está registrada no ticket. E a guarda é
  mecânica: os stubs de curl registram o `Accept` de
  cada chamada e as suítes o afirmam nas buscas de
  ator dos dois harnesses — e afirmam também que as
  buscas fora da classe **não** o declaram.
- Correções pós-rodada inaugural na main `909c472`
  (#41, do laudo do tulipa-infra#378): a extração da
  raiz da CA no provisionamento do Trama rodava uma
  única vez, sem espera, contra a geração assíncrona
  da PKI local do Caddy (`tls internal`) — a rodada
  morreu `ERR_PROVISIONAMENTO_CA` com o arquivo
  ainda inexistente. A extração vira espera nomeada
  `TRAMA_CA` (função `extrai_ca` sondada pelo
  `esperar` da lib, no molde do `GTS_CA` do harness
  do GoToSocial), com a morte nomeada só depois de
  esgotada a espera; a suíte simula a CA aparecendo
  só na N-ésima tentativa e a CA que nunca aparece.
  E a derrubada estrutural do #39 ganha **ordem**: o
  Trama desce antes do GoToSocial — na ordem
  original, os contêineres do Trama ligados à rede
  externa impediam o dono de removê-la e a rede
  ficava órfã na área; a suíte afirma a ordem das
  invocações de `down`, não só a contagem. A
  correção expôs um defeito latente derivado,
  corrigido no mesmo ciclo: no harness **copiado**
  (o mundo do runner), a raiz da árvore derivada do
  próprio caminho quebrava e a fonte de
  `lib/esperar.sh` falhava em silêncio, tornando
  todas as esperas no-ops — a árvore agora se ancora
  pelo `E2E_TRAMA_DRIVER` (molde do
  `E2E_GTS_DRIVER`) e a ausência dela morre nomeada
  `ERR_PROVISIONAMENTO_ARVORE` no início do script.
- Correções pós-rodada inaugural redespachada (#39,
  do laudo do tulipa-infra#378): o digest do Caddy no
  compose do Trama tinha 66 caracteres hex (o válido
  tem 64) e matava o `TRAMA_SOBE` — corrigido pro
  mesmo digest válido do harness do GoToSocial, e a
  suíte passa a validar o formato de **todo** digest
  pinado nos composes do instrumento. O
  provisionamento do Trama invocava a CLI por um
  caminho presumido (`/app/trama-identity`) que não
  existe na imagem: corrigido pro caminho que o
  `Dockerfile` do commit pinado instala
  (`/usr/local/bin/trama-identity`), com a varredura
  dos demais caminhos registrada no ticket e a
  conferência guardada numa fixture do layout real
  (`tests/fixtures/layout-trama.txt`) contra a qual a
  suíte confere caminhos, diretórios e porta. E a
  derrubada do runner vira estrutural: uma função
  única de `down -v` dos dois projetos, chamada pelo
  passo 10 no caminho normal e por um **trap de
  saída** armado quando a subida começa — falha de
  provisionamento (ou de passo, ou sinal) não deixa
  mais o lado que subiu de pé na área, preservando o
  pacote e o código de saída original.
- Correções pós-preparação da rodada inaugural (#37,
  do laudo do tulipa-infra#378): o `env.example` do
  harness do Trama traz o pino preenchido
  (`E2E_TRAMA_COMMIT` com o HEAD da main do
  `lumen/trama`; `E2E_TRAMA_REPO` com o caminho
  canônico do checkout irmão na área da bancada — o
  código consome caminho, não URL) e a suíte quebra se
  o pino voltar a ficar vazio. A rede da bancada ganha
  nome canônico único, `bancada-gotosocial_bancada`:
  o compose do Trama declarava um nome que nunca
  existiu ao vivo, e os preflights dos dois
  provisionamentos passam a conferir o nome (o
  GoToSocial, o próprio `name:`; o Trama, o nome
  externo que declara) com morte
  `ERR_PROVISIONAMENTO_REDE` antes do up — o
  provisionamento solo do GoToSocial não muda. O
  wrapper HTTP do Trama sobe à paridade funcional com
  o do GoToSocial (profile da sonda, `-T --no-deps`,
  montagens de identidade de caminho da raiz, do tmp e
  do estado — criados pelo script com o modo
  conferido, na régua do #24 — e o TLS pelo bundle da
  fiação conjunta); de quebra, o `garante_modo` do
  Trama, que ignorava diretórios em silêncio, passa a
  valer pra arquivo e diretório. E o pacote de
  auditoria do runner não carrega mais segredo: os
  wrappers `bin/drv-*` resolvem o token na invocação,
  lendo o `.env` do harness (fora do pacote), e o
  fechamento varre o pacote inteiro pelos valores de
  tokens e senhas da rodada, morrendo
  `ERR_PACOTE_SEGREDO` antes da linha da tabela se
  qualquer um aparecer — provado com tokens canário e
  vazamento plantado. A prova viva é o redespacho do
  tulipa-infra#378.

### Added
- SUT Trama (#6, PR1): driver do Trama no contrato do
  #4 (`drivers/trama/`) declarando 9 das 13 operações —
  publicar/responder/curtir/repostar/deletar pelo
  Micropub, post do par resolvido pela descoberta
  ActivityPub pública, contagens e replies lidas da
  página canônica (a fragilidade é lumen/trama#105);
  seguir, bloquear, seguidoras e seguindo respondem
  `ERR_DRIVER_NAO_SUPORTADO` nomeado, porque o Trama
  ainda não os tem (lumen/trama#101 e lumen/trama#104).
  Harness em `servidores/trama/` (build do checkout
  irmão pinado por commit — o Trama não publica imagem
  —, rede selada do harness do GoToSocial, Caddy de
  `tested.local`, tetos de 512 MiB/1 CPU) e
  provisionamento determinístico (preflights de pino e
  de rede, CA com a régua de permissões do #24, setup
  via `trama-identity`, token idempotente). A superfície
  real do Trama, as lacunas classificadas com dono
  (lumen/trama#101–#105, incluindo o fetcher anti-SSRF
  que barra a federação na rede selada, #103) e o
  desenho estão em `docs/trama.md`. O executor da
  coreografia e a tabela de interoperabilidade vêm no
  PR2 do #6; a rodada viva é pendência pós-merge via
  AGY (roteiro em `docs/trama.md`).

- Executor da coreografia (#6, PR2): `runner/rodada.sh`
  roda os passos 0–10 da SPEC-001 só pela interface dos
  drivers, com pré-checagens nomeadas
  (`ERR_BANCADA_OCUPADA`, `ERR_BANCADA_SEM_JANELA`),
  wait triggers nomeados, vereditos por passo com
  dependências nomeadas, derrubada incondicional e o
  pacote de auditoria completo; a fiação conjunta das
  CAs dos dois harnesses é dele (o bundle do SUT nasce
  com a CA do test server, e a CA do SUT entra no
  arquivo de confiança do GoToSocial com restart).
  `docs/INTEROPERABILIDADE.md` nasce com o cabeçalho da
  tabela permanente — a primeira linha é da rodada
  viva, pós-merge, via AGY.

### Fixed
- Harness do GoToSocial pós-7ª rodada da prova viva (#33,
  laudo do tulipa-infra#303): os passos 0 a 5 ficaram
  verdes de novo — a busca assinada do #31 aconteceu,
  com o `pubKeyID` da sonda chegando ao daemon — e a
  rodada parou no passo 6 uma camada abaixo: o
  `httpclient` do GoToSocial 0.22.6 **bloqueou a
  desreferência da chave da sonda** por proteção SSRF
  (`dial tcp 172.30.10.3:443: dial within blocked /
  reserved IP range` — `sonda.local` resolve pra dentro
  da rede privada da bancada), respondeu 401 à busca
  assinada e a espera `GTS_ATOR` expirou sem a
  `publicKey` que ele não pôde ir buscar. O compose
  agora declara a exceção escopada da própria versão
  pinada: `GTS_HTTP_CLIENT_ALLOW_IPS` com a sub-rede
  exata da bancada (`http-client.allow-ips`, conferida
  antes dos bloqueios hardcoded; todo o resto da
  proteção segue de pé, Authorized Fetch e verificação
  de assinatura intactos) — a bancada declara a própria
  LAN confiável pro cliente HTTP do daemon. E o
  provisionamento ganhou um **preflight de coerência de
  rede** antes do boot: subnet do `ipam`, `allow-ips` e
  `trusted-proxies` têm que ser o mesmo CIDR, senão
  `ERR_PROVISIONAMENTO_REDE` nomeado, sem subir
  contêiner. Os testes sobre stubs cobrem a fiação e os
  três cenários de divergência (mutação manual 5/5); o
  comportamento do httpclient real é a rodada viva
  pós-merge, pendência nomeada do ticket.
- Harness do GoToSocial pós-6ª rodada da prova viva (#31,
  laudo do tulipa-infra#303): os passos 0 a 5 ficaram
  verdes — a correção do #29 funcionou na ponta (a dança
  OAuth inteira, o perfil fixo e o P1 publicado pelo
  driver) — e a rodada parou no passo 6: a verificação
  do ator lia o documento sem HTTP Signature, e o
  GoToSocial 0.22.6 impõe Authorized Fetch nesse
  endpoint (401 `http request wasn't signed or http
  signature was invalid: (verifier)` por toda a espera
  `GTS_ATOR`, sem `publicKey` à vista; nem o Bearer da
  API muda isso, e não há flag de servidor pra desligar
  a exigência). A `sonda_ator` agora busca **assinada**,
  como um par remoto faria: identidade-sonda própria da
  bancada (par RSA fixo versionado em
  `servidores/gotosocial/sonda/`, documento público
  servido pelo Caddy em `sonda.local`), string
  `(request-target) host date` com `Date` fresco por
  tentativa, preflight nomeado da ferramenta antes do
  boot (`ERR_PROVISIONAMENTO_ASSINATURA`) e a CA da
  bancada na loja do daemon via `SSL_CERT_FILE`, pra
  ele desreferenciar o `keyId`. O stub da API passou a
  simular o Authorized Fetch (401 com o corpo exato sem
  assinatura válida; verificação criptográfica da
  assinatura contra a chave pública versionada), o
  vermelho reproduziu o erro exato da rodada
  (`ERR_PROVISIONAMENTO_VERIFICACAO: ator da alice sem
  publicKey`) e a mutação manual foi 4/4.
- Harness do GoToSocial pós-5ª rodada da prova viva (#29,
  laudo do tulipa-infra#303): os passos 0, 1 e 2 ficaram
  verdes — a correção do #27 funcionou na ponta — e a
  rodada parou no passo 3: o bloco OAuth do
  provisionamento seguia um fluxo que o GoToSocial
  0.22.6 real não tem, em **quatro divergências**
  sondadas ao vivo (a sessão OAuth nasce na abertura do
  `/oauth/authorize`, que responde 303; o login válido
  responde 302, não 200; a página de consentimento não
  tem campo nomeado nenhum; e o POST do consentimento
  responde 302 com o código no `Location`, não 200 com
  o código no corpo). A seção 3 do `provisionar.sh` foi
  reescrita pro fluxo real, com cada passo esperando o
  seu código exato e morte nomeada no passo que
  divergir. O stub da API passou a simular o estado de
  sessão do lado do servidor (authorize fora de ordem
  responde o 500 real do 0.22.6), o vermelho reproduziu
  o erro exato da rodada (`login recusado (HTTP 302)`)
  e a mutação manual foi 4/4.
- Harness do GoToSocial pós-4ª rodada da prova viva (#27,
  laudo do tulipa-infra#303): o passo 1 ficou verde
  inteiro e a rodada parou no passo 2 — a conta criada
  pelo `admin account create` ficou gravada no SQLite e
  **invisível pro daemon em execução**, que não invalida
  o próprio cache em memória (WebFinger e ator em 404
  pelos 120s da espera `GTS_USUARIA`). O provisionamento
  agora **reinicia o serviço depois de qualquer escrita
  administrativa pela CLI** (`docker compose restart
  gotosocial` + espera de boot nomeada `GTS_REINICIO`),
  antes da sonda que depende da escrita; quem já existe
  não recria nem reinicia. A alternativa de criar a
  conta antes do `up` (one-off `compose run`) foi
  recusada com motivo registrado. Os testes sobre stubs
  simulam a causa raiz (o stub do docker registra a
  sequência do compose e suja o cache simulado no
  create; o stub da API responde 404 com o cache sujo) e
  a mutação manual foi 4/4.
- Harness do GoToSocial pós-3ª rodada da prova viva (#24,
  laudo do tulipa-infra#303): o transporte do #22
  funcionou e quem quebrou foi **permissão de arquivo pro
  uid 100 da sonda**, numa classe só — a raiz da CA
  extraída pelo `docker compose cp` preservando o 0600 da
  PKI (curl erro 77, causa raiz do `GTS_BOOT`), o tmp do
  `mktemp -d` em 700 montado na sonda (curl erro 23) e o
  diretório de estado criado pelo daemon como root:root
  ao ser montado antes de existir. O provisionamento
  agora **garante e confere o modo** de todo artefato
  montado (`garante_modo`): CA em 644, `.bancada/` em
  755, tmp em 777, foto do corpus em 644 no lugar, e o
  diretório de estado criado pelo próprio script em 777
  **antes** de o wrapper ser gerado — nunca pelo daemon.
  Sem a garantia, `ERR_PROVISIONAMENTO_PERMISSAO`. Os
  testes sobre stubs exercitam a classe (o stub do
  docker simula o `cp` com 0600 e registra modo/dono de
  cada montagem) e a mutação manual foi 4/4.
- Harness do GoToSocial pós-2ª rodada da prova viva (#22,
  laudo do tulipa-infra#303): a porta publicada do #20
  nunca abriu no host — no Docker Engine 29.2.1 a rede
  `internal: true` não cria gateway nem encaminha
  `ports:` — então **não há mais porta publicada**:
  `ports:` e `E2E_GTS_PORTA` fora do compose, do
  `env.example` e do provisionamento. O transporte do
  host virou um contêiner utilitário efêmero (**sonda**,
  `curlimages/curl:8.24.0` pinado por digest, profile do
  compose) que roda o curl **dentro** da rede selada:
  `probe.local` resolve pelo alias, o TLS é conferido
  pela raiz da CA interna montada de `.bancada/`
  (`--cacert /ca/ca-raiz.crt`), sem `--resolve`, sem
  loopback, sem `-k`; o wrapper gerado pelo
  provisionamento (`.bancada/curl-bancada.sh`) usa
  montagens de identidade de caminho pra `-o`, `-F` e
  cookies valerem dos dois lados. A alternativa de ligar
  o Caddy a uma segunda rede bridge foi recusada (egresso
  estrutural furaria o selo); o passo 0 da coreografia
  passa a ser provado de dentro da rede, pela própria
  sonda. Provas offline: suíte de contrato nas 3
  combinações, provisionamento sobre stubs exercitando o
  caminho novo e mutação manual 5/5.
- Harness do GoToSocial pós-prova viva interrompida (#20,
  laudo do tulipa-infra#303): a porta publicada do Caddy da
  bancada é parametrizada por `E2E_GTS_PORTA` (padrão
  **18443**, a do smoke do tulipa-infra#188 — a 443 do host
  é do Caddy de produção) e a URL efetiva do
  provisionamento deriva dela; o `provisionar.sh` extrai a
  raiz da CA interna do contêiner do Caddy (`docker compose
  cp`) e monta o wrapper de curl com
  `--resolve probe.local:<porta>:127.0.0.1` e `--cacert`,
  injetado também no driver via `E2E_GTS_CURL` — nada de
  `/etc/hosts`, nada de `-k`, extração que falha é
  `ERR_PROVISIONAMENTO_CA`; e o provisionamento resolve
  `drivers/`, `lib/` e `corpus/` da raiz do repo, morrendo
  com `ERR_PROVISIONAMENTO_ARVORE` e instrução clara se a
  árvore vier incompleta (o roteiro da prova viva em
  `docs/gotosocial.md` manda copiar o checkout inteiro;
  `E2E_GTS_DRIVER` explícito segue como alternativa
  documentada). Provas offline: suíte de contrato nas 3
  combinações e provisionamento sobre stubs com porta
  customizada, wrapper exercitado e mutação manual 5/5.

### Added
- Test server GoToSocial da v1 (#5): `servidores/gotosocial/`
  com a imagem pinada por versão e digest (0.22.6) atrás do
  Caddy da bancada na rede selada, tetos de 512 MiB/1 CPU, e
  `provisionar.sh` determinístico e idempotente — a usuária
  padrão alice nasce pela CLI do próprio GoToSocial, o token
  vem do fluxo OAuth scriptado e o post P1 do corpus sai
  publicado, com o passo 1 verificado na subida. Driver
  `gotosocial` (`drivers/gotosocial/driver.sh`) implementando
  o contrato do #4 sobre a API do GoToSocial: suíte de
  contrato verde nas três combinações (falso × gotosocial,
  gotosocial × falso, gotosocial × gotosocial) contra o stub
  da API, testes diretos do vocabulário de erros, mutação
  manual do diff sem escapados e a régua de conteúdo
  compartilhada em `lib/texto.sh`. Desenho em
  `docs/gotosocial.md`; a prova viva no obizero é pendência
  nomeada pós-merge, com roteiro na mesma doc.
- Agente validador do estágio P (#3): ator ActivityPub mínimo e
  estrito em Rust (`agente/`, alice@probe.local) — WebFinger e
  documento de ator com par RSA fixo versionado, inbox que grava
  cru antes de responder com verificação de HTTP Signatures e
  erro nomeado por causa, outbox sob comando (Accept/Follow,
  Like, postar, Announce, Block) e superfície de observação pro
  wait trigger. Corpus P1–P4 versionado em `corpus/`. Suíte
  offline de 68 testes na CI (job Rust na imagem gost-ci-rust);
  o perfil do repo ganha `rust` ao lado de `shell`. Desenho em
  `docs/agente-validador.md`. A sanidade ao vivo contra o
  conhecido-bom é do #5/#6 (desvio nomeado no ticket).
- Adoção da norma GOST v3 (perfil Lilya) (#13): anatomia `.gost/`
  (`profile.toml` como SSOT), `VERSION`, este `CHANGELOG.md`,
  `LICENSE` GPL-3.0, `.editorconfig`, `.cccprc` e a vitrine `site/`.
- CI hermética de forma (#13) em `.github/workflows/ci.yml`,
  arquivo único, sobre a imagem `ghcr.io/lumenpink/gost-ci-shell`,
  rodando no GitHub Actions (decisão de 2026-12-20: checks no
  GitHub, em casa só delivery, molde do mocambo#99; o workflow da
  forja foi removido): sintaxe `bash -n` de todos os scripts do
  repo e formatação `shfmt` da árvore própria do instrumento (o
  material herdado em `harnesses/` fica fora do portão de
  formatação por decisão da higiene do #2), com a auditoria
  `cccp check --strict` em modo relatório (a GOSPLAN-009 exige o
  workflow na forja; a tensão está registrada no ticket #13,
  precedente do mocambo#99). A CI é a esteira de forma do repo;
  as rodadas reais de federação rodam no obizero bare, fora da
  CI.
- SPEC-001 (#1): protocolo E2E de federação ActivityPub — fundação
  do instrumento, em `docs/spec/SPEC-001-protocolo-e2e-federacao.md`.
- Contrato de driver (#4): a seção «Contrato de driver» da
  SPEC-001 com a interface única de ações e observações (13
  operações + a meta-operação `capacidades`), referências de
  post nas duas formas (corpus_id e referência canônica),
  vocabulário fechado de erros `ERR_DRIVER_*` e as precisões
  de `recebeu?`/`sumiu?`; o wait trigger em `lib/esperar.sh`
  (polling com timeout nomeado `ERR_ESPERA_<NOME>`, `sleep`
  só como intervalo); a suíte de contrato em
  `drivers/contrato/suite.sh` como aceite mecânico de driver
  novo; o driver falso em `drivers/falso/` como
  implementação de referência (rede por arquivos: entrega
  por follow, tombstone, corte por bloqueio); o corpus
  versionado P1–P4 em `corpus/`; e os testes do instrumento
  em `tests/` (auto-teste falso × falso, wait trigger e
  conteúdo do driver falso).
- Importação inicial: harnesses de federação herdados, tickets
  transcritos do Codeberg e sessões de setembro/2026 em `docs/`.

### Changed
- Higiene do material herdado (#2): toda imagem de `harnesses/`
  pinada por versão e digest (nenhum `:latest`, nenhuma
  referência sem tag); a referência do BookWyrm, morta no Docker
  Hub, corrigida pra imagem oficial no GHCR. Inventário do
  material registrado na SPEC-001.

### Removed
- Segredos literais de `harnesses/` (#2): senhas, chaves e
  tokens de teste saíram dos arquivos versionados e vivem no
  `.env` não versionado de cada stack (versionados só os
  `.env.example`, com as chaves). `init-dbs.sql` substituído
  por `init-dbs.sh` dirigido por ambiente.
- `harnesses/setup-federation.sh.orig` (duplicado) e
  `harnesses/pleroma/` (imagem extinta no registro, harness
  stub, fora do mapa do instrumento) (#2).
