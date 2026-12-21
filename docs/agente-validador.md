# Agente validador (estágio P)

Peça do ticket #3. O agente é o ator ActivityPub nosso, mínimo e
estrito, que ocupa o papel de **test server** nas rodadas do
estágio P da SPEC-001: ele codifica o nosso entendimento da
especificação, grava tudo cru e julga desvio de protocolo com a
evidência na mão. Não substitui o estágio R — passar no P não
dispensa a rodada contra implementação real.

- **Linguagem: Rust** (decisão da Lumen, 2026-12-21, registrada
  no ticket #3 antes do código): consistência com a fábrica,
  binário estático pra bancada no obizero bare e a guarda de
  prova de vermelho do cccp operando nativamente. O crate mora
  em `agente/`; a raiz do repo é um workspace virtual que só o
  agrega, porque a guarda de fase do cccp roda `cargo test` na
  raiz.
- **Identidade:** `alice@probe.local`, com nome, bio e avatar
  fixos versionados. A base pública é configurável
  (`AGENTE_BASE`, padrão `https://probe.local`); o domínio da
  identidade sai da base.
- **Chaves:** par RSA 2048 fixo e versionado em
  `agente/chaves/` (`alice.priv.pem` PKCS#8, `alice.pub.pem`
  SPKI). É identidade descartável de bancada por desenho —
  **não é segredo**; a regra de `.env` da SPEC-001 cobre senhas
  de teste dos softwares sob teste, não esta chave. Quem roda
  o agente fora da bancada com esta chave está falando como a
  alice de bancada, e é só isso que ela é.

## Superfície HTTP

O agente fala HTTP puro; o TLS da bancada é a borda do Caddy
com `tls internal` (SPEC-001), como no resto da bancada.

| Rota | Método | O que é |
| --- | --- | --- |
| `/.well-known/webfinger?resource=acct:alice@<domínio>` | GET | JRD com `rel=self` pro documento de ator; outro recurso é 404 |
| `/users/alice` | GET | documento de ator (Person) com `publicKey` embutido |
| `/users/alice/inbox` e `/inbox` | POST | inbox estrito (abaixo) |
| `/users/alice/outbox` | GET | coleção com o P1 da rodada e os posts feitos por comando |
| `/users/alice/statuses/<id>` | GET | a nota (P1 ou postada por comando) |
| `/users/alice/activities/<id>` | GET | a atividade Create correspondente |
| `/avatar.png` | GET | avatar fixo da alice |
| `/media/p3.png` | GET | a foto do corpus P3, como anexo dos posts |

## Inbox estrito: grava cru antes de responder

Toda entrega ao inbox é **gravada cru antes da resposta**, no
log da rodada (`<estado>/inbox.jsonl`, um JSON por linha):
timestamp, método, caminho, cabeçalhos como vieram, corpo
íntegro (texto e base64) e o veredito da verificação. Entrega
rejeitada também é gravada — o log é a evidência do estágio P,
não um registro só de sucessos.

A verificação é a do fediverso real (draft-cavage, como o
Mastodon assina e confere), nesta ordem, com **erro nomeado
por causa**:

| Código | Causa |
| --- | --- |
| `ASSINATURA_AUSENTE` | sem cabeçalho `Signature` |
| `ASSINATURA_MALFORMADA` | `Signature` ilegível ou sem `keyId`/`signature` |
| `ALGORITMO_NAO_SUPORTADO` | algoritmo fora de `rsa-sha256`/`hs2019` |
| `CABECALHO_NAO_ASSINADO` | `(request-target)`, `host`, `date` ou `digest` fora da lista assinada |
| `DIGEST_DIVERGENTE` | `Digest` não confere com o corpo exato |
| `DATA_AUSENTE` | sem cabeçalho `Date` |
| `DATA_MALFORMADA` | `Date` fora do formato HTTP |
| `DATA_FORA_DA_JANELA` | `Date` a mais de 300 s do relógio do agente (replay ou relógio torto) |
| `ATOR_DESCONHECIDO` | o documento do ator do `keyId` não foi obtido ou não traz a chave |
| `ASSINATURA_INVALIDA` | a verificação RSA-SHA256 falhou |
| `CORPO_INVALIDO` | assinatura válida, mas o corpo não é um objeto JSON (atividade) |

Resposta: `202` pra entrega válida; `401` pra falha de
assinatura (com o código no corpo); `400` pra `CORPO_INVALIDO`.
A chave do remetente sai do documento de ator referenciado
pelo `keyId` (busca HTTP(S) com cache em memória; a CA extra
da bancada entra por `AGENTE_CA_PEM`).

## Outbox sob comando

O runner dispara as ações do test server na coreografia pela
CLI do próprio agente — nunca por UI:

```text
agente comando aceitar-e-seguir <url-do-ator-remoto>   # passo 3: Accept do Follow + Follow de volta
agente comando curtir <url-do-objeto>                  # passo 5 (primeira metade)
agente comando postar P2                               # passo 5 (segunda metade); imprime a referência da nota
agente comando anunciar <url-do-objeto>                # passo 7: Announce
agente comando bloquear <url-do-ator-remoto>           # passo 9: Block
```

O P1 não é comando: ele nasce publicado na subida do agente
(passo 1), com o `{{run_id}}` do corpus substituído pelo
`E2E_RUN_ID` da rodada, e consta no outbox. Toda entrega
sai assinada com a chave da alice (cabeçalhos `host`, `date`,
`digest` e `signature` sobre `(request-target) host date
digest`). Comando que falha sai diferente de zero com a
primeira linha do stderr no formato `ERR_AGENTE_<NOME>:
<detalhe>` (`ERR_AGENTE_SEM_RESPOSTA`, `ERR_AGENTE_REMOTO`,
`ERR_AGENTE_ESTADO`, `ERR_AGENTE_INTERFACE`).

## Superfície de observação (wait trigger)

As confirmações do lado do test server no estágio P são
consultas sobre o inbox cru — a sonda do `esperar` da
SPEC-001:

```text
agente observar follow <url-do-ator>        # Follow válido daquele ator chegou
agente observar create <corpus_id>          # Create válido com conteúdo igual ao corpus (normalizado)
agente observar resposta <url-do-objeto>    # Create válido com inReplyTo = objeto
agente observar like <url-do-objeto>        # Like válido sobre o objeto
agente observar anuncio <url-do-objeto>     # Announce válido sobre o objeto
agente observar delete <url-do-objeto>      # Delete válido do objeto
```

Só contam entradas com veredito **válido**: entrega com
assinatura quebrada não confirma passo nenhum. Saída `0`
achou, `1` não achou, `2` erro nomeado de interface — sonda
que erra não é sonda que não achou, como no contrato de
driver. Nenhum `sleep` de sincronização: quem compõe a
espera é o `esperar` do runner, com estas consultas como
sonda.

## Corpus

O corpus é o versionado em `corpus/`, no formato da SPEC-001
(`P1.txt`, `P2.txt`, `P3.txt` + `P3.alt.txt` + `P3.png`,
`P4.txt` com a primeira linha `CW: <aviso>`, linha em branco
e corpo). A comparação de conteúdo normaliza o marcador:
texto recebido com o run_id da rodada casa com o template
com `{{run_id}}`; o resto compara exato (aparadas as bordas).

## Configuração (ambiente)

| Variável | Padrão | Papel |
| --- | --- | --- |
| `AGENTE_BASE` | `https://probe.local` | base pública da identidade |
| `AGENTE_USUARIA` | `alice` | nome local da usuária |
| `AGENTE_ESTADO` | `./estado-agente` | diretório do log da rodada e dos posts |
| `AGENTE_CORPUS_DIR` | `corpus` | onde está o corpus versionado |
| `AGENTE_CHAVE_PRIVADA` | `agente/chaves/alice.priv.pem` | chave de assinatura das entregas |
| `AGENTE_CA_PEM` | — | certificado raiz extra (a CA interna da bancada) |
| `E2E_RUN_ID` | `dev` | id da rodada, substitui `{{run_id}}` |

## Desvio nomeado

O aceite do #3 pede também a sanidade ao vivo contra o
conhecido-bom (GoToSocial pinado). Ela depende do harness do
ticket #5 e se prova na rodada inaugural do #6 — este ticket
entrega o agente e a **suíte offline executável na CI, sem
contêiner**: vetores de assinatura (conhecida-boa aceita;
corpo adulterado, digest errado, chave errada e data velha
rejeitados, cada um com seu erro nomeado), forma do WebFinger
e do documento de ator, gravação crua do inbox e normalização
do marcador do corpus.

## Validação da entrega

- Suíte offline: 68 testes verdes (vetor known-answer de
  assinatura gerado com openssl, fora da implementação; cada
  erro nomeado isolado; servidor em processo; entrega capturada
  em ouvinte local).
- Mutação sobre o núcleo: 325 mutantes, 314 mortos, 10
  inviáveis, 0 escapados vivos ao fim da fase (os escapados da
  rodada foram mortos um a um por testes dirigidos, com o diff
  de cada mutante aplicado sobre a árvore nova; um escapado
  era código morto, removido).
- `cccp check --strict` local: 33/35 — as duas falhas são as
  conhecidas do repo (GOSPLAN-009, tensão decidida da CI no
  GitHub; KOLLONTAI-018, hook ausente fora do runner).
