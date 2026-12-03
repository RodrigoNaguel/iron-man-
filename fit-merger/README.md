# Unificador FIT de Triatlo Garmin

Combina três arquivos FIT de etapas (natação, ciclismo e corrida) ou cinco
arquivos que também incluem atividades separadas de T1 e T2 em um único FIT
multisport. O arquivo final passa pelo Decoder do Garmin FIT SDK e pela
validação de CRC antes de ser salvo ou retornado.

## Requisitos e instalação

Node.js 22.18 ou mais recente.

```sh
npm install
npm run build
```

## Linha de comando

Com três arquivos, as durações de T1 e T2 são calculadas pela diferença entre
o timestamp final de uma etapa e o horário de início da próxima:

```sh
npm run cli -- swim.fit bike.fit run.fit --output triathlon.fit
```

Para usar arquivos separados de transição:

```sh
npm run cli -- swim.fit t1.fit bike.fit t2.fit run.fit -o triathlon.fit
```

Os arquivos são ordenados pelo início da sessão. Cada FIT precisa conter uma
sessão e pelo menos uma volta (lap). A sequência esperada é natação, transição,
ciclismo, transição e corrida.

## API HTTP

Inicie o servidor (porta padrão `3000`, configurável pela variável `PORT`):

```sh
npm start
```

Envie 3 ou 5 arquivos como campos multipart repetidos chamados `files`:

```sh
curl -f -X POST http://localhost:3000/merge-triathlon \
  -F files=@swim.fit \
  -F files=@bike.fit \
  -F files=@run.fit \
  -o triathlon.fit
```

A rota retorna `application/fit`. Os uploads ficam em memória e têm limite de
64 MiB por arquivo. `GET /health` verifica se o servidor está ativo e
`GET /logo.jpeg` serve a imagem do projeto localizada em
`resources/drawables/logo.jpeg`.

## Webhook Garmin Activity API (fluxo principal)

O recebimento direto do Garmin Connect exige acesso aprovado ao
[Garmin Connect Developer Program](https://developer.garmin.com/gc-developer-program/enterprise/activity-api/).
A Activity API oferece entrega Push ou Pull; configure Push para este serviço.
O acesso e os detalhes técnicos da integração ficam disponíveis no Developer
Portal após a aprovação. A API oficial atual usa **OAuth 2.0** (consulte o
[FAQ oficial](https://developer.garmin.com/gc-developer-program/enterprise/program-faq/));
OAuth 1.0a e `GARMIN_CONSUMER_*` não são usados por esta implementação.

1. Configure no `.env` o `GARMIN_CLIENT_ID`, `GARMIN_CLIENT_SECRET`, as URLs de
   autorização e token, e o `GARMIN_REDIRECT_URI` usando os valores indicados
   no Developer Portal. Se ainda não criou o arquivo, execute
   `cp .env.example .env`. Cadastre a mesma URL de callback OAuth no portal. Deixe
   `GARMIN_USER_ACCESS_TOKEN` vazio quando for obter o token pelo callback.
2. Inicie o servidor com `npm run dev` ou `npm start` e conecte a conta Garmin
   abrindo `https://seu-dominio/oauth/garmin/start`. O retorno é recebido em
   `/oauth/garmin/callback`; o token OAuth é salvo localmente em
   `.data/garmin-oauth.json`.
3. Configure a URL Push da Activity API como
   `https://seu-dominio/webhooks/garmin/activity-files`. O serviço espera
   `activityFiles[]` com `userId`, `userAccessToken`, `callbackURL`,
   `startTimeInSeconds`, `fileType` e `activityType`. Valide o formato e os
   nomes exatos do payload no Developer Portal/sample data da sua aplicação
   aprovada, pois a documentação pública não expõe o schema completo do Push.
4. Ajuste `GARMIN_CALLBACK_ALLOWED_HOSTS` para incluir os hosts HTTPS de
   download efetivamente fornecidos pela Garmin. O serviço recusa hosts fora
   desta allowlist e não segue redirecionamentos. Use `GARMIN_CALLBACK_AUTH=none`
   somente se a documentação do seu portal disser que a `callbackURL` já é
   assinada e não deve receber um bearer token; o padrão é `bearer`.
5. Para testar localmente, rode um túnel HTTPS, por exemplo:

   ```sh
   cloudflared tunnel --url http://localhost:3000
   ```

   Use o hostname HTTPS informado pelo túnel tanto no endereço de webhook
   quanto em `GARMIN_REDIRECT_URI`, conforme permitido no Developer Portal.
   `ngrok http 3000` é uma alternativa.

O webhook valida o token recebido, persiste os jobs antes de responder `200`,
e baixa/processa os arquivos em segundo plano. Reenvios são deduplicados.
O FIT bruto é salvo em `.data/fit-backups/garmin/`; o estado da fila e das
etapas fica em `.data/garmin-state.json`; arquivos consolidados ficam em
`.data/merged/`. Aguarda-se `GARMIN_STAGE_SETTLE_SECONDS` (padrão: 180 s) para
dar tempo às etapas de transição chegarem. São aceitas sequências de 3 FITs
(natação, ciclismo, corrida) ou 5 FITs (T1 e T2 já gravadas).
Esta configuração mantém um único grant/token Garmin por instância; o
agrupamento ainda separa atividades por `userId`.

Por padrão `GARMIN_DRY_RUN=true` salva o FIT consolidado localmente, mas não o
envia a outro serviço. Consulte `GET /merged-activities` para listar resultados
e `GET /merged-activities/{id}` para baixar um FIT, usando
`Authorization: Bearer $GARMIN_ADMIN_TOKEN`. Gere um token administrativo forte
e configure-o antes de consultar as atividades. Para enviar ao Intervals.icu,
configure `TARGET_UPLOAD_PROVIDER=intervals`, `INTERVALS_API_KEY` e
`GARMIN_DRY_RUN=false`. Os tokens e FITs são dados sensíveis; mantenha `.env` e
`.data/` fora do Git e proteja o servidor/túnel. O callback Garmin precisa
estar disponível publicamente por HTTPS em produção.

O OAuth, a URL de download e o schema do webhook devem ser configurados usando
os detalhes fornecidos no Developer Portal. O fluxo foi testado com payload e
FITs sintéticos; a aprovação e o teste de ponta a ponta com uma conta Garmin
real ainda são necessários.

## Automação legada com Intervals.icu

Este worker verifica atividades na API pessoal do Intervals.icu a cada cinco
minutos. Ele precisa ficar rodando em um computador ou servidor. A conta Garmin
precisa estar sincronizando atividades com o Intervals.icu para usar esse
modo alternativo.

A API pessoal não oferece webhook para novas atividades. Webhooks do
Intervals.icu exigem um aplicativo OAuth registrado. Por isso, esta versão usa
polling, em vez de prometer uma automação por webhook ou resposta em menos de
um minuto. Consulte a [documentação de acesso à API](https://forum.intervals.icu/t/api-access-to-intervals-icu/609),
o [guia de integração](https://forum.intervals.icu/t/intervals-icu-api-integration-cookbook/80090)
e a [discussão sobre webhooks para chaves pessoais](https://forum.intervals.icu/t/api-upload-a-file-onto-an-existing-activity-and-a-new-activity-webhook-for-api-key-users/132953).

1. No Intervals.icu, conecte o Garmin Connect e confirme que as etapas aparecem
   como atividades separadas.
2. Crie uma chave pessoal em **Settings → Developer Settings**. Não a envie
   pelo chat nem a coloque no código.
3. Na pasta `fit-merger`, crie a configuração local:

   ```sh
   cp .env.example .env
   ```

   Edite `.env` e substitua `INTERVALS_API_KEY` pela sua chave.
4. Faça uma simulação:

   ```sh
   npm run automation:once
   ```

   O padrão é `INTERVALS_DRY_RUN=true`: baixa as atividades elegíveis, monta e
   valida o multisport, mas não altera nem exclui atividades no Intervals.icu.
5. Se o log mostrar a prova correta, edite `.env`:

   ```env
   INTERVALS_DRY_RUN=false
   DELETE_SOURCE_ACTIVITIES=true
   ```

   Em seguida, rode `npm run automation:once` para testar a alteração. O worker
   salva cópias dos FITs originais e do consolidado em `.data/fit-backups/`,
   substitui o FIT da natação pela atividade multisport, verifica o arquivo
   substituído e só então exclui as outras etapas.
6. Para deixar a automação ativa, execute:

   ```sh
   npm run automation
   ```

   Mantenha esse processo rodando. `Ctrl+C` o encerra.

O agrupamento só considera 3 etapas (natação, ciclismo e corrida) ou 5 etapas
(incluindo T1/T2), no mesmo dia local e no mesmo dispositivo. FITs precisam
confirmar os esportes esperados; diferenças entre etapas acima de 90 minutos
ou provas com mais de 24 horas são recusadas. Se houver várias etapas do mesmo
tipo nesse dia, o worker não escolhe automaticamente.

**Importante:** o worker legado substitui o FIT da natação no Intervals.icu; não
envia a atividade consolidada de volta ao Garmin Connect. O modo webhook Garmin
é independente e salva localmente, enviando ao Intervals.icu apenas se
`TARGET_UPLOAD_PROVIDER=intervals` estiver configurado.

A substituição em lugar da natação usa o endpoint
[`POST /api/v1/activity/{id}/file`](https://intervals.icu/api-docs.html#post-/api/v1/activity/-id-/file);
as outras etapas só são excluídas depois da validação do FIT substituído.

## Testes

```sh
npm test
```

O perfil FIT representa a atividade combinada como `type: autoMultiSport`;
cada sessão mantém o esporte da etapa. A aceitação e a exibição no Garmin
Connect ainda precisam ser confirmadas com arquivos reais de um dispositivo.
