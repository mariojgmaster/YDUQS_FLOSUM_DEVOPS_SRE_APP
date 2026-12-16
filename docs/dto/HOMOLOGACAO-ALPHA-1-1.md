# Homologação 0.1.0-alpha.1.1 — Target layout
A evidência visual da alpha.1 mostrou LWC disponível e ausência esperada de targets, mas o formulário New exibia apenas Name e Owner. Acrescentar explicitamente os três campos ao layout padrão DTO Test Target Layout, sem editar páginas/objetos Flosum nem perfis. Operação restrita a layout, sem alteração Apex, NoTestRun.
1. Recarregar DTO Test Targets e clicar New.
2. Conferir Target Name, Flosum Organization, Named Credential API Name, Enabled, Owner.
3. Salvar um cadastro somente após identificar o target real e configurar credenciais; manter Enabled desmarcado até completar a preparação.
4. Se o formulário continuar sem os campos, conferir a atribuição de Page Layout do perfil em Object Manager; nenhuma alteração de perfil foi incluída neste pacote.
5. Não considerar conexão remota homologada antes de testar o target configurado.
