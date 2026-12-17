# DTO v0.4.0 — I3 Lightning App

- I2 monitoramento homologado pelo usuário; I3 entrega Lightning App tradicional, Overview e Execuções.
- Sete abas nativas na ordem aprovada. As cinco restantes são reservadas para I5/I6, sem dados fictícios.
- Nova entrada Apex sem Branch inicial obrigatória; mantém acesso custom permission, USER_MODE e propriedade do registro. Visibilidade compartilhada continua bloqueada até homologação I1c de revogação.
- Atribuir Permission Set DTO App Navigation apenas aos operadores/admins autorizados, em conjunto com os Permission Sets funcionais existentes (nenhuma atribuição automática).
- Overview: 12 indicadores, tendência, atenção, resultados por target, recentes e filtros. Execuções: histórico filtrado/paginado, ordenação, solicitante e exportação CSV/JSON com nova leitura autorizada antes da exportação. O tempo da listagem é de orquestração local; tempos remotos ficam nos detalhes de execução. Links reutilizam o workspace até I4.
- Homologar App Launcher, ordem das abas, filtros, comparação com histórico de Branch, abrir execução, paginação, exportar CSV/JSON, negar usuários sem DTO; regressão do fluxo I2.
