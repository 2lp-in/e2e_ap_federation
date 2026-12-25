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

Dois serviços permanentes e um utilitário efêmero (a
sonda, só durante uma chamada), um projeto Compose, na
área da bancada do
obizero (tulipa-infra#188):

| Serviço | Papel | Teto |
| --- | --- | --- |
| `gotosocial` | o test server, HTTP puro na porta 8080 interna | 512 MiB / 1 CPU |
| `caddy` | borda TLS única da bancada (`tls internal`), aliases de rede `probe.local` e `sonda.local` | 128 MiB / 0,25 CPU |
| `sonda` | utilitário efêmero de transporte do host (profile `sonda`; só existe durante uma chamada) | 64 MiB / 0,25 CPU |

O Caddy também é pinado, pelo mesmo caminho (registro,
2026-12-21): `caddy:2.11.9-alpine@sha256:003a97808e781aa9f7e75cc2f43d34d461099031faf5e20faefb9f61126836f0`.

E a sonda, idem (registro, 2026-12-22, correção do ticket
#22): `curlimages/curl:8.24.0@sha256:7e4453d5b75226300a567e6b7b865d8c0da503d1550bbf5cd57849d69c8d9d4c`
— o digest da variante amd64, pra conferência:
`sha256:dfbd2ed6ce77105eeb4d1311db1b852c8263bc77d14f69bc1324002f1bbfee3a`.

- **Rede selada**: rede `bancada` com `internal: true` e
  sub-rede própria, **`45.148.10.0/24`** — faixa **global**
  alocada (RIPE), sem anúncio nosso e sem rota pra fora:
  a renumeração é a decisão do **#84** (desenhada pela
  Lumen, medida naquele ticket), implementada no **#86**.
  A faixa era privada (`172.30.10.0/24`) até o #86; quem
  obrigou a troca foi o Pixelfed, cujo `validateUrl`
  julga o IP resolvido e rejeita qualquer não-global sem
  knob — com a faixa global, ele federa com o SUT
  intocado, sem bypass nenhum, e o bloqueio do
  trama#103 se dissolve no ambiente da bancada pela
  mesma razão (a guarda dele julga o IP resolvido). O
  risco residual é o registrado no #84: a faixa é de
  terceiro, segura só porque a rede é interna e sem
  saída — o passo 0 de cada rodada é a prova. A subnet
  mora **só** no `ipam` deste compose (os demais
  harnesses consomem a rede como externa) e as knobs
  que a nomeiam (`GTS_HTTP_CLIENT_ALLOW_IPS`,
  `GTS_TRUSTED_PROXIES` aqui; `ALLOWED_PRIVATE_ADDRESSES`
  no Mastodon) a acompanham em lockstep, sob o preflight
  de coerência dos provisionamentos. **Nenhum serviço
  tem porta publicada**
  (correção do ticket #22, abaixo). Nenhum domínio
  público, nenhum vhost no Caddy de produção. Os domínios
  da bancada (`probe.local`, `tested.local`,
  `sonda.local`) resolvem
  dentro da rede pelos aliases dos serviços; a CA interna
  do Caddy é injetada nos contêineres que federam (volume
  `caddy_data` compartilhado, consumo pelo SUT é do
  harness dele) — e, desde o #31, também na loja do
  próprio test server, pra ele desreferenciar a
  identidade-sonda (ver abaixo).
- **Nenhuma porta publicada** (correção do ticket #22,
  pós-2ª rodada do tulipa-infra#303): a 1ª correção (#20)
  publicava `127.0.0.1:${E2E_GTS_PORTA:-18443}:443` no
  caddy — e a 2ª rodada provou, pelo inspect, que no
  Docker Engine 29.2.1 uma rede `internal: true` **não
  cria gateway nem encaminha `ports:` pro host** quando o
  contêiner está só nela (`PortBindings` presente,
  `NetworkSettings.Ports` todo `null`): a sonda
  `GTS_BOOT` esperou 180s por uma porta que nunca abriu.
  Em vez de furar o selo pra publicação valer, a
  publicação **some**: `ports:` fora do compose e a chave
  `E2E_GTS_PORTA` fora de tudo.
- **Transporte do host = sonda dentro da rede** (idem
  #22): quem fala com o test server a partir do host é o
  provisionamento (e, por ele, o driver), sempre por um
  **wrapper** que roda o curl **dentro** da rede selada:
  `docker compose run --rm` do serviço `sonda` (profile
  `sonda`, imagem de curl pinada acima), ligado só à rede
  `bancada`. Dentro dela, `probe.local` resolve pelo
  alias, como pra qualquer contêiner da bancada, e o TLS
  é conferido pela raiz da CA interna, montada de
  `.bancada/ca-raiz.crt` do harness (extraída do contêiner
  do Caddy pelo próprio provisionamento, ver abaixo) em
  `/ca/ca-raiz.crt` — `--cacert` sempre, nada de `-k`,
  nada de `--resolve`, nada de `/etc/hosts`. As montagens
  do `run` são de **identidade de caminho** (raiz do repo,
  tmp do provisionamento, estado do driver), pra `-o`,
  `-F @arquivo` e jar de cookies valerem com os mesmos
  caminhos dos dois lados da chamada. A URL volta a ser
  `https://probe.local` pura, sem porta (`E2E_GTS_URL`
  explícita, quando dada, segue vencendo).
- **Identidade-sonda e Authorized Fetch** (correção do
  ticket #31, pós-6ª rodada do tulipa-infra#303): o
  GoToSocial 0.22.6 impõe **Authorized Fetch** no
  documento do ator — `GET /users/alice` com `Accept:
  application/activity+json` sem HTTP Signature
  responde **401** (`http request wasn't signed or http
  signature was invalid: (verifier)`, pelo middleware
  `AuthenticateFederatedRequest`), e nem o Bearer da API
  muda isso; a 6ª rodada provou os dois, e provou também
  que **não há flag de servidor pra desligar** a
  exigência. A verificação do passo 1, então, se faz como
  uma instância remota real faria: a busca do ator é
  **assinada com uma identidade própria da bancada**, a
  identidade-sonda, que mora em
  `servidores/gotosocial/sonda/`:
  - **Par RSA 2048 fixo e versionado**
    (`chaves/sonda.priv.pem` PKCS#8, `chaves/sonda.pub.pem`),
    no molde das chaves do agente validador (#3): é
    identidade de instrumento, **só de bancada** — a
    metade privada é versionada de propósito, como a do
    agente; não é segredo, e não assina nada fora daqui.
  - **Documento público estático** (`www/`): o ator
    `https://sonda.local/users/sonda` (com
    `publicKey.id` `.../users/sonda#main-key` e o
    `publicKeyPem` da chave versionada) e o WebFinger de
    `acct:sonda@sonda.local` apontando o `self` pra ele.
  - **O Caddy serve a identidade**: o bloco
    `sonda.local` do Caddyfile (`tls internal`, raiz
    estática montada de `./sonda/www` em `/srv/sonda`,
    `Content-Type` forçado `application/activity+json`
    no ator e `application/jrd+json` no WebFinger) e o
    alias de rede `sonda.local` no serviço `caddy` — é
    por esse nome que o daemon resolve a identidade
    dentro da rede selada, como resolveria a de qualquer
    instância remota.
  - **A CA da bancada é a âncora de confiança do
    daemon**: sem ela, o GtS não consegue nem buscar o
    documento da sonda — o certificado de `sonda.local`
    é da CA interna, fora da loja dele. O serviço
    `gotosocial` monta o **diretório** `.bancada` em
    `/ca-bancada:ro` e ganha
    `SSL_CERT_FILE=/ca-bancada/ca-raiz.crt`: a raiz que o
    provisionamento extrai na seção 1 vira a loja dele
    (é o consumo que o comentário original do Caddyfile,
    no #5, já previa: a CA injetada na loja de confiança
    de quem federa com este lado). A montagem é do
    **diretório**, não do arquivo: montagem de diretório
    reflete o arquivo extraído dentro dela, enquanto a
    do arquivo prenderia o inode do momento da criação
    do contêiner — e o `.bancada/` passa a nascer do
    `provisionar.sh` **antes** do `docker compose up`
    (origem de montagem nascida do daemon seria
    root:root: a classe do #24). Dentro da rede selada o
    daemon só busca endereços da bancada; a primeira
    busca de federação dele é a desreferência da
    identidade-sonda, no passo 6 — muito depois de a raiz
    estar extraída.
  - **A sub-rede da bancada é a exceção declarada da
    proteção SSRF dele** (correção do #33, pós-7ª rodada
    do tulipa-infra#303): a âncora de confiança resolveu
    o TLS, mas a 7ª rodada provou a camada seguinte — o
    `httpclient` do 0.22.6 **recusa discar pra faixas
    privadas/reservadas** por padrão (`dial within
    blocked / reserved IP range`), e `sonda.local`
    resolve pro IP da rede interna da bancada
    (172.30.10.3 na rodada): sem buscar o documento da
    sonda, o daemon não valida a assinatura e responde
    401 à busca assinada (`error dereferencing public
    key`). A knob da versão pinada é
    `http-client.allow-ips` (flag
    `--http-client-allow-ips`, conferida no `--help` do
    próprio binário; a documentação oficial fixa a
    semântica: a allowlist é conferida **antes** dos
    bloqueios hardcoded, e o resto da proteção segue de
    pé). O serviço `gotosocial` do compose ganha
    `GTS_HTTP_CLIENT_ALLOW_IPS: "45.148.10.0/24"` — **a
    sub-rede exata da bancada** (desde o #86, a faixa
    global do #84; a allowlist segue declarada em
    lockstep enquanto a knob existir), a mesma que o `ipam` do
    compose fixa pra rede `bancada` e que já é o escopo
    do `trusted-proxies`. A decisão registrada: **a
    bancada declara a própria LAN como confiável pro
    cliente HTTP do daemon; a postura de federação sob
    prova — Authorized Fetch + verificação de
    assinatura — permanece intacta**. O que a allowlist
    muda é só o daemon poder *buscar* o documento da
    sonda dentro da rede selada; a assinatura continua
    exigida e verificada, e toda faixa fora da sub-rede
    segue bloqueada como antes. E a coerência dos três
    lugares onde o CIDR mora (subnet do `ipam`,
    `allow-ips`, `trusted-proxies`) é conferida pelo
    **preflight de rede** do provisionamento, antes do
    boot: divergência é `ERR_PROVISIONAMENTO_REDE`,
    nomeada — a espera do passo 6 não é lugar de
    descobrir fiação divergente.
  - **A assinatura nasce no host**: a imagem da sonda é
    só curl, sem openssl — quem assina é o
    `provisionar.sh`, no host, e os cabeçalhos viajam
    como `-H` comuns pelo wrapper do #22 (transporte
    intacto). String de assinatura `(request-target)
    host date`, `Date` fresco a cada tentativa,
    `openssl dgst -sha256 -sign` com a chave da sonda,
    `keyId` `https://sonda.local/users/sonda#main-key`,
    algoritmo `rsa-sha256`. Antes do boot, um
    **preflight** confere a ferramenta inteira (chave
    presente, openssl presente, assinar-e-verificar com
    o par versionado): falha é
    `ERR_PROVISIONAMENTO_ASSINATURA`, nomeada — nunca
    uma espera de 120s por ferramenta quebrada.
- **Permissões dos artefatos montados** (correção do
  ticket #24, pós-3ª rodada do tulipa-infra#303): a sonda
  roda como **uid 100** (`curlimages/curl`), e a 3ª rodada
  provou que o transporte funcionava — quem quebrou foi
  permissão de arquivo, numa classe só de defeito, em
  três pontos: (1) o `docker compose cp` extrai a raiz da
  CA **preservando o modo 0600** do arquivo dentro do
  contêiner do Caddy, e a sonda não lê `/ca/ca-raiz.crt`
  (curl erro 77, até o `GTS_BOOT` expirar); (2) o tmp do
  provisionamento nasce 700 do `mktemp -d` e é montado na
  sonda, que não escreve `-o`/`-c`/`-b` lá dentro (curl
  erro 23); (3) o diretório de estado montado **antes de
  existir** é criado pelo daemon como root:root, e o
  driver (como lumen) não escreve `posts.tsv`/
  `bloqueios.txt` nele. A regra que fecha a classe:
  **todo artefato que o provisionamento monta na sonda
  nasce legível/gravável pro uid da sonda, com o modo
  conferido depois de aplicado; e o diretório de estado
  nasce do script, como lumen, antes de qualquer
  montagem — nunca do daemon.** Na prática: CA extraída e
  posta em 644, diretório `.bancada/` em 755, tmp do
  provisionamento em 777 (é efêmero, some no fim da
  rodada, e o jar de cookies vive só dentro dele),
  diretório de estado criado pelo `provisionar.sh` em 777
  antes de o wrapper ser gerado, e a foto do corpus — que
  a sonda lê pela montagem da raiz, no `-F @arquivo` do
  avatar e da mídia — com o 644 garantido no lugar (o
  checkout nasce com o umask de quem copiou: 660 sob
  umask 007, e o git não versiona modo fora do bit
  executável). Permissão que não puder ser garantida
  é `ERR_PROVISIONAMENTO_PERMISSAO`, nomeada — nunca
  contorno silencioso.
- **Passo 0 continua de pé — e mais forte**: a rede
  segue `internal: true`, sem gateway nenhum; a tentativa
  de egresso do passo 0 da coreografia passa a ser feita
  **de dentro da rede, pela própria sonda** (que prova, de
  quebra, que o transporte está na rede certa), e some a
  última superfície no host: nenhuma porta publicada,
  conferível no `docker compose ps` e no inspect.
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
  provisionamento, nunca por cadastro), desde o #31,
  `SSL_CERT_FILE` apontando pra raiz da CA da bancada
  montada de `.bancada` — a loja de confiança dele pra
  desreferenciar a identidade-sonda sob Authorized
  Fetch (desenho na seção da identidade-sonda, acima) —
  e, desde o #33, `http-client.allow-ips` com a
  sub-rede da bancada (`GTS_HTTP_CLIENT_ALLOW_IPS`): a
  exceção escopada da proteção SSRF do cliente HTTP
  dele, sem a qual ele se recusa a discar pra dentro da
  rede selada pra buscar esse mesmo documento (idem).
- **Segredos**: a senha da alice e o que mais for sensível
  vivem no `.env` não versionado ao lado do compose; o
  versionado é o `env.example`, só com chaves. O token da
  API que o provisionamento obtém é gravado nesse `.env`
  (chave `E2E_GTS_TOKEN`), nunca em arquivo versionado.

## Provisionamento determinístico (`provisionar.sh`)

Sobe → espera → provisiona → verifica, sem passo manual e
sem `sleep` de sincronização (toda espera é o `esperar` da
`lib/`, com sonda e timeout nomeados):

0. **Árvore**: resolve a raiz do repo (da posição
   do harness, ou de `E2E_GTS_DRIVER` quando explícito) e
   confere `drivers/`, `lib/` e `corpus/` — árvore
   incompleta é `ERR_PROVISIONAMENTO_ARVORE`, antes de
   subir qualquer contêiner. A URL efetiva é
   `https://probe.local`, salvo `E2E_GTS_URL` explícita
   (sem porta desde o #22: não há porta nenhuma no host).
1. **Boot**: antes de qualquer contêiner, o
   **preflight da assinatura** (correção do #31) confere
   a ferramenta da busca assinada do passo 6 — chave
   privada da identidade-sonda presente, `openssl` no
   host e um assinar-e-verificar de prova com o par
   versionado; falha é `ERR_PROVISIONAMENTO_ASSINATURA`.
   Ao lado dele, o **preflight de rede** (correção do
   #33) confere a coerência da fiação que a desreferência
   da identidade-sonda consome: a sub-rede do `ipam` do
   compose, o `GTS_HTTP_CLIENT_ALLOW_IPS` e o
   `GTS_TRUSTED_PROXIES` do serviço `gotosocial` têm que
   declarar o mesmo CIDR — divergência ou allowlist
   ausente é `ERR_PROVISIONAMENTO_REDE`, antes de subir
   contêiner. O mesmo preflight confere também o
   **nome canônico da rede** (correção do #37): o
   `name:` do projeto neste compose tem que declarar
   `bancada-gotosocial`, de onde sai a rede
   `bancada-gotosocial_bancada` que o harness do SUT
   consome como externa na rodada conjunta — o nome é
   deste dono, e divergência aqui quebra o outro lado
   em silêncio até a rodada; a morte é a mesma
   `ERR_PROVISIONAMENTO_REDE`, antes do boot.
   E o diretório `.bancada/` nasce aqui, do script, com
   o modo 755 garantido — **antes** do `docker compose
   up -d`, porque ele é origem da montagem `/ca` da
   sonda e da montagem `/ca-bancada` do daemon (a loja
   de confiança dele, ver a identidade-sonda acima):
   origem nascida do daemon seria root:root (a classe do
   #24). Sobe o conjunto com `docker compose up -d`; em
   seguida, **extrai
   a raiz da CA interna** do contêiner do Caddy
   (`docker compose cp caddy:/data/caddy/pki/authorities/local/root.crt`,
   com espera nomeada `GTS_CA` — o Caddy gera a PKI na
   subida) pra `.bancada/ca-raiz.crt` do harness e monta o
   wrapper de transporte (o `docker compose run` da sonda
   com `--cacert /ca/ca-raiz.crt`, ticket #22) que todas as
   chamadas HTTP seguintes usam — as do próprio
   provisionamento e as do driver, pela exportação de
   `E2E_GTS_CURL`. O wrapper fica em
   `.bancada/curl-bancada.sh`, ao lado da raiz da CA, pra
   rodada reusar o mesmo transporte depois do
   provisionamento. Extração que falha é
   `ERR_PROVISIONAMENTO_CA`, nunca `-k`. Antes de o
   wrapper ser gerado, o provisionamento **garante as
   permissões da classe do #24**: tmp em 777, `.bancada/`
   em 755, a raiz extraída em 644, o diretório de estado
   criado por ele (nunca pelo daemon) em 777 e a foto do
   corpus em 644 no lugar — modo aplicado e conferido,
   senão `ERR_PROVISIONAMENTO_PERMISSAO`.
   Só então a
   espera nomeada `GTS_BOOT` sonda
   `GET /api/v1/instance` — **por dentro da rede**, pela
   sonda — até responder.
2. **Usuária**: se `alice` ainda não existe (lookup público
   da API), cria pela CLI do próprio GtS dentro do
   contêiner — `gotosocial admin account create --username
   alice --email alice@probe.local --password <do .env>` —
   que já nasce confirmada (documentação oficial do GtS).
   Rodar de novo não duplica: o lookup vem antes.
   **E o create é seguido de restart**: o CLI roda como
   processo separado sobre o SQLite e **não invalida o
   cache em memória do daemon** em execução — a conta fica
   gravada no banco e invisível pro servidor, que segue
   devolvendo 404 no WebFinger e no ator (causa raiz
   observada na 4ª rodada do tulipa-infra#303, correção do
   ticket #27). Logo após o create, o provisionamento faz
   `docker compose restart gotosocial` e espera o boot de
   novo, com nome próprio (`GTS_REINICIO`), antes da
   espera da usuária (`GTS_USUARIA`). A régua é geral:
   **toda escrita administrativa pela CLI, por fora do
   daemon, é seguida de restart do serviço e de nova
   espera de boot nomeada, antes de qualquer sonda que
   dependa da escrita** — quem escreve por fora é quem
   paga o restart, nunca a sonda esperando um cache que
   não se invalida sozinho. Quem já existe não recria
   **nem** reinicia: o restart só acontece no caminho do
   create. Hoje o script tem uma escrita administrativa só
   (o create; confirmar/promover não existem — a conta
   nasce confirmada); comando administrativo futuro já
   nasce sob a régua.
3. **Token da API**: o fluxo OAuth do GtS, scriptado na
   ordem que o servidor real impõe — a 5ª rodada do
   tulipa-infra#303 sondou o GoToSocial `0.22.6` ao vivo e
   achou o desenho anterior divergente em quatro pontos
   (correção do ticket #29); o fluxo é este, passo a passo:
   `POST /api/v1/apps` (aplicação `bancada-e2e`, redirect
   out-of-band, escopos `read write`) → **abertura** em
   `GET /oauth/authorize?client_id=...&redirect_uri=urn:ietf:wg:oauth:2.0:oob&response_type=code&scope=read+write`,
   que é quem grava `redirect_uri` e os parâmetros do app
   na sessão (cookie `gotosocial-probe.local`) e responde
   **303** pra `/auth/sign_in` → **login** em
   `POST /auth/sign_in` com o cookie dessa sessão e a
   senha do `.env`, que com credencial válida responde
   **302** pra `/oauth/authorize` (não 200) → **leitura do
   consentimento** em `GET /oauth/authorize` com a sessão
   autenticada, **200**: a página real só tem o botão de
   aprovação, **sem nenhum campo nomeado** a colher →
   **aprovação** em `POST /oauth/authorize` com corpo
   vazio, que responde **302** com o código no cabeçalho
   `Location` (`/oauth/oob?code=...`), extraído do despejo
   de cabeçalhos do curl (`-D`) → troca em
   `POST /oauth/token`. Cada passo espera o seu código
   exato: divergência morre nomeada em
   `ERR_PROVISIONAMENTO_OAUTH` no passo que divergiu. A
   ordem não é cerimonial: chamar o authorize **depois**
   de um sign_in que nasceu sem os parâmetros devolve
   **500** do servidor (`key redirect_uri not found in
   session`) — a sessão OAuth nasce na abertura, não no
   login. O `access_token` vai pro `.env` da rodada. Sem
   token, o driver não fala — e token obtido à mão seria
   passo manual, que o aceite proíbe.
4. **Perfil fixo**: bio fixa da alice (a desta SPEC: usuária
   padrão do test server da bancada) e avatar = a foto do
   corpus (`corpus/P3.png`, o asset de imagem versionado do
   instrumento), via `PATCH /api/v1/accounts/update_credentials`.
   **E o destrave da alice** (correção do ticket #62, da
   investigação do #59): a conta criada pela CLI nasce
   **`locked` por desenho do GoToSocial** — o `admin
   account create` monta a conta sem o campo `Locked` e o
   modelo o declara com `default:true` (a suíte do próprio
   GtS o afirma), então todo Follow dirigido à alice
   estaciona como FollowRequest, em silêncio: sem relação,
   sem `Accept`, sem erro e sem log — foi o que a 3ª
   tentativa da rodada viva do archelon (tulipa-infra#406)
   mediu e o #59 identificou na fonte. A coreografia não
   aprova pedido nenhum (aprovar seria passo manual, ou o
   SUT aprovando o que não é dele aprovar), então a
   bancada roda com a alice **destravada por desenho**:
   logo depois do perfil, o provisionamento manda
   `PATCH /api/v1/accounts/update_credentials` com
   `locked=false` no token da própria alice e **afirma o
   resultado** por `GET /api/v1/accounts/verify_credentials`
   — `locked` tem que voltar `false` antes de o test
   server ser declarado pronto; destrave que não pegou é
   `ERR_PROVISIONAMENTO_DESTRAVE`, nunca a alice trancada
   seguindo em silêncio pra rodada descobrir no passo 2.
   A varredura do mesmo default nos outros harnesses,
   registrada no #62 com a evidência de fonte, deu
   negativa nos dois: a bia do archelon nasce destravada
   (schema `locked INTEGER NOT NULL DEFAULT 0`, o insert
   da conta local não grava a coluna e o config declara o
   campo com default `false`) e a conta do Trama nasce com
   aprovação automática (`manuallyApprovesFollowers` lido
   do perfil com `unwrap_or(false)`, documentado na fonte
   como "nasce `false`") — o acerto é só deste
   provisionamento.
5. **P1 publicado**: o provisionamento chama o **próprio
   driver** (`postar P1`) — o post de abertura nasce pelo
   mesmo caminho que a coreografia observa, não por atalho.
6. **Verificação do passo 1**: WebFinger da alice responde,
   o documento de ator tem `publicKey`, e o P1 consta nas
   postagens dela com o conteúdo do corpus (normalizado) —
   sondas do `esperar`, com timeout de propagação. A sonda
   do ator (`GTS_ATOR`) é a **busca assinada** da
   identidade-sonda (correção do #31): sem assinatura, o
   0.22.6 responde 401 pelo Authorized Fetch e o
   documento não se lê — foi o que a 6ª rodada provou,
   com a espera expirando os 120s sobre o corpo de erro.
   E a desreferência dessa identidade pelo daemon
   depende da allowlist SSRF escopada do #33: sem ela,
   foi a 7ª rodada quem provou que ele nem disca pra
   dentro da rede selada — a coerência da fiação é o
   preflight de rede do passo 1, e o comportamento do
   httpclient real é da rodada viva. É a metade verificável daqui do aceite; a prova viva na área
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
  simula `compose up/exec/cp/run` (o `cp` entrega uma raiz
  de CA de mentira **com o modo 0600 preservado**, como o
  daemon real faz — correção do #24; o `run` da sonda
  despacha pro stub da API e registra a invocação **e os
  modos/donos das origens montadas**, marcando
  `volume-ausente` a origem que não existe na hora do
  `run`, que é o que o daemon criaria como root) e o stub
  da API registra os argumentos das chamadas — a prova
  confere o provisionamento verde **duas vezes**
  (repetição sem duplicar) com o **transporte novo
  exercitado**: o registro do stub mostra o `run` do
  serviço `sonda`, o `--cacert /ca/ca-raiz.crt` e a URL
  `https://probe.local` sem porta — e **nenhum**
  `--resolve` em chamada nenhuma (correção do #22). A
  mesma prova confere a **classe de permissões do #24**
  sobre o registro do stub: nenhuma montagem com origem
  ausente, CA legível por todos no destino, tmp e estado
  graváveis por todos, estado criado pelo script (dono =
  quem roda o teste). A mesma prova roda o harness copiado
  **sozinho** (sem `E2E_GTS_DRIVER`) e exige a morte
  nomeada `ERR_PROVISIONAMENTO_ARVORE`. E confere a
  **ordem do #27**: o stub do docker registra a sequência
  de chamadas do compose e simula o cache do daemon — a
  conta criada pela CLI com o daemon de pé fica fora da
  vista dele (WebFinger e ator em 404 no stub da API) até
  o `restart` limpar a sujeira; a prova exige o restart
  registrado **depois** do create e **um só** no total
  (a repetição, com a alice já visível, não recria nem
  reinicia). E confere o **destrave do #62**: os stubs
  modelam o default medido (a conta nasce `locked=true`
  no create e no primeiro uso; registro sem o campo vale
  `true`; o `update_credentials` com `locked=false`
  grava o destrave da dona do token e o
  `verify_credentials` devolve o campo) — a prova exige
  a alice `locked=false` no registro, um destrave por
  rodada antes da observação do P1, e a morte nomeada
  `ERR_PROVISIONAMENTO_DESTRAVE` no cenário do knob
  `E2E_GTS_STUB_SEM_DESTRAVE=1`, em que o destrave não
  pega. E confere o **fluxo OAuth real do #29**: o
  stub da API simula o estado de sessão do lado do
  servidor — os parâmetros OAuth só são gravados na
  sessão quando o authorize **abre** o fluxo; o sign_in
  cria sessão sem parâmetros, e authorize sobre sessão
  sem parâmetros responde o **500 real** (com a mensagem
  do servidor); login válido responde **302**, a página
  de consentimento **não tem input nomeado nenhum** e o
  POST do consentimento responde **302** com o código no
  `Location`. Com o bloco antigo, a prova morre com o
  erro exato da 5ª rodada (`login recusado (HTTP 302)`);
  um conserto parcial que só aceite o 302 do login morre
  em seguida no 500 do authorize fora de ordem. E
  confere a **busca assinada do #31**: o stub da API
  simula o Authorized Fetch do 0.22.6 — `GET
  /users/<usuária>` sem assinatura, ou com assinatura
  que não verifica contra a chave pública versionada da
  identidade-sonda, responde **401 com o corpo exato do
  servidor real** (`http request wasn't signed or http
  signature was invalid: (verifier)`); com a assinatura
  válida (keyId, lista `(request-target) host date` e a
  string reconstruída do pedido, verificada com
  openssl), devolve o documento do ator. Com a
  `sonda_ator` antiga, a prova morre com o erro exato da
  6ª rodada (`ERR_PROVISIONAMENTO_VERIFICACAO: ator da
  alice sem publicKey`, sobre o timeout da espera
  `GTS_ATOR`); o cenário direto contra o stub prova a
  discriminação (sem assinatura → 401, chave errada →
  401, assinatura certa → 200), a consistência entre o
  `publicKeyPem` servido e a chave versionada, e a
  fiação nova do compose (alias `sonda.local` e
  `/srv/sonda` no caddy; `SSL_CERT_FILE` e a montagem de
  `.bancada` no gotosocial; `.bancada` existindo antes
  do `up`, registrado pelo stub do docker).
- **Compose**: sem binário `docker`/`docker compose` nesta
  VM, a validação é a do YAML (parse completo) + a
  conferência dos pinos e limites contra este documento;
  o `docker compose config` entra no roteiro da prova viva.
  Limitação registrada, não escondida.

## Pendência nomeada: a prova viva (pós-merge, via AGY)

O passo 1 da coreografia contra o GtS de verdade — subir
na área do tulipa-infra#188 e verificar pelo runner — **não
roda desta VM** e não se improvisa acesso ao obizero fora
do blau-ops/AGY. Histórico das tentativas no
tulipa-infra#303: a 1ª (2026-12-22) parou antes de subir
contêiner, nos 3 impedimentos que o #20 corrigiu (porta
fixa, resolução+CA, árvore); a 2ª (main `f699995`) subiu
tudo e respondeu por dentro, mas a porta publicada nunca
abriu no host — a causa raiz (rede `internal: true` sem
gateway nem encaminhamento de `ports:` no Engine 29.2.1)
e a correção são o ticket #22, desenhado acima. A 3ª
(main pós-merge do #22) provou o transporte — Caddy, GtS
e TLS íntegros por dentro da rede, sonda chamando
`/api/v1/instance` com a CA legível — e parou na classe
de **permissões dos artefatos montados** (CA 0600 do
`compose cp`, tmp 700 do `mktemp`, estado criado pelo
daemon como root), cuja correção é o ticket #24,
desenhado acima. A 4ª (main pós-merge do #24) teve o
passo 1 verde completo — `GTS_CA` em 0s, `GTS_BOOT` em
14s, a régua do #24 conferida por `stat`, o passo 0 ao
vivo verde — e parou no passo 2: a conta criada pela CLI
ficou gravada no SQLite e **invisível pro daemon em
execução**, que não invalida o próprio cache (WebFinger
e ator em 404 pelos 120s da espera `GTS_USUARIA`); a
correção é o ticket #27, desenhado acima (restart do
serviço após o create). A 5ª (main pós-merge do #27) teve
o passo 1 verde de novo e o **passo 2 verde** — create,
restart, `GTS_REINICIO` em 10s, `GTS_USUARIA` em 0s: a
correção do #27 funcionou na ponta — e parou no **passo
3 (OAuth)**: o script morreu com `login recusado
(HTTP 302)` tendo a senha certa, e a sondagem ao vivo do
0.22.6 com o conjunto ainda de pé achou **quatro
divergências** no bloco OAuth (a ordem do fluxo, o 302
do login, o consentimento sem campos e o código no
`Location` do redirect), cuja correção é o ticket #29,
desenhado acima. A 6ª (main pós-merge do #29) teve os
passos 0, 1, 2, 4 e 5 verdes e o **passo 3 verde** — a
dança OAuth do #29 funcionou de ponta a ponta ao vivo,
com o P1 publicado pelo driver — e parou no **passo 6
(verificação)**: `GTS_WEBFINGER` confirmado, mas a
espera `GTS_ATOR` expirou os 120s sobre o **401 do
Authorized Fetch** — a busca do ator sem HTTP
Signature não lê o documento no 0.22.6 (nem com
Bearer, e sem flag de servidor pra desligar a
exigência), cuja correção é o ticket #31, desenhado
acima. A 7ª (main pós-merge do #31) teve os passos 0,
1, 2, 3, 4 e 5 verdes de novo — a busca assinada
aconteceu, com o `pubKeyID` da sonda chegando ao
daemon — e parou no **passo 6** outra vez, uma camada
abaixo: o `httpclient` do 0.22.6 **bloqueou a
desreferência da chave da sonda** por proteção SSRF
(`dial tcp 172.30.10.3:443: dial within blocked /
reserved IP range` — `sonda.local` resolve pra dentro
da rede privada da bancada), respondeu 401 à busca
assinada e a espera `GTS_ATOR` expirou sem a
`publicKey` que ele não pôde ir buscar; a correção é o
ticket #33, desenhado acima (allowlist escopada à
sub-rede da bancada). Roteiro exato, pra **redespachar
pelo #303 depois do merge do #33**:

1. Na área `/home/lumen/stacks/trama-bancada/` do obizero,
   copiar o **checkout inteiro** deste repo (main
   pós-merge) — o harness sozinho não basta: o
   provisionamento resolve `drivers/`, `lib/` e `corpus/`
   da raiz do repo (correção do #20) — e criar o `.env` em
   `servidores/gotosocial/` a partir do `env.example`, com
   senha da alice gerada na hora. **Sem porta**: não há
   mais chave de porta em lugar nenhum.
2. `docker compose config` — valida o compose no runtime
   real (a prova que falta aqui), com o serviço `sonda`
   presente sob o profile dele.
3. `./provisionar.sh` (de `servidores/gotosocial/`) — tem
   que terminar verde, com as verificações do passo 6 dele
   passando (WebFinger, ator com `publicKey`, P1
   observável). É ele quem extrai a CA interna e monta o
   wrapper da sonda: nenhum passo manual de resolução, de
   certificado ou de porta entra no roteiro. Na saída, o
   restart pós-create do #27 aparece nomeado
   (`GTS_REINICIO` confirmado entre o create da alice e a
   espera `GTS_USUARIA`): é a prova ao vivo de que a conta
   nasceu enxergável pelo daemon. E o passo 3 roda a dança
   OAuth na ordem real do #29 — abertura no authorize,
   login em 302, consentimento sem campos, código pelo
   `Location` — até o token gravado no `.env`: é a prova
   ao vivo dela. E o passo 6 lê o ator pela **busca
   assinada** do #31: `GTS_ATOR` confirmado é a prova de
   que o daemon desreferenciou a identidade-sonda (o
   log dele mostra a busca a `sonda.local` e a
   verificação da assinatura pelo
   `AuthenticateFederatedRequest`, sem o 401 das rodadas
   anteriores) — com a CA da bancada na loja dele pelo
   `SSL_CERT_FILE` e, desde o #33, com a desreferência
   **sem o bloqueio de faixa** da 7ª rodada: o log dele
   mostra a busca a `sonda.local` completando, sem o
   `dial within blocked / reserved IP range` — é a
   prova ao vivo da allowlist escopada, que stub
   nenhum daqui simula (a fiação é conferida no
   preflight de rede; o comportamento do httpclient
   real é desta rodada). Conferir de
   quebra a classe do #24 ao vivo: `stat` de
   `.bancada/ca-raiz.crt` em 644 e do diretório de estado
   da rodada com dono `lumen` (nascido do script, não do
   daemon).
4. **Passo 0 ao vivo**: com o conjunto de pé, a tentativa
   de egresso de dentro da rede falha — pela sonda:
   `docker compose --profile sonda run --rm sonda https://example.com`
   tem que **falhar** (é a prova negativa de vazamento); e
   `docker compose ps` + `ss -tuln` no host mostram
   **nenhuma porta publicada** pela bancada.
5. Conferir os tetos: `docker stats` do conjunto dentro de
   1 GiB / 1 CPU durante o provisionamento (a sonda é
   efêmera e entra na conta enquanto roda).
6. `docker compose down -v` — a área volta ao vazio; o
   pacote da prova (saída do provisionamento + `docker
   compose config` + prova do passo 0 + stats) é anexado
   ao ticket #6, cuja rodada inaugural consome esta peça.

O passo 3 falhou na dança do formulário OAuth na 5ª
rodada (o trecho que a documentação não fixava campo a
campo), com a saída real anexada ao #303 e a correção no
ticket #29 — sem contorno com token manual. Se uma
rodada futura falhar de novo nesse passo, o defeito é do
provisionamento: corrigir aqui, com a saída real anexada
ao ticket — nunca contornar com token manual.

O passo 6 falhou na leitura anônima do ator na 6ª
rodada (a superfície que a documentação tratava como
pública e o Authorized Fetch do 0.22.6 protege), com a
saída real anexada ao #303 e a correção no ticket #31 —
sem contorno com leitura local autenticada. E falhou
de novo na 7ª rodada, uma camada abaixo: com a busca
assinada de pé, quem barrou foi a proteção SSRF do
cliente HTTP dele, que não disca pra faixa privada sem
a allowlist declarada — saída real anexada ao #303,
correção no ticket #33, sem contorno com a sonda
disfarçada em faixa pública nem com a proteção
desligada. Se uma rodada futura falhar de novo nesse
passo, o defeito é da verificação: corrigir aqui, com
a saída real anexada ao ticket — nunca enfraquecer o
servidor sob prova pra a sonda passar.

## Decisões recusadas

- **Apresentar a sonda em faixa pública** (recusada no
  #33): mover a rede da bancada pra um bloco com cara
  de público pra agradar a proteção SSRF é
  endereçamento desonesto e frágil — a mensagem de erro
  da 7ª rodada fala em faixa *reservada* bloqueada
  (blocos de documentação também caem no bloqueio), e
  ocupar espaço público real colidiria com instâncias
  de verdade. A bancada não falsifica o próprio mapa de
  rede; quem declara a exceção é a allowlist do próprio
  servidor, feita pra isso.
- **`http-client.allow-ips` com `0.0.0.0/0`** (recusada
  no #33): a receita que circula em setups de teste
  desliga a proteção SSRF por inteiro — o oposto do
  escopo mínimo. A allowlist adotada é a sub-rede exata
  da bancada, e todo o resto das faixas segue bloqueado
  como o servidor traz de fábrica.
- **`http-client-tls-insecure-skip-verify`** (recusada
  no #33): não é o problema da 7ª rodada — o TLS da
  desreferência já está resolvido pela CA da bancada
  no `SSL_CERT_FILE` (#31) — e é relaxamento amplo
  noutra superfície, sem relação com o bloqueio de
  faixa.
- **Servir a chave da sonda por fora da rede selada**
  (recusada no #33): um host público qualquer servindo
  a identidade-sonda furaria o selo da SPEC-001 (a rede
  `internal: true` e o passo 0) — a bancada não ganha
  exceção de rede pra passar na própria prova.
- **Allowlist em /32 só com o IP do Caddy** (recusada
  no #33): os IPs dos contêineres dentro da sub-rede
  são atribuídos pelo Engine, não pinados por serviço
  neste harness; pinar `ipv4_address` por serviço pra
  justificar um /32 criaria uma segunda fonte de
  verdade de endereçamento. A fronteira de confiança da
  bancada é a rede selada inteira — o mesmo escopo que
  o harness já declara em `trusted-proxies`.
- **Desligar o Authorized Fetch na configuração do GtS
  do harness** (alternativa (b) do #31, recusada em
  dobro): mudaria a postura de federação do servidor sob
  prova — a bancada existe pra provar o comportamento
  real que instâncias remotas enfrentam — **e nem está
  disponível**: a sondagem da 6ª rodada provou que o
  0.22.6 não tem flag pra isso, a exigência é do
  middleware `AuthenticateFederatedRequest`.
- **Ler o ator pela API local com o token da alice**
  (alternativa (c) do #31, recusada): a 6ª rodada provou
  que até o Bearer recebe 401 no endpoint do ator; e uma
  leitura autenticada local não prova a superfície de
  federação — o passo 6 existe pra conferir o documento
  público assinado que um par remoto enxerga.
- **Servir a identidade-sonda por HTTP puro dentro da
  rede selada** (recusada no #31): depende de
  comportamento não provado do SUT (se o GtS
  desreferencia `keyId` `http://`), e nenhuma instância
  remota real apresenta a própria identidade por HTTP no
  fediverso aberto — a bancada imita pares reais. O
  caminho HTTPS com a CA da bancada como âncora é
  determinístico e está todo sob o nosso controle.
- **Assinar a busca como a própria alice** (recusada no
  #31): a chave privada dela mora no banco do GtS,
  inacessível ao provisionamento — e a conferência seria
  circular, o ator verificado atestando por si mesmo.
- **Seguir o redirect do consentimento até `/oauth/oob`
  e raspar o `<code>` da página** (recusada no #29): a
  página out-of-band é a superfície humana do fluxo; o
  código já vem determinístico no cabeçalho `Location`
  do 302 do POST de aprovação — uma chamada a menos e
  nada de raspar HTML que o servidor pode redecorar.
- **Aceitar qualquer 2xx/3xx como sucesso nos passos do
  OAuth** (recusada no #29): cada passo do fluxo real tem
  exatamente um código esperado (303, 302, 200, 302,
  200); aceitação genérica deixaria um fluxo divergente
  passar em silêncio e morrer adiante com diagnóstico
  pior — foi assim que o desenho antigo escondeu três das
  quatro divergências atrás da primeira.
- **`GET /auth/sign_in` preliminar, por fidelidade ao
  navegador** (recusada no #29): a sondagem mostrou que
  quem fixa a sessão é a abertura do authorize — a página
  de login não grava parâmetro nenhum na sessão, e passo
  sem função no fluxo é superfície de divergência
  futura.
- **Criar a conta antes do `up`, por one-off
  `docker compose run --rm`** (alternativa ao restart
  pós-create, recusada no #27): a existência da conta só
  é observável pela API pública com o daemon de pé; antes
  do `up`, conferir existência exigiria parsear a saída
  do `admin account list` (frágil), e a reexecução sobre
  um volume já provisionado faria o `create` errar por
  duplicidade — o script acabaria tolerando erro por
  texto, e a idempotência (não duplicar nada) é cláusula
  do provisionamento desde o #5. A reorganização do boot
  em volta do one-off (migrações no processo efêmero,
  `depends_on` do Caddy, ordem da extração da CA) é maior
  que o defeito: o restart é operação definida do
  compose, reaproveita a sonda de boot e mantém o
  pre-check de visibilidade como única fonte de verdade
  sobre a existência da conta.
- **Tolerar o 404 ou esperar mais depois do create**
  (recusadas no #27): seguir pro OAuth com a conta
  invisível só empurra a falha pra dança do formulário,
  onde o diagnóstico é pior; e o cache do daemon não se
  invalida com o tempo — a 4ª rodada provou 120s de 404
  contínuo na `GTS_USUARIA`. O defeito é de ordem, não de
  paciência: quem corrige é o restart, não o timeout.
- **Caddy em segunda rede bridge pra publicação valer**
  (hipótese do laudo da 2ª rodada do tulipa-infra#303,
  recusada no #22): bridge comum dá ao caddy gateway, NAT
  e DNS do host — egresso estrutural pra internet no
  serviço de borda, furando o selo da SPEC-001; e as
  variantes de contenção (masquerade desligado e afins)
  são comportamento não provado do Engine 29.2.1 — a
  correção não pode depender de comportamento de runtime
  não demonstrado justamente onde a 2ª rodada quebrou. A
  sonda não pede exceção ao selo: nasce dentro dele.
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
- **Sonda como root (`--user 0`) ou chmod só na CA**
  (recusadas no #24): rodar a sonda privilegiada apagaria
  a fronteira de privilégio dela e esconderia a classe de
  permissões em vez de fechá-la; e o chmod pontual no
  ponto do laudo deixaria tmp, estado e corpus pra
  quebrarem um de cada vez nas rodadas seguintes. A
  régua é por montagem, com o modo conferido — e a foto
  do corpus é garantida no lugar, não copiada pra
  `.bancada/`, porque o driver lê o mesmo arquivo pela
  mesma montagem no upload de mídia da rodada.
