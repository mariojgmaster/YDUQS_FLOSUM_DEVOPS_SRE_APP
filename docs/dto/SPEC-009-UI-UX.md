# SPEC-009 — DTO 0.4.0: experiência nativa Lightning e histórico autorizado

**Status:** especificação técnica consolidada para revisão, após aceite visual integral. Não implementada nem implantada.  
**Data:** 2026-12-17.  
**Base imutável:** commit `38941ce7c8325f678409905ae630781c531d5c5d` (0.3.0).  
**Referência de UX:** wireframes navegáveis DTO 0.4.0, aprovados em 17/12/2026. Dados e estados ilustrativos não são evidências funcionais.  
**Dependências:** SPEC-002, 003, 004, 005 e 008; preserve os contratos homologados. Esta especificação prevalece sobre as restrições de propriedade anteriores apenas nos casos expressamente previstos abaixo.

## 1. Objetivo e fronteiras

A v0.4.0 consolida o DevOps Test Orchestrator como Lightning App independente, com experiência Salesforce Native, mantendo Flosum como origem de contexto (Branch, target cadastrado, Metadata Log) e Salesforce Tooling API como motor de testes. A Branch passa a ser o ponto exclusivo de criação de novas execuções. O App serve à investigação, gestão, comparação e exportação do histórico autorizado.

Não reescrever o runner, substituir autenticação, criar integração automática com pipelines Flosum, alterar DORA Metrics, programar testes, promover deploys, criar gate de release, habilitar execução em produção, expandir escopos de teste, expurgar snapshots, alterar política de paralelismo ou realizar a homologação de carga prevista para 0.6.0. Não adicionar um formato de exportação. A automação Flosum permanece reservada à evolução posterior (0.5.0).

## 2. Aceite visual congelado

Todos os critérios foram aprovados: identidade Salesforce Native; componente recolhido; expansão inline; conectividade automática; feedback das etapas; resumo persistente até dispensa; ocultação para não autorizados; navegação; Overview; Execuções; detalhe individual; agrupamento de métodos; Comparações; Code Coverage; Relatórios; Targets; Configurações; estados de erro, carga e ausência de dados (último item agrega estados).

Não introduzir menu lateral, console workspace, popup/modal de lançamento, seleção automática de target, novas abas principais, abas duplicadas ou dashboard de histórico dentro da Branch. As anotações e controles de dados fictícios do wireframe não pertencem ao produto. Usar SLDS e componentes Lightning base, sem reproduzir o shell global da plataforma.

## 3. Arquitetura da apresentação

### 3.1 Lightning App
App tradicional, navegação padrão Salesforce (não console), com exatamente:
1. Overview;
2. Execuções;
3. Comparações;
4. Code Coverage;
5. Relatórios;
6. Targets;
7. Configurações.

A página individual de execução pertence a Execuções, não é uma oitava aba. Implementar rotas nativas com CustomApplication, CustomTab e bundles LWC; validar se a composição exige FlexiPage do próprio DTO. Usar NavigationMixin e PageReference para links internos. Preferir uma página de detalhe endereçável por ID da execução, com retorno à lista preservando filtros; abrir a partir da Branch em nova aba de navegador, preservando o contexto do Flosum. Testar entrada direta, reload, voltar/avançar, abertura em nova aba e navegação dentro do App. URL é entrada não confiável; não contém credencial, snapshot ou resultado. IDs devem ser validados no backend.

### 3.2 Decomposição
Nomenclatura proposta de bundles, a confirmar contra convenções existentes antes de criar metadata:

| Bundle | Responsabilidade |
|---|---|
| dtoConnectionPanel | Adaptador mínimo para a Branch / Quick Action existente, sem histórico extenso |
| dtoOverview | Indicadores, tendência, alertas operacionais e links filtrados |
| dtoExecutions | Histórico, filtros, ordenação e paginação |
| dtoExecutionDetail | Resumo, Métodos, Code Coverage, Armazenamento |
| dtoComparisons | Seleção do par; resumo; método; cobertura; evidência |
| dtoCoverage | Leitura atual ou histórica explicitamente separadas |
| dtoReports | Catálogo e configuração dos sete relatórios |
| dtoTargets | Administração/consulta de targets e diagnósticos |
| dtoSettings | Geral, Armazenamento, Retenção, Permissões, Diagnóstico |
| dtoExecutionProgress | UI reutilizável de etapas e estado |
| dtoMethodResults | Apresentação agrupada/plana, filtros, paginação e stack trace |
| dtoReportUtils | Preservar utilitários CSV/JSON, neutralização e geração local |

Reutilizar dtoDashboard como base para Overview/indicadores; extrair a lógica das experiências de leitura e comparação do dtoConnectionPanel em módulos sem duplicar contratos. Validar referências de dtoDashboard e Quick Action existentes antes de removê-los: manter adaptadores compatíveis quando houver consumidores. Nenhuma alteração automática de página de Branch gerenciada ou customizada; instalação/visibilidade por procedimento aditivo e somente após verificar o estado remoto.

### 3.3 Design e comportamento
SLDS, base components (card, button, combobox, input, spinner, progress, icon, datatable quando compatível), tokens da plataforma e contraste acessível; foco visível, teclado e texto associado a ícones/estados; mensagens de erro sanitizadas, vazios contextuais e botões de retry. Layout fluido; tabela com scroll horizontal próprio e cabeçalho fixo, sem quebra do workspace. Usar skeleton/spinner apenas durante operações reais; evitar piscar, impedir cliques duplicados, descartar respostas assíncronas antigas e limpar timers/listeners na desmontagem. Dados fictícios jamais são fallback. Não usar números decorativos nem estados de sucesso sem evidência.

## 4. Componente na Branch

### 4.1 Fluxo
- Sem `DTO_Operate` ou sem acesso à Branch: não renderizar título, ações, dados nem disparar consultas DTO. Revalidar em todo endpoint; configurar visibilidade do componente e da Quick Action quando aplicável.
- Estado inicial: título e botão Executar testes. Ao expandir o próprio componente: seleção manual e vazia de Target ativo, fase (Pre-Deployment, Post-Deployment, Standalone), escopo (RunLocalTests ou uma classe específica), coleta opcional de cobertura e confirmação explícita do RunLocalTests.
- Target selecionado: disparar consulta de conectividade automaticamente. Invalidar status anterior ao trocar target; ignorar retorno concorrente de target antigo; impedir Iniciar até confirmação válida para o selecionado. Mostrar ausência de configuração e erro recuperável. Nenhuma conexão no simples carregamento da Branch.
- Envio: confirmar no servidor identidade/tipo da org, permissão, Branch, target ativo, fase, escopo, classe e confirmação antes de persistir intenção. Reutilizar startExecution, não chamar startTest legado para driblar validação. Preservar trava por Org ID, idempotência e política de POST não repetível. Não inferir que conexão bem sucedida autoriza uma org de produção.
- Acompanhamento: usar registro persistido local. Frontend consulta progresso de forma limitada, sem gerar novos jobs nem depender de aba aberta. Atualizar estados reais; desativar monitoramento visual ao sair sem alterar execução remota. Recarregar/voltar à Branch deve recuperar execução própria ativa; não iniciar novamente. Em qualquer divergência, prevalece registro do servidor.
- Na conclusão, resumo local com status de teste, contagens, falhas, duração remota (ou indisponível) e situação real de snapshots; links para etapas e detalhes. Dispensar não exclui, não cancela e não altera a execução. Não dispensar durante etapas em andamento. Manter última execução individual não dispensada, inclusive durante navegação/reload no mesmo navegador. Proposta de persistência exclusivamente de apresentação: armazenar marcador de dispensa por usuário/Branch/execução, sem resultados, tokens ou segredos; recuperar dados sempre do Apex. Sem sincronização cross-device nesta versão. Caso armazenamento local indisponível, manter resumo na sessão e informar limitação.
- Mais de uma execução simultânea visível na Branch por targets distintos: o painel acompanha a execução solicitada pelo usuário; abrir a página Execuções para as demais; caso coexistam execuções próprias ativas, recuperar a mais recente com indicação de outras ativas e link ao App, sem permitir confundir jobs.

### 4.2 Estados independentes
O modelo de UI não deve substituir os valores persistidos de State__c. Mapear os estados efetivos do runner, arquivo de métodos e captura de cobertura separadamente:
| Etapa | Exemplos de feedback |
|---|---|
| conexão | não selecionado; verificando; ok para org conferida; falha, retry |
| solicitação | registro criado; fila; POST sem confirmação (inconclusivo; não repetir) |
| execução | solicitada; em fila; em execução; coleta; Passed/Failed confirmados; pausado; erro operacional; resultado não verificado |
| métodos | não arquivado; arquivando; pausado/incompleto; completo verificado; falha |
| cobertura | não solicitada; aguardando; capturando; incompleta; completa verificada; falha |

Progresso percentual somente com numerador/denominador confiáveis, não extrapolar 100%, sem percentuais inventados. Total desconhecido: spinner e contagem confirmada. Pausa de monitoramento não é cancelamento. Falha de snapshot não altera um Passed para Failed. Falha de teste não é falha de comunicação. Nunca indicar arquivo/cobertura completa sem manifesto íntegro.

## 5. Requisitos das sete abas

### 5.1 Overview
Filtros de período UTC (7/30/90/180/365/730), target, Branch e fase; reutilizar indicadores de SPEC-008, com amostra e denominação corretas: execuções, taxa de aprovação apenas entre Passed/Failed confirmados, contagens por resultado, ativos/pausados, outras, métodos/falhas confirmados, tempo médio e mediano locais com amostra, coleta solicitada, deployments distintos vinculados. Tendência diária e agrupamento por target, atenção operacional filtrada e atividade recente. A taxa sem denominador é N/A. Não somar cobertura heterogênea ou transformar vínculos em total de deploys. Indicadores e arquivos do mesmo recorte autorizado. Consulta sob demanda, não inicia teste remoto.

### 5.2 Execuções
Histórico compartilhado das Branches autorizadas (sem filtro obrigatório de OwnerId). Colunas: execução, Branch, target, fase, escopo, status, métodos, falhas, duração identificada, solicitante e solicitação. Busca, filtros de período/Branch/target/fase/estado/escopo/solicitante, ordenação estável, paginação, limpeza, refresh, CSV integral do filtro. Links à Branch e detalhe. Nenhum botão de novo teste. Usar CreatedBy como solicitante histórico; OwnerId não substitui CreatedBy. Sem resultados: estado vazio legítimo. Sem acesso: mensagem genérica, sem revelar existência de registro.

### 5.3 Detalhe individual (subpágina de Execuções)
Cabeçalho com identificação/estado, métricas e quatro subabas:
- Resumo: timeline e identificadores, origem dos dados, duração remota/local separadas, ações de retomada válidas.
- Métodos: exibição agrupada por namespace/classe, expansível, quantidade/outcome por classe, lista plana opcional, busca por classe/método, filtro de resultado, detalhes de mensagens/stack trace sem HTML interpretado. Preservar todos outcomes suportados, não reduzir Skip/CompileFail/unknown a Pass. Grupos precisam representar o snapshot integral verificado, não apenas a página atualmente carregada. Não trazer stack trace de todas as classes desnecessariamente. Arquivo incompleto, indisponível ou corrompido deve bloquear afirmações integrais e exportação; leitura remota existente somente para contexto permitido e explicitamente rotulada, não usada como substituto silencioso na comparação/exportação.
- Code Coverage: snapshot histórico agregado, componente, tipo, linhas cobertas/não cobertas/total, percentual, janela de captura, indicação N/A e exportação CSV quando íntegro.
- Armazenamento: manifestos, integridade, situação, contagem/bytes acessíveis, revisão de retenção. Não é quota global da org. Admin pode alterar política de revisão; nenhuma exclusão.

### 5.4 Comparações
Selecionar manualmente Branch, target, Pre e Post, sem parear automaticamente. Compatibilidade no backend em toda consulta: mesma Branch, target e Org ID histórico, fase, escopo equivalente (inclusive classe especificada), cronologia, jobs distintos, contagens consistentes, estados terminais confirmados; par incompatível não é comparação. Resumo e deltas Post - Pre; comparar métodos por identidade namespace/classe/método sem inferir igualdade por contagem. Categorias de SPEC-005: nova falha, corrigido, persistente, adicionado, ausente, outras mudanças, sem alteração. Métodos/cobertura exigem respectivos snapshots completos, íntegros e sem duplicatas. Deltas de cobertura por componente em pp, denominador 0/ausência N/A, janela não atômica; não confundir ausência com 0%. Mostrar componente adicionado e ausente sem inferir exclusão real.
Deployment: consulta manual do Metadata Log elegível (mesma Branch/target, log raiz, sucesso concluído entre Pre e Post) via USER_MODE; janela e ambiguidade explícitas; sem candidato, só diagnóstico; confirmação humana e vínculo único imutável/idempotente por Post; rejeitar sobrescrita e vinculação com par diferente. Sem escrita no Flosum. Ausência de outros logs visíveis não comprova exclusividade nem causalidade.
Exportação somente formatos existentes e leitura integral conforme SPEC-008; JSON apenas seções realmente calculadas, nulos explícitos.

### 5.5 Code Coverage
Subabas Atual e Histórica. Atual: escolher target manualmente, consultar Tooling API em operação explícita, apresentar momento e escopo (cobertura agregada, não atribuída a job). Histórica: escolher target e execução autorizada, ler snapshot verificado sem callout. Tabela paginada compacta com busca por componente e tipo classe/trigger, linhas cobertas/não cobertas, total e percentual. Ausência ou total zero não é 0%. Exportação histórica CSV. Não criar captura nova só para abrir a página.

### 5.6 Relatórios
Catálogo aprovado:
| Relatório | Formato |
|---|---|
| Histórico de execuções | CSV |
| Indicadores gerenciais e tendência | JSON |
| Comparação consolidada selecionada | JSON |
| Comparação de métodos | CSV |
| Comparação de cobertura | CSV |
| Métodos arquivados | CSV |
| Cobertura arquivada | CSV |

Configuração dependente do tipo: recorte, par ou execução; checar acesso, integridade, contagem e limites antes de gerar. Sem arquivos parciais silenciosos, sem upload externo, sem novo job, CSV UTF-8 BOM, separador ponto e vírgula, escapes, neutralização de fórmulas, datas UTC; preservar utilitários e LWS Blob download da 0.3.0. Erro, retry e preparação visíveis.

### 5.7 Targets
Listar registros de DTO_TestTarget__c autorizados, incluindo inativos para gestão, com nome, organização Flosum, API Name da Named Credential, Enabled, conectividade e instante da última verificação disponível. RM consulta/testa; Admin cria e edita. Validar CRUD/FLS/share em USER_MODE e relação com organização, formato permitido da NC; sem secrets, tokens, Client ID/Secret, endpoints internos brutos, alterações de ECA/EC/NC ou da conexão Flosum. Não permitir exclusão; desativação impede novos testes, preserva histórico. Teste manual de conectividade é diagnóstico read-only, não inicia testes; distinguir autenticação, identidade e autorização de execução. Proposta: situação e hora da conectividade são resultado da verificação pelo próprio usuário na sessão atual, não uma garantia global nem cache persistente de credenciais; sem consulta automática massiva. Exibir Não verificado quando não houver evidência. Persistência compartilhada de health check não integra a release.

### 5.8 Configurações
Geral (versão, idioma e identidade visual reais), Armazenamento (inventário autorizado, parcial se aplicável), Retenção (política de revisão por execução: 0/90/180/365/730 dias, sem expurgo), Permissões (matriz e capacidade efetiva, sem gerenciamento de atribuições), Diagnóstico (verificações de acesso/estado sanitizadas, sob demanda, sem POST de testes). Admin altera parâmetros previstos; RM consulta. Permissões não podem ser autoatribuídas pelo App.

## 6. Modelo de acesso — requisito crítico

### 6.1 Matriz de capacidades
| Capacidade | Sem DTO | RM (Operator) | Admin |
|---|---:|---:|---:|
| UI DTO e navegação | Não | Sim | Sim |
| Executar pela Branch autorizada | Não | Sim | Sim |
| Consultar histórico de Branches autorizadas, inclusive de outros solicitantes | Não | Sim | Sim |
| Ler métodos, cobertura e armazenamento autorizados | Não | Sim | Sim |
| Comparar e exportar | Não | Sim | Sim |
| Consultar/vincular deployment elegível | Não | Sim | Sim |
| Consultar e testar targets autorizados | Não | Sim | Sim |
| Criar/editar targets | Não | Não | Sim |
| Alterar retenção/configurações previstas | Não | Não | Sim |
| Atribuir permissões, acessar secrets, excluir arquivos ou executar testes em PROD | Não | Não | Não |

Admin não significa acesso universal a Branches. O acesso a Flosum deve continuar governado por permissões/sharing nativos. Acesso histórico não concede conexão remota. Para operações de retomada de processamento remoto, manter a restrição ao solicitante (e acesso a principal/target) da 0.3.0; qualquer retomada assistida por outro RM/Admin exigirá autorização explícita e teste específico posterior. Retenção Admin e vínculo manual de deployment são mutações expressamente previstas para registros de Branches autorizadas, com revalidação transacional.

### 6.2 Análise concreta do legado
- DTO_ExecutionController.readDetailRun/readComparisonPair/resumeMonitoring usam OwnerId, USER_MODE e consultas internas; DTO_DashboardService limita a OwnerId.
- DTO_TestExecution__c é Private. Retirar OwnerId isoladamente não resolve compartilhamento.
- DTO_ResultArchive e DTO_CoverageArchive consultam ContentVersion pelo manifesto e CreatedById do ator atual em USER_MODE; o armazenamento é privado. DTO_DeploymentEvidence também exige OwnerId.
- Ambos os PS existentes usam DTO_Operate; DTO_Test_Admin concede gestão dos targets. DTO_Test_Operator não tem leitura de TestLevel__c, ExecutionPhase__c e CollectCoverage__c no XML da base. DTO_Test_Regression é legado.
- Logo, esta release exige refatoração de autorização, não apenas alteração visual.

### 6.3 Contrato de autorização
Proposta técnica: manter OWD Private, arquivos privados, dois PS existentes e permissões locais de principal independentes. Acrescentar uma Custom Permission administrativa com nome proposto DTO_Administer no PS DTO_Test_Admin (não criar um terceiro PS funcional). Usar DTO_Operate para operador, DTO_Administer + DTO_Operate para ações administrativas; nunca usar nome de Profile, IsAdmin do browser ou apenas botão desabilitado. Conceder somente acesso a novos controllers, tabs e App, e campos de leitura estritamente necessários. Sem ViewAll/ModifyAll, sem Create/Edit/Delete diretos em execução. Reconciliar com Permission Sets reais antes do dry-run, preservando entradas e atribuições locais.
1. Em todo endpoint público validar capacidade, CRUD/FLS da projeção necessária, tipos de IDs, Branch/target/contexto. Consultar acesso à Branch explicitamente WITH USER_MODE, inclusive quando o caller é DTO Admin. Se não autorizado, falhar fechado com resposta sanitizada.
2. Acesso compartilhado à execução precisa de mecanismo restrito à Branch. Preferir compartilhamento nativo se o vínculo e revogação puderem acompanhar sharing Flosum sem ampliar acesso. Caso o modelo de lookup/Files não forneça acesso derivado seguro, usar serviço interno de leitura mediada, explicitamente revisado, com escopo apenas aos IDs de Branch já autorizados em USER_MODE; consultas elevadas em classe isolada, sem acesso direto pelo cliente, campos allowlisted, proteção CRUD/FLS, limite/paginação e rechecagem em cada página. O mesmo predicado vale para contagens/indicadores, seleção de pares, relatórios e deep links. Não disponibilizar dados de outras Branches nem mesmo em contagens, mensagens ou buscas.
3. Snapshots compartilhados: contrato proveniente exclusivamente da execução autorizada e manifesto armazenado; nenhuma URL de arquivo, ContentVersion ID arbitrário ou consulta genérica pelo cliente. Verificar integridade, tamanho, SHA-256, contagens, cursores e identidade antes de projetar páginas. Não alterar visibilidade de Files globalmente. Confirmar com spike em sandbox se a leitura interna privada autorizada funciona na plataforma; se falhar, projetar alternativa nativa com revogação e testar antes de liberar. A falha nesse gate bloqueia o compartilhamento de snapshots e a release; não recorrer a Query All Files, View All ou compartilhamento público.
4. Para consulta atual/callout, verificar target ativo, permissão de acesso ao registro e principal, Org ID e edição permitida novamente. O motor permanece restrito a sandbox/Developer Edition. Histórico local não precisa de NC ativa do leitor. Não expor CredentialSnapshot__c, manifesto bruto, tokens ou IDs de arquivo na projeção.
5. Para vínculo e retenção, revalidar permissão e Branch imediatamente antes de DML transacional; lock do registro, tipos/IDs e regras de imutabilidade; DML restrito aos campos internos especificados. Registrar ator e instante sem dados sensíveis e sem alterar OwnerId histórico. Se a evidência já persistida não tem auditoria suficiente, adicionar informação interna mínima por formato compatível ou mecanismo de histórico revisado.
6. Teste funcional concreto A/B/C: A e B operadores com acesso à mesma Branch, C sem acesso; B deve ler e comparar execuções de A, C não deve obter dados via lista, overview, URL direta, cursor, ID adulterado, exportação ou cache. Revogar acesso de B e revalidar próxima consulta/exportação. Admin sem acesso à Branch não pode contornar regra. Usuários sem DTO não podem abrir UI nem invocar Apex. Operador não cria target/altera retenção.

**Gate de arquitetura:** spike de acesso compartilhado (registros e Files privados e legados) e revisão do delta de PS precedem implementação das telas dependentes. Não considerar acesso compartilhado entregue apenas por mocks. Resultado deve documentar mecanismo escolhido e prova de revogação, sem credenciais/IDs reais em Git.

## 7. Backend, contratos e dados

Manter os controllers atuais como fachada compatível e serviços especializados pelos domínios. As assinaturas novas abaixo são contratos propostos, não APIs existentes. Definir DTOs explícitos (campos allowlist, sem SObject expandido com markup/segredos), paginação bounds, erro sanitizado, nullable para indisponível. Evitar duplicar início de execução ou motor de coleta.

| Operação | Reutilização / mudança |
|---|---|
| getCapabilities / authorizeBranch | serviço único novo: capacidades e acesso nativo |
| listTargets / testConnection | DTO_ConnectionController, estender projeção autorizada e diagnóstico; manter validação |
| startExecution / resumeMonitoring | DTO_ExecutionController; preservar proteção/idempotência e owner para retomada |
| listVisibleRuns / getRun / dashboardPage | serviço paginado, adaptar DTO_DashboardService e projeção de CreatedBy + estado das etapas |
| executionDetails / archiveStatus / archiveExecution | reutilizar DTO_ResultArchive e leitura mediada íntegra; mutação conforme autorização |
| coveragePage / historicalCoveragePage / captureCoverage | reutilizar DTO_CoverageArchive, permitir escolha manual independente de contexto de Branch para leitura atual após validar target; não confundir leitura remota com histórica |
| snapshotManagement / saveRetention | inventário autorizado e admin-only no servidor |
| compareExecutions / compareMethodIndex / compareCoverageIndex | reutilizar validação e algoritmos de SPEC-005, adaptar seleção ao recorte autorizado |
| deploymentCandidates / associateDeployment | DTO_DeploymentEvidence; USER_MODE em Flosum, vínculo único e auditoria |
| list / create / update targets | admin com CRUD/FLS e campos permitidos; sem DELETE |
| export | geração local, mesma fonte/recorte autorizado, sem endpoints remotos de exportação |

Não alterar tipos ou semântica existentes dos campos de execução ou dos manifestos. Manter compatibilidade com execuções legadas sem fase/escopo/snapshot; não fabricar histórico. Novos dados persistentes somente após necessidade demonstrada e delta explícito; UI não requer novas tabelas de resultados. Estado de conectividade da sessão e estado de expansão/dispensa são de apresentação, não estados do job. Preservar limites existentes: dashboard 50 por página e máximo 5.000 examinados por recorte, reduzir período se excedido; snapshots 200 páginas/10.000 itens, 2 MB por página conforme contrato do arquivo, proteção de heap, 15 milhões de caracteres de células por exportação. Não ampliar até homologação de volume. Listagens e agrupamentos escalonados, busca/ordenação determinísticas; não carregar milhares de linhas DOM. Para seleção de pares, incluir histórico autorizado paginado e não somente últimas 20 da Branch.

## 8. Sequência incremental

Implementar em branch de feature separada desta especificação, a partir da base aprovada, com checkpoints e testes por incremento. Os incrementos abaixo não implicam deploy automático.

| Incremento | Escopo | Critério de passagem |
|---|---|---|
| 0.4.0-I1 | Spike de Branch/Files, autorização comum, matriz/PS, projeções, compatibilidade de registros legados | Cenários A/B/C, revogação e delta aditivo revisados |
| 0.4.0-I2 | Branch recolhida, formulário inline, conexão automática, estados e deep link | Sem POST no load/troca; mock de concorrência; resumo e dispensa |
| 0.4.0-I3 | Lightning App, abas, Overview e Execuções | Navegação, filtros consistentes, dados compartilhados e sem vazamentos |
| 0.4.0-I4 | Página individual, agrupamento/plana, cobertura histórica e armazenamento | Arquivo verificado e tratamento de estados independentes |
| 0.4.0-I5 | Comparações, Code Coverage e Relatórios | Reutilização dos sete relatórios, par e evidências sem regressão |
| 0.4.0-I6 | Targets, Configurações, acessibilidade e regressão completa | Admin/RM, dados reais, ausência de segredos, fidelidade aos wireframes |
| 0.4.0-RC | Manifesto mínimo, revisão de permissões, dry-run, deploy controlado e aceite | Gates da seção 9 e homologação da seção 10 |

## 9. Governança de release
- Manter API 67 do DTO da base; validar compatibilidade dos novos tipos de metadata e versão do projeto antes de conversão. Isolar DTO dos demais recursos e do Flosum.
- Criar manifest incremental `sf-dto-040.xml` (ou submanifests se PS/revisão exigirem), catalogar componentes e testes efetivamente criados no executor CI; não cadastrar pacote reviewed antes de revisão. Tipos previstos: ApexClass, LightningComponentBundle, CustomApplication, CustomTab, CustomPermission, PermissionSet; FlexiPage e campos apenas se necessários e exclusivamente DTO. Sem destructiveChanges; não publicar arquivos/credenciais/dados internos.
- Preservar PS local de External Credential. Para PS versionados, recuperar versão real, mesclar apenas grants aprovados, verificar que o restante é idêntico, reconferir drift antes do deploy e comparar pós-deploy. Se não for possível provar preservação, bloquear. Reusar padrão seguro do incremento alpha.3.1, sem presumir igualdade com XML Git. Nenhuma ampliação de principal, alteração de Profile, ECA, NC, EC ou configuração Flosum.
- Testes Apex com mocks de HTTP e sem novos POST reais; Jest componentes, utilitários e cenários de corrida, regressão do executor e manifesto. Registrar cobertura real do package e resultado integral; nenhuma falha ou alerta não analisado. Dry-run no ambiente de desenvolvimento autorizado com commit imutável; deploy real somente após autorização explícita para alvo/pacote/commit e gates existentes. Não distribuir para PROD.
- Após deploy: conferir comparação metadata/PS e credenciais, navegação e acesso; homologar conforme roteiro. Rollback com fonte anterior e preservação de dados/credenciais, sem destructive automático ou sobrescrever PS reais. Nunca rerodar POST/deploy com estado incerto.

## 10. Homologação funcional (mínimo)
| Caso | Resultado esperado |
|---|---|
| H01 Lightning App | 7 tabs na ordem aprovada; navegação nativa, sem tab extra de detalhe |
| H02 Sem DTO | componente escondido, App sem acesso, URL/manipulação Apex negados |
| H03 Branch recolhida | apenas título e botão, sem histórico ou callout inicial |
| H04 Formulário | target manual, validação automática, descartar respostas antigas, retry, fase/escopo obrigatórios, confirmação RunLocalTests |
| H05 Restrições motor | identidade divergente/produção/inativo/sem principal bloqueados; duplicidade e POST ambíguo não repetidos |
| H06 Timeline | fila, progresso conhecido/desconhecido, arquivo/cobertura, recuperação após fechar/reabrir |
| H07 Feedback | Passed, Failed, Paused, Inconclusivo, falha de arquivo/cobertura independentes; resumo até dispensa; detalhes nova aba |
| H08 Visibilidade cruzada | A e B mesma Branch, histórico/métodos/cobertura/compare/export comuns; C e Admin sem Branch bloqueados; revogação efetiva |
| H09 Overview | totals, taxas, amostra, UTC, filtros e target, alertas com links; vazio sem dados fictícios |
| H10 Execuções | busca, filtro solicitante, paginação, ordenação estável, links; CSV consistente |
| H11 Detalhe | grupos por namespace/classe, expandir/recolher, lista plana, busca, outcomes/trace e contagem íntegra |
| H12 Snapshot negativo | ausente, incompleto, corrupto, arquivo inacessível, cursor adulterado; sem falso sucesso/export parcial |
| H13 Comparação | par válido/incompatível, seis classificações principais + outras mudanças, diferenças pp, N/A, cronologia |
| H14 Deployment | sem/um/múltiplos candidatos e ambiguidade; vínculo manual e imutável; zero DML Flosum |
| H15 Code Coverage | atual vs histórica, target manual, timestamps, ausência vs zero, nenhum job de teste |
| H16 Relatórios | sete tipos, CSV/JSON integrais, BOM/escapes/injeção fórmula, falha de limite/arquivo, sem upload |
| H17 Targets | RM consulta/testa mas não muta; Admin cria/edita/desativa; preservação dos grants e NC local |
| H18 Configurações | Admin-only retenção e ajustes, RM leitura; revisão sem exclusão, inventário não quota |
| H19 UX | todos estados aprovados, teclado/foco/contraste, largura desktop e scroll, longas mensagens e classes |
| H20 Regressão | registros e snapshots pré-0.4; mesmas permissões válidas, integração de teste, comparação/exports 0.3; sem mudanças em DORA/Flosum |

Testes com dados reais devem usar somente targets de desenvolvimento previamente autorizados, sem disparar RunLocalTests a partir de CI ou durante visualização. Evidências privadas: resultados reais de dry-run/deploy, roundtrip de PS, testes dos 3 perfis/capacidades e aceite do RM. A homologação visual já encerrada não equivale ao aceite funcional.

## 11. Pendências técnicas antes da implementação
1. Confirmar comportamento efetivo de compartilhamento por Branch e de leitura de Files privados via spike isolado. Não é validação concluída.
2. Validar a integração de deep-link, visibilidade do App/tabs e da Branch em Lightning Experience de destino, sem sobrescrever páginas.
3. Verificar Permission Sets efetivos e acesso dos RMs a campos regression; estabelecer mudanças aditivas e evitar sobrescrita.
4. Decisões de implementação propostas sem instrução explícita: nomes dos bundles/Custom Permission, marcador de dispensa por navegador e verificação de target limitada à sessão, retomada remota limitada ao solicitante. Se o produto exigir persistência cross-device ou retomada por outro operador, registrar requisito antes de implementar.

## 12. Referências técnicas
- Salesforce: navegação Lightning — https://developer.salesforce.com/docs/platform/lwc/guide/use-navigate.html
- Salesforce: PageReference / componentes endereçáveis — https://developer.salesforce.com/docs/platform/lwc/guide/use-navigate-basic.html
- Salesforce: Apex security e API 67 — https://developer.salesforce.com/docs/platform/lwc/guide/apex-security
- Salesforce: sharing e modos de operação — https://developer.salesforce.com/docs/platform/apex-dev/references/apex-dev/apex-security-sharing-chapter.html
- Contratos anteriores: SPEC-002-Autenticacao, SPEC-003-Execucao, SPEC-004-Persistencia, SPEC-005-Comparacao, SPEC-008-Dashboard; HOMOLOGACAO-030.
