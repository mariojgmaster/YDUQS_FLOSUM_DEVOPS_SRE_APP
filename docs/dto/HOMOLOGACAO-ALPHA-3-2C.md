# Alpha.3.2c — cobertura agregada atual
Consulta sob demanda do target selecionado na Branch via GET Tooling API, ApexCodeCoverageAggregate. Identidade verificada, Branch acessível e target ativo, sandbox ou Developer Edition. Sem POST nem alteração de permissões. Páginas de até 50 registros, classe/trigger, linhas cobertas/não cobertas/total e percentual calculado por componente. Denominador zero: N/A. Sem inferir 0% para componentes ausentes. Cada página é uma leitura atual, não um snapshot consistente entre páginas; a hora exibida é a da consulta, não da execução dos testes.
A cobertura agregada inclui contribuições de outros testes. ApexCodeCoverage identifica classe/método de teste, mas não tem vínculo exclusivo ao Job ID; a opção Store Only Aggregate Code Coverage pode impedir detalhes por método. Não exibir estes valores como cobertura de um job, nem garantia de validação Metadata API. Nesta entrega não há captura histórica de cobertura, associação por método, inventário de componentes ausentes nem cálculo de cobertura global. A captura temporal antes/depois será implementada separadamente. A permissão View Setup and Configuration é exigida no target pela API; não ampliar automaticamente acesso.
## Homologação
1. Recarregar Branch, confirmar conexão e execução individual/RunLocalTests anteriores.
2. Selecionar target e clicar Ver cobertura atual. Conferir classe/trigger e números contra SELECT ApexClassOrTrigger.Name, NumLinesCovered, NumLinesUncovered FROM ApexCodeCoverageAggregate na Tooling API.
3. Conferir cálculo de percentual; zero linhas cobertas com linhas executáveis deve resultar 0%, denominador zero deve resultar N/A.
4. Conferir aviso de escopo atual, data da consulta, ausência de novo Job Apex e navegação se houver mais de 50 linhas.
5. Fechar cobertura, trocar target e verificar que dados anteriores desaparecem.
6. Verificar histórico de métodos e snapshots arquivados; nenhuma nova permissão necessária se o principal já possuir View Setup and Configuration.
Fontes: https://developer.salesforce.com/docs/platform/api-tooling/references/tooling-objects/tooling-apexcodecoverageaggregate.html
https://developer.salesforce.com/docs/platform/api-tooling/references/tooling-objects/tooling-apexcodecoverage.html

Homologação funcional: 12/12 critérios aprovados pelo operador, incluindo comparação de cobertura com o target, regressões do histórico e snapshots e ausência de novas atribuições. Evidência visual confirma percentuais calculados e componente de cobertura zero. Nenhum identificador de cliente no Git.
