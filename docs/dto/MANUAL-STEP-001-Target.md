# MANUAL STEP 001 — Configurar target para execução Apex remota
Versão 1.1 | Aplicar por ambiente, primeiro em sandbox | Sem pacote de metadados no target
Objetivo: permitir que a org central Flosum consulte a Tooling API e posteriormente execute testes Apex via OAuth 2.0 Client Credentials. Não alterar configurações de deploy nem rodar LocalTests neste passo.
Pré-requisitos: autorização do administrador, usuário de integração ativo/licenciado, My Domain e Org ID do ambiente conferidos. Não usar credenciais de produção em sandbox.

## A. Org de destino
1. Setup > Permission Sets > New. Label: DTO Test Integration; API Name: DTO_Test_Integration. Em System Permissions habilitar API Enabled e View Setup and Configuration. Atribuir ao usuário de integração. Não conceder Author Apex, View All Data ou Modify All Data por padrão; caso a POC de POST retorne falta de permissão, registrar endpoint/status, confirmar necessidade com admin e conceder apenas a permissão necessária. A permissão do GET não prova permissão do POST.
2. Setup > App Manager ou External Client Apps Manager > New External Client App. Label: DevOps Test Orchestrator; API Name: DevOps_Test_Orchestrator; Distribution State: Local; Contact Email: responsável da integração. Habilitar OAuth, scope Manage user data via APIs (api), Enable Client Credentials Flow; salvar. Se a tela exigir callback, usar valor HTTPS administrativo aprovado, não usado pelo fluxo. Não ativar outros fluxos desnecessários.
3. External Client Apps Manager > app > Edit Policies. Habilitar Client Credentials Flow, selecionar Run As (usuário de integração). Salvar. Preservar políticas corporativas de sessão, IP e acesso.
4. Em OAuth Settings obter Consumer Key e Consumer Secret. Transferir diretamente para o Setup da org central; não incluir em ticket, evidência, Git, chat ou captura de tela.
5. Setup > Apex Test Execution > Options: verificar Disable Parallel Apex Testing desmarcado; se exigir mudança, obter aprovação e registrar estado anterior/posterior. Não alterar outras opções.

## B. Org central Flosum (complemento administrativo)
1. Confirmar registro Flosum Organisation correspondente ao target e Org ID. Se ausente, cadastrar pelo mecanismo suportado do Flosum, sem alterar conexão existente.
2. Setup > Named Credentials > External Credentials > New: Label DTO [Target] Auth; API Name DTO_[TARGET]_Auth; OAuth 2.0; Client Credentials with Client Secret Flow; Identity Provider URL https://<MY_DOMAIN_TARGET>/services/oauth2/token; Scope vazio (api na ECA); manter envio no header inicialmente. Criar Named Principal DTO_Principal, sequência 1, Client ID e Client Secret da ECA.
3. Named Credentials > New: Label DTO [Target]; API Name DTO_[TARGET]; URL https://<MY_DOMAIN_TARGET> (sem path); External Credential criada; Enabled for Callouts; Generate Authorization Header habilitado. Não criar Remote Site Setting. Se definições já tiverem sido implantadas, apenas verificar URL e preencher o principal; não duplicar.
4. Criar/editar um Permission Set LOCAL e INDEPENDENTE de acesso ao principal do target (ex.: DTO_Credential_Access_UAT), fora dos manifests de implantação, e conceder External Credential Principal Access. Não adicionar essa configuração em DTO_Test_Admin ou DTO_Test_Operator, pois são versionados e podem ser atualizados via Metadata API. Se o acesso já estiver em um desses Permission Sets, migrar para o independente, atribuir ao mesmo operador autorizado e homologar a conexão antes de retirar a atribuição antiga, preservando o restante das permissões. Verificar requisitos de User External Credentials para Named Principal conforme licença. Atribuir ao operador autorizado e futuro usuário do scheduler. Atribuir DTO_Test_Admin ao administrador e DTO_Test_Operator aos RMs conforme necessidade, mantendo permissões Flosum.
5. Aba DTO Test Targets > New: Name, Organization (registro Flosum), Named Credential (API Name DTO_[TARGET]), Enabled=true. Salvar. Branch > Edit Page > adicionar DTO Connection Panel, ou configurar a Quick Action DTO Test Connection no layout/dynamic actions. Não sobrescrever páginas existentes.
6. Abrir a Branch > selecionar target > Testar conexão. Esperado: identidade confirmada e consulta Tooling API HTTP 200. A próxima versão homologará POST de uma classe, não executar regressão completa até aprovação.

## C. Evidências (anexar ao Manual Step do processo)
- Target, data, responsável, Org ID confirmado (mascarar em material externo).
- Permission Set e atribuição, ECA com OAuth habilitado e Run As configurado (sem mostrar Consumer Key/Secret).
- Estado da opção de paralelismo, cadastro DTO e resultado Testar conexão.
- Resultado do teste de uma classe somente quando o motor estiver disponível: Job ID, contagens e duração.
- Status final: aprovado/pendente, motivo e ações. Após refresh, rever ECA/usuário, identidade da org, endpoint e acesso; desabilitar target até novo teste.

## D. Reversão
Desabilitar o registro DTO Target na central; retirar acesso ao principal; revogar/desativar a ECA dedicada conforme governança. Não modificar a conexão do Flosum nem revogar credenciais compartilhadas. Não interromper execução em andamento sem avaliação.
Referências oficiais:
- https://help.salesforce.com/s/articleView?id=sf.meta_configure_client_credentials_flow_for_external_client_apps.htm&type=5
- https://help.salesforce.com/s/articleView?id=xcloud.policies_configure_client_credentials_flow_for_external_client_apps.htm&type=5
- https://help.salesforce.com/s/articleView?id=sf.nc_create_edit_oath_client_secret_ext_cred.htm&type=5
- https://developer.salesforce.com/docs/platform/api-tooling/guide/intro-rest-resources-testing-runner-async.html

## E. Regressão obrigatória após atualizações
Após atualizar a feature, conferir acesso efetivo ao principal, atribuição do PS local e teste de conectividade. Se falhar antes de HTTP, verificar primeiro as permissões da org central e o estado da credencial; não recriar ECA nem ampliar privilégios sem diagnóstico. Não registrar segredos, identificadores reais ou logs brutos em Git público.
