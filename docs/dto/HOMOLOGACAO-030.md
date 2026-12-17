# Homologação 0.3.0
1. Abrir dashboard na Branch, confirmar consulta sem novo job remoto. Comparar total, Passed/Failed, taxa, métodos, falhas, tempo local, média/mediana, cobertura solicitada e vínculos distintos com registros conhecidos.
2. Trocar visão e períodos, verificar dados próprios de Branches acessíveis, filtros target/fase/estado/escopo e busca, limpeza, tendência e paginação. Testar período vazio; sem métricas falsas.
3. Exportar histórico CSV e indicadores JSON; conferir filtros, contagens, colunas e UTC. Arquivos devem abrir localmente. Conferir caracteres especiais e proteção contra fórmulas.
4. Reutilizar par Pre/Post homologado; calcular métodos e cobertura, consultar vínculo, exportar JSON e ambos CSVs. Conferir conteúdo integral (não limitado ao filtro visual).
5. Abrir execução arquivada e exportar métodos e cobertura; conferir contagem integral, mensagens/stack traces se disponíveis e dados históricos. Nenhum job novo.
6. Regressão de conexão, execução, arquivamento, retenção, cobertura, comparação e vínculo. Sem nova atribuição de PS. Validar volume real em 0.6.0.
