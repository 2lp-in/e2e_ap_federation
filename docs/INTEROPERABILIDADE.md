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
| 2026-12-24 | R | GoToSocial 0.22.6 | Archelon 26.12.9 | passa | passa | passa | passa | passa | passa | passa | passa | passa | passa | passa | Run `archelon-gts-ensaio-1` — placar: 11 passam, 0 falham, 0 não suportados. RODADA: SEM FALHAS (exit 0, 2m29s). Passo 1: P1 observável no test server (https://probe.local/users/alice/statuses/01MAN5DAB9W1T5HBWT2D08P3T1). Passo 9: o bloqueio vale — o P3 da bia não chegou ao test server dentro do timeout curto (31s). Pacote de auditoria arquivado no e2e#19 (asset 42, SHA-256 `48bde5b6df3988495545d4ae4e0c7c5de8a8172584034b008192ea4bf1033c6a`), varredura de segredos limpa. |
| 2026-12-25 | R | GoToSocial 0.22.6 | Mastodon 5.0.4 | passa | passa | passa | passa | passa | passa | passa | passa | passa | passa | passa | Run `mastodon-504-gts-ensaio-4` — placar: 11 passam, 0 falham, 0 não suportados. RODADA: SEM FALHAS (exit 0, 3m50s). Passo 1: P1 observável no test server (https://probe.local/users/alice/statuses/01MANVQV25S6JXQ5QFKEAV08DZ). Passo 9: o bloqueio vale — o P3 da bia não chegou ao test server dentro do timeout curto (31s). Pacote de auditoria arquivado no e2e#7 (asset 47, SHA-256 `a837ebce2f0190a8e2aad9133c3bb41ec437c513641214b4e3a5509645a2cfbc`), varredura de segredos limpa. |
| 2026-12-26 | R | GoToSocial 0.22.6 | Pixelfed 0.15.2 | passa | passa | passa | passa | não suportado | não suportado | não suportado | não suportado | não suportado | não suportado | passa | Run `pixelfed-0152-gts-t11` — placar: 5 passam, 0 falham, 6 não suportados. RODADA: SEM FALHAS (exit 0, 5m57s). Passo 1: P1 observável no test server (https://probe.local/users/alice/statuses/01MARCB6HBYFDDT62RHFVZ2V57). Passo 4 não suportado: operação postar não declarada pelo lado b — o post de topo sem mídia não tem superfície no produto (o `storeStatus` recusa com 403 `Empty statuses are not allowed`); os passos 5–9 dependem dessa mesma causa. Pacote de auditoria arquivado no e2e#8 (asset 56, SHA-256 `c6b4d4ec2d2a63c937e361476f20335b33fc8c78110c1a73daa70d1a5cedb6a7`), varredura de segredos limpa. |
| 2026-12-28 | R | GoToSocial 0.22.6 | Misskey 2026.12.0 | passa | passa | passa | passa | passa | passa | passa | passa | passa | passa | passa | Run `misskey-2026120-gts-t6` — placar: 11 passam, 0 falham, 0 não suportados. RODADA: SEM FALHAS (exit 0, 3m12s). Passo 1: P1 observável no test server (https://probe.local/users/alice/statuses/01MAYB8AQ3JB210AK04Y4TEX3S). Passo 9: o bloqueio vale — o P3 da bia não chegou ao test server dentro do timeout curto (30s). Pacote de auditoria arquivado no e2e#9 (asset 68, SHA-256 `24c937fbd3727f3723ebc9bc95936caf29954d685147a82517312d119f5841db`), varredura de segredos limpa. |
