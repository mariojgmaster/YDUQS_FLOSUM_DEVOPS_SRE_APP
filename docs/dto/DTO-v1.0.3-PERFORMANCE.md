# DTO v1.0.3 — Performance e resiliência

- Polling em foreground: pequeno (<500 métodos) 5s, grande 20s até 70%, 10s até 90%, 5s acima de 90%, 3s nos últimos 50 de uma execução grande; 1s nos últimos cinco independentemente do tamanho. Backoff de 15s em indisponibilidade; agendamento depois da resposta, nunca consultas sobrepostas.
- Ao observar estado remoto terminal, para de consultar progresso remoto pelo painel e acompanha o estado local. Encerramento remoto não equivale a aprovação. Contadores divergentes mantêm uma reconsulta de segurança (duas amostras no total) antes da auditoria; não se elimina a verificação independente. A cadência de Queueable server-side é independente da interface.
- Coleta em até quatro páginas lógicas de 50 resultados no mesmo Queueable. Identidade do target e resumo verificados uma vez por worker; todas as consultas antes do DML; cursor, lease, SHA-256, arquivos privado e compartilhado conservados. Heap, CPU, callouts e tempo delimitam o lote; erro/limite reduz lote subsequente a uma página e evidência a 200.
- Auditoria de métodos e @TestSetup permanece independente, com consultas de até 600 registros leves por worker. Não se confunde total agendado com métodos arquivados ou aprovados.
- Métricas no manifesto: workerCount, workerElapsedMs, lastWorkerMs e lastWorkerAt. Progresso de arquivamento exibido pelos registros locais confirmados. Compatível com manifests v1/v2 existentes.
- Limite atual: até 10.000 métodos, 200 páginas; a capacidade real depende dos payloads e limites do Salesforce. Testes simulados não constituem benchmark produtivo. Nenhuma alteração em credenciais, acesso, Profiles ou Permission Sets.

## Homologação
1. Rodar RunLocalTests e observar 20/10/5/3/1s no painel (intervalo após resposta).
2. Verificar job encerrado sem falso alerta; recuperação após fechar/reabrir a Branch e Abort durante execução.
3. Conferir progresso, documentos e cobertura; comparar quantidade/outcomes com Target, incluindo falha real e @TestSetup.
4. Medir duração do arquivamento versus v1.0.2 para execução equivalente, incluindo tempo de fila. Testar 6.000 e, se disponível em target autorizado, 10.000 métodos.
