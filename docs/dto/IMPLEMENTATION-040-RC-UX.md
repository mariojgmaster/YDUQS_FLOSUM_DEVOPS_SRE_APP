# DTO 0.4.0-RC – revisão UX

- Lookup SLDS reutilizável de seleção única e múltipla; somente opções autorizadas, sem entrada livre de IDs. Busca por nome sem distinção de caixa ou acentos nas opções em memória; organização Flosum consulta o endpoint administrativo existente com debounce e proteção contra respostas fora de ordem. A pesquisa respeita o recorte e a autorização de cada tela. Busca de texto, API Names fornecidos como parâmetros e picklists de domínio fixo não são lookups de registros.
- Seletores de Target, Branch, Solicitante, execução Pre/Post, Metadata Log, execução de cobertura/arquivada e organização Flosum usam lookup. Mantém seleção manual, sonda automática de Target na Branch e dependências entre seletores. O componente suporta multi-select sem alterar a semântica dos formulários existentes.
- Retenção: Edição do prazo na própria célula, salvar/cancelar na linha. Uma linha por vez, Admin apenas; sem alteração de contratos Apex, exclusão automática, permissões ou credenciais.
- RC UX não libera visibilidade cross-owner; a pendência de homologação de I1c permanece. Não constitui liberação de produção.

## Homologação
1. Na Branch, pesquise/seleciona outro target e confirme conectividade; limpe seleção e confira bloqueio de execução.
2. Em Overview, Execuções, Comparações, Code Coverage e Relatórios, pesquise, selecione e limpe registros; confirme filtros dependentes e seleção manual.
3. Targets: Admin pesquisa organizações Flosum pelo nome no lookup, salva vínculo autorizado; RM continua somente consulta e teste.
4. Configurações > Retenção: consulte inventário, clique no lápis, altere e cancele; altere e salve; confirme atualização. RM não pode editar.
