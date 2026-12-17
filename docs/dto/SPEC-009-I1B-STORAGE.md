# DTO 0.4.0 — I1b armazenamento privado (incremento isolado)

A alternativa A de SPEC-009-I1-SPIKE é implementada em pacote isolado. **Ainda não integrada à aplicação, nem implantada**.

- Objeto interno DTO_SnapshotPage__c (OWD Private; sem aba, sem grants de Permission Set). Lookup por execução. Chave idempotente SHA-256 de execução, slot e ordem; sem sobrescrita.
- Gate público de serviço Apex interno (sem AuraEnabled/REST): DTO_Operate, CRUD/FLS leitura da execução e Branch, consulta Branch USER_MODE, seguida de consulta SYSTEM_MODE restrita à execução vinculada. Escrita somente pelo owner. Digest esperado deve vir de manifesto confiável, não do cliente.
- Métodos/Coverage: slot 0–199, páginas de 1 a 262144 bytes, base64 com chunks de até 64000 caracteres, no máximo 6 chunks. Limites conservadores do incremento; re-paginação futura necessária para payload maior. Integridade: ordem/contagem/chave/digest e recomposição byte a byte. Falhas fechadas, inserção all-or-none.
- Testes sintéticos: mediador cross-user, negativa nativa, Unicode/múltiplos chunks, idempotência, recusa a alteração, isolamento por execução/slot, digest errado e corrupção, página incompleta, limites, negativa do gate sem DTO/Branch. O bypass @TestVisible é exclusivamente para testar a camada de persistência em isolamento; não é acesso funcional autorizado.
- Não contém migração, expurgo, mudança em Files, telas, permission sets nem release 0.4.0 completa. Gates antes de integração: prova positiva com Branch autorizada, revogação, segregação de papéis, volume realista de 3.400 métodos, data storage, escrita em background e migração/reconciliação legada sem perda. Sem acesso ao conteúdo por DTO enquanto essa integração estiver pendente.

## Evidência de validação — 17/12/2026

Sandbox DevSreFeat, PLAN (dry-run, sem deploy real), API 67.0, RunSpecifiedTests.

| Execução | Código | Resultado |
|---|---|---|
| [50105382057](https://github.com/mariojgmaster/YDUQS_FLOSUM_DEVOPS_SRE_APP/actions/runs/50105382057) | I1b inicial | Compilou; quatro testes concluídos e dois erros de testes |
| [50106255670](https://github.com/mariojgmaster/YDUQS_FLOSUM_DEVOPS_SRE_APP/actions/runs/50106255670) | Diagnóstico sintético restrito | Identificou as consultas dos testes nas linhas 97 e 111 |
| [50106863745](https://github.com/mariojgmaster/YDUQS_FLOSUM_DEVOPS_SRE_APP/actions/runs/50106863745) | `23ad2248a673bc11a41d19aa6c80bb73ad69ef74` | **Succeeded** — 6/6 testes, 0 erros de componentes, 0 erros de testes, 0 avisos de cobertura |

Correção: explicitar SYSTEM_MODE para a consulta de fixture de corrupção; verificar CRUD/FLS nativos dos operadores sem executar consulta deliberadamente sem acesso; preservar round trip de múltiplos chunks, testes de integridade e negativas de autorização. Gate Branch também verifica CRUD/FLS antes da consulta USER_MODE.

Issue [#380](https://github.com/mariojgmaster/YDUQS_FLOSUM_DEVOPS_SRE_APP/issues/380); artefato sanitizado `sdoa-safe-report-50106863745`, ID 17140379030. Evidência do runner: `SDOA_M5_PLAN_SUCCEEDED: issue=380 operation=plan real_deploy=false`.

**Gate de persistência isolada I1b: aprovado no dry-run.** Não equivale à aprovação de I1/S2 nem à release DTO 0.4.0. Próximo gate: autorização positiva e revogação real por Branch, capacidade e reconciliação com snapshots existentes. Nenhuma migração, alteração de permission set ou deploy executado.
