# DTO 0.4.0 — I1b armazenamento privado (incremento isolado)

A alternativa A de SPEC-009-I1-SPIKE é implementada em pacote isolado. **Ainda não integrada à aplicação, nem implantada**.

- Objeto interno DTO_SnapshotPage__c (OWD Private; sem aba, sem grants de Permission Set). Lookup por execução. Chave idempotente SHA-256 de execução, slot e ordem; sem sobrescrita.
- Gate público de serviço Apex interno (sem AuraEnabled/REST): DTO_Operate, CRUD/FLS leitura da execução e Branch, consulta Branch USER_MODE, seguida de consulta SYSTEM_MODE restrita à execução vinculada. Escrita somente pelo owner. Digest esperado deve vir de manifesto confiável, não do cliente.
- Métodos/Coverage: slot 0–199, páginas de 1 a 262144 bytes, base64 com chunks de até 64000 caracteres, no máximo 6 chunks. Limites conservadores do incremento; re-paginação futura necessária para payload maior. Integridade: ordem/contagem/chave/digest e recomposição byte a byte. Falhas fechadas, inserção all-or-none.
- Testes sintéticos: mediador cross-user, negativa nativa, Unicode/múltiplos chunks, idempotência, recusa a alteração, isolamento por execução/slot, digest errado e corrupção, página incompleta, limites, negativa do gate sem DTO/Branch. O bypass @TestVisible é exclusivamente para testar a camada de persistência em isolamento; não é acesso funcional autorizado.
- Não contém migração, expurgo, mudança em Files, telas, permission sets nem release 0.4.0 completa. Gates antes de integração: prova positiva com Branch autorizada, revogação, segregação de papéis, volume realista de 3.400 métodos, data storage, escrita em background e migração/reconciliação legada sem perda. Sem acesso ao conteúdo por DTO enquanto essa integração estiver pendente.
