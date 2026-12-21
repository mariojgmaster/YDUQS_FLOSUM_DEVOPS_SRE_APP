## 1.0.3 — candidate

## v1.0.5 — candidata
- Targets de Produção suportados, aviso informativo não bloqueante e política de elegibilidade unificada.
- Mantém identidade, acesso DTO, Branch, target ativo, e confirmação de RunLocalTests; nenhuma mudança de credenciais/permissões.

## v1.0.4 — candidata
- Timeout de submissão ampliado, ID confirmado pela resposta e diagnóstico sanitizado.
- Recuperação de job existente em UnknownSubmission, com confirmação do proprietário, validação de identidade/escopo e bloqueio de duplicidade; sem novo POST.
- Retomada de monitoramento e arquivamento.
- Polling adaptativo (1s nos últimos cinco), transição terminal, lotes adaptativos de arquivos, auditoria independente e métricas do worker.

## 1.0.2 — candidate
- Reconciliación/Reconciliação independente de resultados individuais, paginação resiliente, auditoria de @TestSetup e retomada por checkpoint. Validação e homologação pendentes.

# DevOps Test Orchestrator — changelog
## v1.0.1 — candidata (validação Salesforce pendente)
- Reconsulta terminal em até três amostras confirmadas antes de finalizar contagens divergentes; mantém CompletedUnverified quando faltar evidência de aprovação.
- Monitoramento rastreável por ID de Queueable, retry progressivo, diagnósticos sanitizados, Finalizer e watchdog agendado por solicitante.
- Recuperação automática e manual do job identificado, sem reenvio de POST; limite de tentativas e preservação do bloqueio de submissão ambígua.
- Retomada de arquivamento e cobertura pelo cursor e lease existentes; páginas já confirmadas não são recriadas.
- Abort opcional confirmado pelo usuário, limitado aos itens ativos do job remoto autorizado. O estado Aborted só é consolidado quando confirmado pelo target.
- Revalidação do progresso terminal na interface; indicação explícita de métodos não contabilizados.
- Testes sintéticos de volume, intermitência, reconciliação, recuperação e cancelamento; inclui a correção de portabilidade do teste de evidências publicada após a v1.0.0.
- Sem alteração de Profiles, Permission Sets, conexões, layout ou regras de autorização DTO.
## v1.0.0
- Componente Salesforce Native recolhido na Branch, formulário expansível, verificação automática de conectividade e progresso, resumo persistido e recuperação de execução.
- Lightning App com Overview, Execuções, Comparações, Code Coverage, Relatórios, Targets e Configurações.
- Resultados agrupados por classe, comparação Pre × Post, cobertura agregada arquivada, relatórios CSV/JSON, filtros em lookup e edição inline do prazo de retenção.
- Histórico concluído compartilhado entre usuários com DTO e acesso nativo à Branch; execução ativa, monitoramento remoto e alterações continuam limitados ao solicitante, conforme o contrato de cada operação.
- Arquivos privados anteriores: disponibilização por ação do proprietário, com verificação de integridade e retomada; sem executar testes novamente.
- Nenhum arquivo é expurgado automaticamente. Nenhuma alteração de OWD, Profile ou de credenciais.
