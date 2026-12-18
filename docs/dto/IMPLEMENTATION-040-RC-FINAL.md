# DTO 0.4.0-RC — acabamento visual e fechamento

## Aceite
- Usuário confirmou homologação funcional da versão 0.4.0 em 17/12/2026. Resta revisão visual dos lookups. Retenção inline e correção de CSV integram o RC anterior; validar download no navegador com LWS.
- Seleção única permanece em campo de largura total com ícone, rótulo e botão de limpar; seleção múltipla conserva campo de busca e apresenta registros selecionados abaixo. Sem alteração nos contratos de dados, filtros, segurança ou validação de target.
- Regressão: 15 suítes Jest DTO deliberadamente selecionadas, com manifesto de implantação limitado a dtoRecordLookup. Nove classes Apex de regressão, inclusive armazenamento e autorização. O spike experimental de leitura privada de Files não é declarado sucesso nem parte da regressão operacional.
- Diagnóstico pós-deploy: relatório sanitizado v2 informa para componentes LWC revisados a categoria do arquivo e se está ausente, se difere em whitespace ou se tem conteúdo distinto. Sem código, caminhos, hashes ou valores recuperados. Não altera equivalência nem autoriza sobrescrever drift.

## Gate de release (em aberto)
- SPEC-009-I1C: comprovar perda efetiva de acesso nativo a Branch em usuário com DTO e acesso inicialmente autorizado. Os perfis disponíveis na DevSreFeat concederam acesso de base; remover somente grant de teste não foi revogação comprovada. Não alterar OWD, perfil, permissões globais ou Files para forçar uma negativa.
- Em particular, S1 não demonstrou leitura de Files privados cross-owner; persistência interna I1b foi provada isoladamente. Integração de leitura compartilhada operacional e compatibilidade legada precisam ser validadas antes de habilitação. Sem claims de histórico compartilhado com base em mock ou teste de armazenamento isolado.
- Não liberar tag estável enquanto gates de autorização e divergências sem causa confirmada permanecerem abertos. Não implantar em produção. 
