# Gate S2 — prova estrita de revogação de Branch

O teste anterior demonstrou equivalência à leitura nativa e revogação da capacidade DTO, mas não garantiu uma Branch efetivamente restrita. DTO_AccessRevocationTest procura uma Branch nativamente inacessível ao operador B e DTO Admin C em amostra de até 200 Branches existentes (IDs apenas, leitura USER_MODE). Concede compartilhamento manual exclusivamente à fixture B, comprova leitura mediada de execução e snapshot sintéticos, mantém negativa para C, remove o share e exige acesso nativo negado e DTO_Operate ainda presente. Em seguida exige negativa de resumo, listagem e página. Todos os usuários, shares, execução e páginas são desfeitos pela transação Apex; não altera a Branch, Profile, OWD, permissões de produção ou credenciais.

Se não houver Branch restrita, o teste falha explicitamente: não declara aprovação por equivalência nem amplia permissões. Um resultado verde prova revogação real no serviço interno, não prova migração de Files legados nem integração operacional cross-owner; ambas continuam gates antes da release. O pacote contém somente classe de teste, sem endpoint nem mudança de autorização operacional.

## Primeira execução
PLAN #431: 8 testes concluídos, 1 falha em stage01ActualBranchSharingRevocationOrNoRestrictedFixture, zero erros de compilação, sem deploy. Como o relatório sanitizado não indica assert/linha, não atribuir causa. Segundo candidato separa setup/CRUD, existência da fixture restrita e concessão/revogação; mesma regra estrita, sem relaxamento.
