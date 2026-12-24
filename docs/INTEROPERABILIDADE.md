# Interoperabilidade — o histórico das rodadas

A tabela permanente da bancada (SPEC-001, seção
«Pacote de auditoria e tabela»): uma linha por rodada
executada, **acrescentada** pelo executor
(`runner/rodada.sh`) ao fim de cada rodada — nunca
reescrita, nunca editada à mão. A tabela é o resumo; a
prova é o pacote de auditoria de cada rodada
(`rodada-<run_id>/`, arquivado onde a rodada rodou).

Colunas de passo: o veredito da coreografia padrão
(passos 0–10 da SPEC-001) — `passa`, `falha` ou
`não suportado` (este sempre com a justificativa na
nota da linha). Idiossincrasia nomeada entra na nota,
não some.

| Data | Estágio | Test server | SUT | 0 | 1 | 2 | 3 | 4 | 5 | 6 | 7 | 8 | 9 | 10 | Notas |
| --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- | --- |
| 2026-12-24 | R | GoToSocial 0.22.6 | Trama 63f0293 | passa | passa | não suportado | não suportado | não suportado | não suportado | não suportado | não suportado | não suportado | não suportado | passa | Run `trama-gts-inaugural-1` — placar: 3 passam, 0 falham, 8 não suportados. Passo 1: P1 observável no test server (https://probe.local/users/alice/statuses/01MAKBDN5DTBK4ZNCJY9ZNK46F). Passos 2–9 não suportados: operação seguir não declarada pelo lado b (passo 2); os passos 3–9 dependem dessa mesma causa. Pacote de auditoria arquivado no e2e#6. |
