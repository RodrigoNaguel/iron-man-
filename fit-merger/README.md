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
64 MiB por arquivo. `GET /health` verifica se o servidor está ativo.

## Automação com Intervals.icu

Este worker verifica atividades na API pessoal do Intervals.icu a cada cinco
minutos. Ele precisa ficar rodando em um computador ou servidor. A conta Garmin
precisa estar sincronizando atividades com o Intervals.icu; este serviço não
acessa nem envia atividades diretamente ao Garmin Connect.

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

**Importante:** o resultado fica no histórico do Intervals.icu; não é enviado
de volta ao Garmin Connect. O acesso aos FITs Garmin pela API também depende
das permissões e da integração disponíveis na sua conta. Confirme primeiro em
simulação que os FITs estão acessíveis.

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
