# Alpha.3.2a — consulta de resultados por método
Pré-requisito homologado: DTO_Test_Admin incorpora os três campos de regressão; operador removeu atribuição legada, conexão e RunLocalTests aprovados, 32/32 métodos, zero falhas. Nenhum identificador real no Git.
Entrega: consulta GET sob demanda, somente execução terminal de propriedade do operador e Branch acessível, validação da configuração atual e identidade do target. Consulta ApexTestRunResult pelo job e ApexTestResult pelo resultado confirmado. Páginas de até 50 métodos, excluindo IsTestSetup. Falhas e Stack Trace exibidos como texto. Tempo remoto derivado de StartTime/EndTime. Não confundir contagens agregadas com quantidade de linhas recuperadas. Nenhuma gravação adicional de resultados, relatório de cobertura ou snapshot nesta etapa; resultados dependem de retenção remota. Não há alteração de PS/NC/EC/ECA. Testes não dependem mais de DTO_Test_Regression; definição/atribuições de outros usuários não são removidas.
## Homologação
1. Confirmar conexão e RunLocalTests sem reatribuir PS legado.
2. Em execução concluída anterior, clicar Ver resultados e comparar classes/métodos e estados com Apex Test Execution nativo. Conferir duração remota e contagens. A UAT de demonstração tem menos de 50 métodos; navegação multipágina será testada por mocks e posteriormente em org maior.
3. Executar classe de teste com falha conhecida em ambiente de demonstração autorizado (não criar falha em produção), abrir resultado e expandir mensagem/Stack Trace. Não divulgar dados internos fora da org.
4. Fechar e reabrir detalhes; confirmar ausência de nova execução remota. Resultados ausentes/expirados devem informar indisponibilidade, não sucesso fictício.
5. Confirmar regressão de execução individual, histórico, escopo/fase e cobertura solicitada.
Próxima etapa: persistência paginada em Files, verificação de integridade, recuperação de falhas, cobertura com semântica histórica explicitada.
Fontes: https://developer.salesforce.com/docs/platform/api-tooling/references/tooling-objects/tooling-apextestresult.html e https://developer.salesforce.com/docs/platform/api-tooling/references/tooling-objects/tooling-apextestrunresult.html

Homologação funcional: 10/10 critérios aprovados pelo operador, incluindo Stack Trace, consulta de histórico e uso sem PS legado. Evidência visual: 9 classes, 32 métodos, tempo remoto 5 s.
