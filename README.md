# e2e_ap_federation

Instrumento E2E de federação ActivityPub: um protocolo de
teste que valida software real de federação em ambiente
controlado, previsível e auditável — coreografia numerada,
usuárias e corpus padronizados, rede selada sem vazamento e
pacote de auditoria por rodada.

O desenho vigente é a
[SPEC-001](docs/spec/SPEC-001-protocolo-e2e-federacao.md):
projeto separado, dois estágios (P valida protocolo com um
agente validador nosso; R roda contra implementações de
verdade e caça idiossincrasias), v1 com GoToSocial pinado de
test server e o Trama como primeiro tested server.

## Estrutura

- `docs/spec/` — especificações permanentes do instrumento.
- `docs/tickets/` — transcrição dos tickets `#17`–`#19` e
  `#25`–`#35` do Codeberg (`indieinabox/indieinabox`):
  arquivo de referência.
- `docs/sessions/` — sessões de setembro/2026 (stack integrada
  e harnesses isolados): arquivo de referência, incluindo o
  caderno de defeitos que a SPEC incorpora.
- `lib/` — peças compartilhadas do instrumento (o wait
  trigger, `esperar.sh`, e a régua de conteúdo, `texto.sh`).
- `drivers/` — a interface única de driver da SPEC-001: a
  suíte de contrato (`contrato/`), o driver falso
  (`falso/`), implementação de referência do contrato, e o
  driver do GoToSocial (`gotosocial/`).
- `servidores/` — os servidores da bancada como harness
  próprio do instrumento: o GoToSocial pinado
  (`gotosocial/`, com provisionamento determinístico).
- `corpus/` — corpus versionado P1–P4 das rodadas.
- `tests/` — testes do próprio instrumento.
- `harnesses/` — material herdado do `indieinabox`
  (`tests/federation/`): referência de topologia e receitas de
  provisionamento, não o desenho vigente. Higiene feita no
  ticket #2: imagens pinadas por versão e digest, segredos
  fora dos arquivos, inventário na SPEC-001.

Trabalho corrente é guiado pelos tickets deste repo na forja
(#1 fundação, #2 higiene, #3 agente validador, #4 driver,
#5 GoToSocial v1, #6 rodada inaugural, #7 Mastodon, #8
Pixelfed, #9 Misskey, #10 variações, #11 condicional).

Desenvolvido com carinho travesti e rigor de engenharia no ecossistema [lumen.pink](https://lumen.pink).
