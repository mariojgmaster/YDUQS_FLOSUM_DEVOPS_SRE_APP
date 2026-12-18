# Instalação e atualização — DTO v1.0.1 (candidata)

## Requisitos
- Org Salesforce com Flosum instalado e objetos Branch, Organisation e Metadata Log disponíveis. Metadata API 67.0.
- Usuário de implantação autorizado, CLI Salesforce instalada e alias da sandbox conferido. Para os testes de integração, pelo menos duas Branches existentes e perfis/Permission Sets compatíveis com o cenário sintético.
- A distribuição **não** contém Named Credentials, External Credentials, segredos, registros de target, dados de execução, páginas Lightning existentes nem metadados gerenciados Flosum.

## Instalação nova (sandbox)
1. Descompacte o projeto; a raiz contém `sfdx-project.json`, `force-app` e o manifesto `manifest/dto-v1.0.1.xml`.
2. Valide o manifesto completo com o administrador e o pipeline corporativo. Execute primeiro dry-run conforme políticas da org; use os testes Apex DTO versionados. Nunca dispense cobertura exigida pelo Salesforce. O pacote completo é referência de distribuição; não presume uma instalação limpa homologada em outra org.
3. Após validação e autorização do destino, implante o pacote em sandbox. Para atualização da v1.0.0, prefira o manifesto delta `manifest/sf-dto-101-resilience.xml` na revisão validada: não sobrescreva Permission Sets que receberam configuração local.
4. Atribua `DTO_Test_Operator` ou `DTO_Test_Admin`, `DTO_Test_Regression` para opções avançadas quando necessário e `DTO_App_Navigation` para navegação. Preserve as permissões nativas Flosum de cada usuário.
5. Configure credenciais de cada target com acesso ao principal concedido por Permission Set **local independente**. Não versionar credenciais nem modificar as conexões Flosum. Siga o Manual Step 001.
6. Na Lightning Record Page da Branch, adicione o DTO Connection Panel e, se desejado, configure a Quick Action DTO Test Connection. Em Set Component Visibility, utilize Custom Permission DTO_Operate = True. Não sobrescreva a página gerenciada existente.

## Smoke test
- RM A executa uma classe em sandbox autorizada; RM B com DTO e Branch visível lê resumo, métodos, cobertura, comparações e exportações quando snapshots completos.
- Usuário sem DTO não lê; remoção de DTO_Operate impede novas leituras. Se uma Branch deixar de ser visível nativamente, seu histórico deixa de ser acessível. Resultados já exibidos ou baixados não podem ser revogados retroativamente.
- Em execução antiga, o proprietário abre detalhes, clica Disponibilizar histórico anterior e acompanha páginas restantes. Outro usuário não pode migrar/consultar remotamente ou modificar a execução. Se o proprietário não tiver mais acesso ao arquivo original, o conteúdo permanece indisponível; não conceder acesso amplo a Files para contornar.
- Verifique exportação CSV/JSON, retenção e operações às quais o usuário está autorizado. O armazenamento compartilhado adiciona consumo de Data Storage; revise a capacidade antes de grandes lotes. Retenção é revisão, não expurgo automático.

## Rollback
Reimplantar o manifesto de atualização da revisão RC homologada, respeitando validação e autorização. Não executar destructive changes e não apagar os arquivos privados originais nem os registros internos de snapshot. Se necessário, desabilitar o Target e remover a permissão DTO via processo aprovado; não mexer na configuração global do Flosum.

## Escopo
Aplicação Salesforce Native; não é pacote gerenciado/2GP nem publicação AppExchange. Implantação em produção exige aprovação e governança próprias.

## Estabilidade v1.0.1
Consulte [homologação e recuperação](DTO-v1.0.1-RESILIENCE.md).
