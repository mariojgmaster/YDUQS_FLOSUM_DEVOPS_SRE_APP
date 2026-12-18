# DTO 0.4.0-RC — acabamento visual e fechamento

## Aceite
- Usuário confirmou homologação funcional da versão 0.4.0 e, posteriormente, homologou o restante do RC, incluindo acabamento dos lookups. Retenção inline e correção de CSV integram o RC anterior; o aceite geral do usuário encerra a homologação funcional/visual do RC, sem evidência individual adicional de download observada pelo agente.
- Seleção única permanece em campo de largura total com ícone, rótulo e botão de limpar; seleção múltipla conserva campo de busca e apresenta registros selecionados abaixo. Sem alteração nos contratos de dados, filtros, segurança ou validação de target.
- Regressão: 15 suítes Jest DTO deliberadamente selecionadas, com manifesto de implantação limitado a dtoRecordLookup. Nove classes Apex de regressão, inclusive armazenamento e autorização. O spike experimental de leitura privada de Files não é declarado sucesso nem parte da regressão operacional.
- Diagnóstico pós-deploy: relatório sanitizado v2 informa para componentes LWC revisados a categoria do arquivo e se está ausente, se difere em whitespace ou se tem conteúdo distinto. Sem código, caminhos, hashes ou valores recuperados. Não altera equivalência nem autoriza sobrescrever drift.

## Gate de release (em aberto)
- SPEC-009-I1C: comprovar perda efetiva de acesso nativo a Branch em usuário com DTO e acesso inicialmente autorizado. Os perfis disponíveis na DevSreFeat concederam acesso de base; remover somente grant de teste não foi revogação comprovada. Não alterar OWD, perfil, permissões globais ou Files para forçar uma negativa.
- Em particular, S1 não demonstrou leitura de Files privados cross-owner; persistência interna I1b foi provada isoladamente. Integração de leitura compartilhada operacional e compatibilidade legada precisam ser validadas antes de habilitação. Sem claims de histórico compartilhado com base em mock ou teste de armazenamento isolado.
- Não liberar tag estável enquanto gates de autorização e divergências sem causa confirmada permanecerem abertos. Não implantar em produção. 

## Evidências obtidas — 17/12/2026 (America/Sao_Paulo)
- PR #426: merge `b622d7c1f3e7e8bff52d9831c54600e12e39bb7b`; verificações M4 Policy e GitGuardian aprovadas.
- PLAN #427: [run 50192942286](https://github.com/mariojgmaster/YDUQS_FLOSUM_DEVOPS_SRE_APP/actions/runs/50192942286), 72/72 Jest em 15 suítes, 96/96 Apex, zero erros e alertas de cobertura.
- DEPLOY #428: [run 50193307157](https://github.com/mariojgmaster/YDUQS_FLOSUM_DEVOPS_SRE_APP/actions/runs/50193307157), sucesso real confirmado; manifesto fixado ao único bundle alterado. 96/96 Apex e zero erros de componentes/testes/coverage.
- COMPARE #430: [run 50193743456](https://github.com/mariojgmaster/YDUQS_FLOSUM_DEVOPS_SRE_APP/actions/runs/50193743456); artefato sanitizado 17179919481: seis de oito bundles iguais pelo comparador, incluindo dtoRecordLookup. Dois JS (dtoDashboard, dtoOverview) diferem apenas por whitespace segundo comparação diagnóstica; não provar identidade semântica nem raw byte equality, e não sobrescrever por tentativa. Nenhuma divergência não-whitespace reportada.
- CSV: testes Jest confirmaram MIME application/octet-stream, extensão .csv, BOM e JSON preservado; download no Lightning real não observado neste ciclo (sem sessão Salesforce visível no navegador disponível).
- Autorização: PLAN #431 rejeitado por uma falha no teste estrito, zero erros de componente. Não houve deploy. Diagnóstico isolado em novo candidato, sem liberar histórico cross-owner.

- Segundo PLAN de segurança #433, [run 50194400711](https://github.com/mariojgmaster/YDUQS_FLOSUM_DEVOPS_SRE_APP/actions/runs/50194400711): setup/CRUD ok, existência de Branch estritamente restrita e revogação real falharam, 9 testes concluídos e 2 falhas, zero erros de componente. Sem deploy do pacote de segurança; release estável bloqueada. Ver RC-BRANCH-REVOCATION.

### Checklist de saída
- [x] Aceite funcional geral informado pelo usuário.
- [x] Ajustar lookup single/multi e implantar RC na sandbox.
- [x] Regressão integral automatizada 15 suítes Jest e 9 classes Apex operacionais.
- [x] Investigar dívidas de comparação com resultado sanitizado (whitespace-only nos dois JS).
- [x] Consolidar README, documentação de UX, testes e evidências.
- [x] Aceite geral do RC pelo usuário, após revisão dos lookups, retenção inline e correção CSV; evidência automatizada conforme acima.
- [ ] Opcional, não impeditivo: configurar visibilidade nativa do componente na Flexipage da Branch por Custom Permission `DTO_Operate = true`, para evitar espaço residual do contêiner para usuários sem DTO. A página não é versionada no repo; nenhum deploy de Flexipage foi realizado. Preservar os gates de segurança do LWC e servidor.
- [ ] Gate de revogação nativa efetiva por Branch, integração cross-owner dos endpoints e compatibilidade de snapshots/Files legados (sem permissões amplas).
- [ ] Aprovar fechamento após gates e gerar release/tag v0.4.0. Não executar PROD.

### Fechamento de homologação
O aceite geral não modifica o requisito de histórico compartilhado ou o gate de revogação nativa. A release estável permanece aguardando decisão sobre completar esse requisito na 0.4.0 ou adiá-lo formalmente, mantendo o histórico restrito ao proprietário.

## Encerramento na v1.0.0
O usuário confirmou Branches abertas e aprovou validar paridade de acesso nativo efetivo e revogação DTO, sem alteração de sharing. O histórico compartilhado e a migração owner-only foram implementados e passaram 97/97 Apex e 74/74 Jest com deploy real. A prova estrita de revogação por share não foi simulada nem declarada aprovada. Consulte [RELEASE-1.0.0.md](RELEASE-1.0.0.md).
