# GoToSocial: test server do v1 (ticket #5)

Peça do estágio R da SPEC-001: o **GoToSocial pinado** é o
test server da versão 1 do instrumento e o conhecido-bom da
sanidade do agente validador (estágio P, ticket #3). Este
documento é o desenho permanente da peça: harness,
provisionamento determinístico e o driver que fala o
contrato do ticket #4 contra a API dele. A rodada que usa a
peça é o ticket #6 (Trama × GoToSocial); aqui não há rodada,
há a peça pronta e provada offline.

## Pino da imagem

```text
superseriousbusiness/gotosocial:0.22.6@sha256:6bf55df3624400b791f33a18eceb4aa6405cefc1f2fdadd1b0092653fdc55aea
```

- Versão **0.22.6**: a estável corrente em 2026-12-21 — a
  tag `latest` do Docker Hub aponta pro mesmo digest, e a
  linha 0.23.0 é release candidate (fora: pino é de estável,
  nunca de rc nem de `latest`).
- Digest obtido da API do registro (manifest list da tag
  `0.22.6`, conferido contra o índice do Docker Hub em
  2026-12-21), não de memória. O digest da variante amd64,
  pra conferência: `sha256:a6f92886133a99aac4c1e2f56a2b8c1321a3469be2af43b1ff9097582716b4a3`.
- Trocar o pino é emendar este documento e o compose no
  mesmo commit, com o digest novo obtido do registro.

## Harness (`servidores/gotosocial/`)

Dois serviços, um projeto Compose, na área da bancada do
obizero (tulipa-infra#188):

| Serviço | Papel | Teto |
| --- | --- | --- |
| `gotosocial` | o test server, HTTP puro na porta 8080 interna | 512 MiB / 1 CPU |
| `caddy` | borda TLS única da bancada (`tls internal`), alias de rede `probe.local` | 128 MiB / 0,25 CPU |

O Caddy também é pinado, pelo mesmo caminho (registro,
2026-12-21): `caddy:2.11.9-alpine@sha256:003a97808e781aa9f7e75cc2f43d34d461099031faf5e20faefb9f61126836f0`.

- **Rede selada**: rede `bancada` com `internal: true` e
  sub-rede própria; o Caddy é o único serviço com porta
  publicada, e só em `127.0.0.1` (loopback do host da
  bancada, padrão do #188). Nenhum domínio público, nenhum
  vhost no Caddy de produção. Os domínios da bancada
  (`probe.local`, `tested.local`) resolvem dentro da rede
  pelos aliases dos serviços; a CA interna do Caddy é
  injetada nos contêineres que federam (volume `caddy_data`
  compartilhado, consumo pelo SUT é do harness dele).
- **Porta do host parametrizada** (correção do ticket #20,
  pós-laudo do tulipa-infra#303): a porta publicada é
  `127.0.0.1:${E2E_GTS_PORTA:-18443}:443` — a 443 do host
  é do Caddy de produção do obizero e a bancada não a
  disputa; o padrão **18443** é a porta do smoke do
  tulipa-infra#188. A chave mora no `.env` do harness
  (ou no ambiente) e o provisionamento deriva a URL
  efetiva dela (`E2E_GTS_URL` explícita, quando dada,
  vence a derivação).
- **Resolução e CA no host** (idem #20): o host da área
  **não** resolve `probe.local` e nada aqui edita
  `/etc/hosts`. Quem fala com o test server a partir do
  host é o provisionamento (e, por ele, o driver), sempre
  por um **wrapper de curl** com
  `--resolve probe.local:<porta>:127.0.0.1` e
  `--cacert <raiz da CA interna>` — a raiz é extraída do
  contêiner do Caddy pelo próprio provisionamento (ver
  abaixo). Nada de `-k`: sem a raiz da CA, o
  provisionamento morre com erro nomeado.
- **Árvore completa** (idem #20): o provisionamento
  consome `drivers/`, `lib/` e `corpus/` a partir da raiz
  do repo — o harness **não é copiável sozinho** pra área;
  copia-se o checkout inteiro (roteiro da prova viva,
  abaixo). Sem a árvore, ele morre com
  `ERR_PROVISIONAMENTO_ARVORE` e a instrução de correção;
  `E2E_GTS_DRIVER` explícito no `.env`/ambiente segue
  aceito como alternativa documentada (a raiz passa a ser
  derivada da posição do driver).
- **Configuração do GtS** por ambiente, no compose:
  `host` e `account-domain` = `probe.local` (domínio único:
  nesta bancada o handle é o endereço), banco **sqlite** em
  volume próprio (bancada não precisa de postgres: uma
  usuária, uma rodada, derruba no fim), armazenamento local
  em volume, Let's Encrypt desligado (quem termina o TLS é
  o Caddy), `trusted-proxies` = a sub-rede da bancada,
  registros abertos desligados (a usuária nasce pelo
  provisionamento, nunca por cadastro).
- **Segredos**: a senha da alice e o que mais for sensível
  vivem no `.env` não versionado ao lado do compose; o
  versionado é o `env.example`, só com chaves. O token da
  API que o provisionamento obtém é gravado nesse `.env`
  (chave `E2E_GTS_TOKEN`), nunca em arquivo versionado.

## Provisionamento determinístico (`provisionar.sh`)

Sobe → espera → provisiona → verifica, sem passo manual e
sem `sleep` de sincronização (toda espera é o `esperar` da
`lib/`, com sonda e timeout nomeados):

0. **Árvore e porta**: resolve a raiz do repo (da posição
   do harness, ou de `E2E_GTS_DRIVER` quando explícito) e
   confere `drivers/`, `lib/` e `corpus/` — árvore
   incompleta é `ERR_PROVISIONAMENTO_ARVORE`, antes de
   subir qualquer contêiner. A porta efetiva sai de
   `E2E_GTS_PORTA` (ambiente ou `.env`; padrão 18443) e a
   URL efetiva é derivada dela, salvo `E2E_GTS_URL`
   explícita.
1. **Boot**: `docker compose up -d`; em seguida, **extrai
   a raiz da CA interna** do contêiner do Caddy
   (`docker compose cp caddy:/data/caddy/pki/authorities/local/root.crt`,
   com espera nomeada `GTS_CA` — o Caddy gera a PKI na
   subida) e monta o wrapper de curl
   (`--resolve probe.local:<porta>:127.0.0.1 --cacert
   <raiz>`) que todas as chamadas HTTP seguintes usam —
   as do próprio provisionamento e as do driver, pela
   exportação de `E2E_GTS_CURL`. Extração que falha é
   `ERR_PROVISIONAMENTO_CA`, nunca `-k`. Só então a
   espera nomeada `GTS_BOOT` sonda
   `GET /api/v1/instance` até responder.
2. **Usuária**: se `alice` ainda não existe (lookup público
   da API), cria pela CLI do próprio GtS dentro do
   contêiner — `gotosocial admin account create --username
   alice --email alice@probe.local --password <do .env>` —
   que já nasce confirmada (documentação oficial do GtS).
   Rodar de novo não duplica: o lookup vem antes.
3. **Token da API**: o fluxo OAuth documentado pelo GtS,
   scriptado: `POST /api/v1/apps` (aplicação `bancada-e2e`,
   redirect out-of-band, escopos `read write`), login pelo
   formulário web com a senha do `.env` (cookie jar do
   curl), consentimento em `/oauth/authorize`, código
   out-of-band da página de retorno, troca em
   `POST /oauth/token`. O `access_token` vai pro `.env` da
   rodada. Sem token, o driver não fala — e token obtido à
   mão seria passo manual, que o aceite proíbe.
4. **Perfil fixo**: bio fixa da alice (a desta SPEC: usuária
   padrão do test server da bancada) e avatar = a foto do
   corpus (`corpus/P3.png`, o asset de imagem versionado do
   instrumento), via `PATCH /api/v1/accounts/update_credentials`.
5. **P1 publicado**: o provisionamento chama o **próprio
   driver** (`postar P1`) — o post de abertura nasce pelo
   mesmo caminho que a coreografia observa, não por atalho.
6. **Verificação do passo 1**: WebFinger da alice responde,
   o documento de ator tem `publicKey`, e o P1 consta nas
   postagens dela com o conteúdo do corpus (normalizado) —
   sondas do `esperar`, com timeout de propagação. É a
   metade verificável daqui do aceite; a prova viva na área
   é a pendência nomeada abaixo.

## Driver (`drivers/gotosocial/driver.sh`)

Implementa o contrato do #4 contra a API cliente do GtS
(API compatível com a do Mastodon), nunca por UI. Mapa:

| Operação | Chamada |
| --- | --- |
| `seguir` | lookup do handle → `POST /api/v1/accounts/:id/follow` |
| `postar` | `POST /api/v1/statuses` (P3 sobe antes via `POST /api/v2/media`, com o alt do corpus) |
| `responder` | idem `postar`, com `in_reply_to_id` do alvo resolvido |
| `curtir` / `repostar` | `POST /api/v1/statuses/:id/favourite` / `/reblog` |
| `bloquear` | lookup → `POST /api/v1/accounts/:id/block` |
| `deletar` | `DELETE /api/v1/statuses/:id` |
| `recebeu?` | postagens da conta do par, casando o conteúdo normalizado; ou resolução da referência |
| `seguidoras` / `seguindo` | `GET /api/v1/accounts/:id/followers` / `/following` |
| `curtidas` / `reposts` | `GET /api/v1/statuses/:id` → `favourites_count` / `reblogs_count` |
| `sumiu?` | `GET /api/v1/statuses/:id` → 404 é sumiu; post nunca conhecido é `ERR_DRIVER_ALVO` |

Configuração própria (do `.env` da rodada, ver
`drivers/gotosocial/env.example`): `E2E_GTS_URL` (base,
`https://probe.local`), `E2E_GTS_TOKEN`, `E2E_GTS_CURL`
(o comando HTTP; padrão `curl` — é a costura por onde os
testes offline injetam o stub da API) e `E2E_GTS_ESTADO`
(diretório de estado local do driver). JSON é lido com
`jq`, ferramenta da camada shell; sem ele o driver erra
nomeado na primeira chamada, não improvisa parser.

Precisões que o software real impõe (e que o driver falso
não tinha):

- **Referência** de post é o `uri` que a API devolve (a URI
  canônica ActivityPub), não o `url` de leitura humana.
- **Resolução de referência**: mapa de estado do driver →
  URI do próprio GtS (o id da API é o último segmento da
  URI `/users/<u>/statuses/<id>`) → busca com resolução
  (`GET /api/v2/search?resolve=true`), que faz o GtS buscar
  o objeto remoto. Nada disso achou: `ERR_DRIVER_ALVO`.
- **Estado local do driver**: o contrato invoca o driver
  sem estado entre chamadas, mas `deletar` idempotente e
  `sumiu?` sobre post conhecido exigem memória do que este
  lado publicou e recebeu. O driver guarda, em
  `E2E_GTS_ESTADO`, os posts próprios e os recebidos
  (id, referência, corpus, autor, apagado) — é o análogo,
  neste driver, ao que o software guarda dele: quem
  confirma desaparecimento é a API (404), o estado só diz
  quais posts são conhecidos. Estado é por rodada
  (`E2E_RUN_ID` no nome padrão do diretório).
- **Normalização de conteúdo**: a API devolve o conteúdo
  como HTML. Comparar com o corpus é comparar texto:
  remove tags, desescapa entidades e — precisão do P2 —
  **descarta o domínio das menções** (`@bia@tested.local`
  vira `@bia`), porque é assim que a renderização HTML da
  API apresenta menção remota; o objeto ActivityPub carrega
  a menção inteira, a comparação é sobre o texto publicado.
  O mesmo normalizador trata o esperado e o observado.
- **Handles**: a API devolve `acct` sem domínio pra conta
  local; as observações imprimem o handle completo,
  juntando o domínio da própria usuária — é a forma que o
  contrato compara (`alice@probe.local`).
- **Bloqueio e `recebeu?`**: post de autor que este lado
  bloqueou (registrado no estado pelo `bloquear`) é "não
  achou" (saída 1), nunca erro — é a precisão da SPEC pra
  confirmação negativa do passo 9 valer.
- **Erros**: conexão recusada/timeout do curl →
  `ERR_DRIVER_SEM_RESPOSTA`; 401/403 →
  `ERR_DRIVER_AUTENTICACAO`; 404 na resolução de alvo →
  `ERR_DRIVER_ALVO`; outro HTTP de erro →
  `ERR_DRIVER_ESTADO`. A ordem de verificação do contrato
  (interface, suporte, corpus, alvo, execução) é a do
  código: capacidades declaradas são as 13 operações.

## Provas offline (sem contêiner)

Esta VM não tem runtime de contêiner, e a prova viva é na
área do obizero — o que dá pra provar aqui, prova:

- **Suíte de contrato** (`tests/gotosocial.sh`): a suíte do
  #4 roda três vezes — falso × gotosocial, gotosocial ×
  falso, gotosocial × gotosocial — com a camada HTTP do
  driver apontada (`E2E_GTS_CURL`) pra um **stub da API**
  (`tests/stubs/gotosocial-curl.sh`) que simula duas
  instâncias do GtS sobre a mesma rede de arquivos do
  driver falso: entrega por follow, contagem de like e
  announce, tombstone na deleção, corte por bloqueio e a
  renderização HTML de conteúdo (menção sem domínio
  incluída). O stub é duplo da superfície da API, não da
  federação: é o mesmo padrão de prova do #4.
- **Provisionamento sobre stubs**
  (`tests/provisionar-gotosocial.sh`): o stub do docker
  simula `compose up/exec/cp` (o `cp` entrega uma raiz de
  CA de mentira) e o stub da API registra os argumentos
  das chamadas — a prova confere o provisionamento verde
  **duas vezes** (repetição sem duplicar), com **porta
  customizada** e o **wrapper exercitado**: o registro
  mostra o `--resolve probe.local:<porta>:127.0.0.1` e o
  `--cacert` da raiz extraída nas chamadas reais do
  provisionamento e do driver. A mesma prova roda o
  harness copiado **sozinho** (sem `E2E_GTS_DRIVER`) e
  exige a morte nomeada `ERR_PROVISIONAMENTO_ARVORE`.
- **Compose**: sem binário `docker`/`docker compose` nesta
  VM, a validação é a do YAML (parse completo) + a
  conferência dos pinos e limites contra este documento;
  o `docker compose config` entra no roteiro da prova viva.
  Limitação registrada, não escondida.

## Pendência nomeada: a prova viva (pós-merge, via AGY)

O passo 1 da coreografia contra o GtS de verdade — subir
na área do tulipa-infra#188 e verificar pelo runner — **não
roda desta VM** e não se improvisa acesso ao obizero fora
do blau-ops/AGY. A primeira tentativa de despacho
(tulipa-infra#303, 2026-12-22) foi **interrompida antes de
subir qualquer contêiner** pelos 3 impedimentos que a
correção do ticket #20 resolveu neste documento (porta,
resolução+CA, árvore). Roteiro exato, pra redespachar
pelo #303 depois do merge do #20:

1. Na área `/home/lumen/stacks/trama-bancada/` do obizero,
   copiar o **checkout inteiro** deste repo (main
   pós-merge) — o harness sozinho não basta: o
   provisionamento resolve `drivers/`, `lib/` e `corpus/`
   da raiz do repo (correção do #20) — e criar o `.env` em
   `servidores/gotosocial/` a partir do `env.example`, com
   senha da alice gerada na hora (a porta padrão 18443
   vale; outra porta é `E2E_GTS_PORTA` nesse `.env`).
2. `docker compose config` — valida o compose no runtime
   real (a prova que falta aqui), com a porta
   parametrizada resolvida.
3. `./provisionar.sh` (de `servidores/gotosocial/`) — tem
   que terminar verde, com as verificações do passo 6 dele
   passando (WebFinger, ator com `publicKey`, P1
   observável). É ele quem extrai a CA interna e monta o
   wrapper de curl: nenhum passo manual de resolução ou de
   certificado entra no roteiro.
4. Conferir os tetos: `docker stats` do conjunto dentro de
   1 GiB / 1 CPU durante o provisionamento.
5. `docker compose down -v` — a área volta ao vazio; o
   pacote da prova (saída do provisionamento + `docker
   compose config` + stats) é anexado ao ticket #6, cuja
   rodada inaugural consome esta peça.

Se o passo 3 falhar na dança do formulário OAuth (o único
trecho que a documentação não fixa campo a campo), o
defeito é do provisionamento: corrigir aqui, com a saída
real anexada ao ticket — nunca contornar com token manual.

## Decisões recusadas

- **Postgres pro GtS da bancada**: peso sem função — uma
  usuária, estado descartável, sqlite em volume basta e o
  conjunto fica dentro do teto de 1 GiB.
- **Token por inserção direta no banco**: atalho fora da
  API pública; o fluxo OAuth documentado é scriptável e é
  o caminho que qualquer cliente real faria.
- **GtS também como SUT neste ticket**: o papel de SUT
  contra ele é sanidade do agente (#3) e rodada futura; o
  #5 entrega o test server. O driver é genérico (serve aos
  dois papéis quando uma rodada pedir), mas o harness
  provisiona o lado `probe.local`.
- **Reusar os harnesses herdados de setembro**: são stubs
  de referência (inventário do #2); a peça nasce na árvore
  própria do instrumento.
