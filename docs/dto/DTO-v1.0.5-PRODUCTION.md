# DTO v1.0.5 — Targets de Produção

O destino identificado como não sandbox (exceto Developer Edition) passa a ser elegível. A classificação vem de Organization na org remota, não do nome do target. Produção exibe aviso informativo sobre o consumo de capacidade, sem confirmação extra; a confirmação já existente de RunLocalTests continua obrigatória.

## Escopo
A mesma política de elegibilidade é usada na verificação, submissão, monitoramento, recuperação, Abort, leitura e arquivamento de resultados e Code Coverage. Target desativado, credencial inválida, identidade divergente, tipo ausente e falta de acesso continuam bloqueados. Sem novas permissões ou metadados de organização. A execução Apex não realiza deploy.

## Homologação
- Verificar target Produção ativo: conectado, aviso, sem bloqueio.
- Executar uma classe previamente autorizada e conferir acompanhamento, conclusão e arquivo/cobertura; RunLocalTests apenas em janela autorizada, com confirmação existente.
- Validar Abort e recuperação de job existente quando aplicável, sem novo POST.
- Trocar target para sandbox: aviso desaparece. Target inativo, org divergente e falta de acesso continuam bloqueados.
