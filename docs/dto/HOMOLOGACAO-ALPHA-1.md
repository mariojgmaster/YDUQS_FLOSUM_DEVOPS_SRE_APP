# Homologação 0.1.0-alpha.1
1. Atribuir DTO_Test_Admin (admin) e DTO_Test_Operator (RM); acesso Flosum existente necessário.
2. Executar MANUAL-STEP-001 em sandbox escolhida; cadastrar target e ativar.
3. Na Branch, adicionar LWC ou Quick Action. Verificar lista de targets ativos.
4. Testar conexão: identidade correta + Tooling GET 200. Trocar configuração para outra org de teste autorizada com Org ID diferente e confirmar bloqueio antes de Tooling; restaurar. Desativar target e confirmar exclusão da lista.
5. Confirmar operador sem edição do cadastro, admin com edição; usuário sem permissão não pode chamar Apex.
6. Registrar evidências sem segredos. Nenhum teste remoto é disparado na alpha.1. Não homologar RunLocalTests, monitoramento, persistência ou integração pipeline até os incrementos respectivos.
