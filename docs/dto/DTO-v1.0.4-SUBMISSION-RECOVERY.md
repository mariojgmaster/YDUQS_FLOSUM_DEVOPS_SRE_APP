# DTO v1.0.4 — recuperação de submissão não confirmada

## Incidente
O POST Tooling pode criar um job e perder a resposta em trânsito. UnknownSubmission preserva o bloqueio; repetir o POST pode duplicar uma execução. Aumentamos o timeout para 90 s em sandbox (85 s em Developer Edition, respeitando o teto cumulativo de callouts). IDs confirmados pela resposta são registrados automaticamente. O timeout não é uma garantia contra perda de resposta.

## Recuperação
Na Branch ou detalhes, o proprietário abre **Recuperar Job**. O DTO consulta candidatos TestRequest por usuário de integração e janela temporal no target previamente verificado. Um único candidato é pré-selecionado, mas não vinculado automaticamente: a API não oferece chave de idempotência/correlação da solicitação. O proprietário deve verificar horário/escopo no target; pode informar ID exato de 15 ou 18 caracteres. A associação valida identidade da org e principal, data, tipo de job, fila Apex, classe exata para RunSpecifiedTests e resumo único quando disponível. Para RunLocalTests, a presença da fila não comprova por si só o escopo completo; confirme-o no target. A recuperação é somente leitura no target; não envia POST nem aborta testes. A execução mantém seu bloqueio, volta a Queued com o mesmo Job ID e retoma monitoramento/arquivamento.

## Registros anteriores
Na ausência de horário e principal persistidos, a pesquisa utiliza CreatedDate e LastModifiedDate dentro de janela limitada e o principal atual. Se a identidade for indisponível, a associação é bloqueada. A recuperação depende da disponibilidade dos registros no target. A alteração de target/credencial/principal, acesso revogado, proprietário divergente, candidato duplicado ou dados inconsistentes bloqueiam a recuperação.

## Homologação
1. Em sandbox, execute uma classe e RunLocalTests normalmente (sem regressão).
2. Em fixture que simule perda de resposta após aceitação remota, confira UnknownSubmission e o bloqueio de duplicidade.
3. Abra Recuperar Job; confira lista, ID exato, confirmação obrigatória e validação contra job de outro usuário, fora da janela ou de outra classe.
4. Vincule o job confirmado (em andamento ou concluído) e confira acompanhamento, resultado, arquivo e cobertura.
5. Recarregue a Branch e os detalhes; não deve existir um segundo POST nem duplicação de resultados.
6. Confira que outros usuários ou usuários sem acesso DTO/Branch não conseguem vincular.
