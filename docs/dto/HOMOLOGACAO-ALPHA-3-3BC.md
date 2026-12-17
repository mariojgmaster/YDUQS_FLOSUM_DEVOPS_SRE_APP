# Alpha.3.3b + alpha.3.3c
Entrega combinada em único manifest. Cobertura agregada capturada em Files privados por página (50 componentes, até 200 páginas, máximo 2 MB por página), com SHA-256 e manifesto independente. Captura automática best effort depois do arquivo dos métodos quando cobertura foi solicitada e a fila permite; opção manual para registros antigos ou retomada. Data da primeira e última leitura, captura não atômica, sem atribuição exclusiva ao job. Uma captura completa por execução, sem sobrescrita. Ausência de registros não equivale a zero. Contagem informa linhas coletadas, não inventário total de Apex. Nenhum POST adicional.
Gestão de armazenamento por execução: contagem de versões referenciadas dos dois manifestos e bytes acessíveis segundo ContentVersion.ContentSize em USER_MODE. Inventário parcial explícito se arquivos indisponíveis. Não equivale à quota total da org. Prazo individual de revisão 0/90/180/365/730 dias, padrão indefinido, base CompletedAt ou CreatedDate. Sem expurgo automático nem manual nesta versão, sem eliminar evidências. Campos internos sem novas permissões; acesso pelo controller existente com autorização, propriedade e Branch. Nenhum PS/credencial no pacote.
## Homologação
1. Nova execução RunLocalTests com cobertura solicitada: após arquivamento de métodos, confirmar captura automática de cobertura. Sem novos jobs Apex remotos.
2. Abrir Ver cobertura histórica e comparar conteúdo e datas com captura, não com uma futura leitura alterada.
3. Abrir execução antiga: captura manual deve ser datada de agora; não atribuir ao job antigo. Repetir solicitação não duplica arquivo completo.
4. Conferir contagem e bytes dos Files privados, reabrir Branch e ler snapshot local.
5. Salvar prazo de 90/180/365/730 dias e indefinido; confirmar persistência, data-base e indicador quando aplicável. Nenhuma exclusão de dados.
6. Confirmar regressões de conexão, RunLocalTests, histórico, cobertura atual e arquivo automático dos métodos. Sem novas atribuições.
7. Testar recuperação de pausa e multipágina em target maior; não remover arquivos reais para testar.
Fontes: https://developer.salesforce.com/docs/platform/api-tooling/references/tooling-objects/tooling-apexcodecoverageaggregate.html e https://developer.salesforce.com/docs/platform/object-reference/references/standard-objects/object-contentversion.html

## Homologação parcial e reconciliação
Operador aprovou 4/4 regressões e 8/8 critérios de cobertura histórica, 7 critérios de armazenamento/retenção pendentes (não classificados como falhas). A execução CI 49954738816 registrou 50 testes sem erros, compilação aprovada e uma advertência de cobertura; não houve deploy efetivo nesse workflow. Evidência do operador não comprova o SHA implantado. Revalidar o pacote completo sem reduzir cobertura, ampliar testes de persistência transacional, lease, retomada e retenção sem exclusão; diagnóstico sanitizado enumera somente nomes de componentes já allowlisted. Não alterar credenciais nem PS. Confirmar seção de armazenamento e retenção depois de deploy confirmado.

Homologação final: 19/19 critérios aprovados pelo operador, incluindo sete critérios de armazenamento/retenção. Action 49959736831 confirmou dry-run e deploy efetivo com 53/53 testes Apex, nenhuma advertência de cobertura; 179 testes executor e 9 Jest aprovados. Commit 154fc896a6025458f54d5e3a9bc79470223d6921.
