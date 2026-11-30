# Mapa de prompts

Painel que mostra, sozinho, todas as suas sessões do Claude Code: o que está rodando, o que terminou e espera por você, o que travou pedindo permissão e o que já foi concluído. Você não cadastra nada: cada prompt enviado vira um cartão, e o status muda conforme o Claude trabalha.

Funciona no navegador (computador e celular) e pode ser instalado como aplicativo de desktop.

```
Claude Code (app desktop, terminal, nuvem)
   │  hooks: a cada prompt, pedido de permissão, fim de resposta e fim de sessão
   ▼
Banco no Supabase (gratuito, só seu)
   ▲
   │  painel consulta a cada 5 segundos
Painel (este site, instalável como app)
```

## O que aparece no painel

| O que acontece no Claude Code | Status no painel |
|---|---|
| Você envia um prompt | **Em execução** |
| O Claude usa ferramentas | **Em execução** (atividade atualizada a cada 2 minutos) |
| O Claude pede permissão ou faz uma pergunta | **Bloqueada**, com o motivo |
| O Claude termina a resposta | **Aguardando você** (destacado em azul, "Sua vez") |
| A resposta terminou, mas há tarefa em segundo plano | **Em execução** ("Trabalhando em segundo plano") |
| A sessão é encerrada | **Concluída** |
| Você clica em Concluir ou Reabrir | O status que você escolher, até o próximo evento |

Cada cartão mostra:
- o título, tirado do título da sessão ou da primeira linha do seu prompt;
- o projeto, tirado do nome da pasta;
- onde a sessão roda (nuvem, app desktop, terminal ou VS Code, com o nome do computador);
- há quanto tempo está naquele estado.

Nas sessões na nuvem, o botão **Abrir** leva direto à conversa em claude.ai/code. Nas sessões locais, **Copiar retomada** copia o comando `claude --resume <id>`.

Nos detalhes de cada sessão ficam:
- o prompt original completo;
- o último prompt;
- a última resposta do Claude;
- as suas notas;
- o histórico;
- as ações Concluir, Arquivar e Excluir.

Recursos do painel:
- **Busca e filtros:** busca, filtros por status, projeto e origem, ordenação, "Só o que precisa de mim", sessões arquivadas e alternância entre quadro e lista.
- **Alertas de sessões paradas:** configuráveis por status e salvos no banco, então valem em todos os dispositivos.
- **Avisos no computador:** opcionais, quando uma sessão termina ou pede permissão.
- **Contador na aba do navegador:** mostra quantas sessões esperam por você.

## Instalação (uma vez, uns 10 minutos)

### 1. Criar o banco no Supabase

1. Crie uma conta e um projeto gratuitos em [supabase.com](https://supabase.com/dashboard).
2. No projeto, abra **SQL Editor**, cole todo o arquivo [`supabase/setup.sql`](supabase/setup.sql) e clique em **Run**. A última linha do resultado mostra o seu **token**. Se perder o token, rode `select token from mapa.config;`.
3. Em **Project Settings › API**, copie a **URL do projeto** (`https://….supabase.co`) e a **chave publicável** (*publishable key*, ou a *anon key* nos projetos antigos).

O script pode ser executado de novo sem perder dados.

### 2. Publicar o painel (GitHub Pages)

1. No GitHub, abra **Settings › Pages** deste repositório.
2. Em *Build and deployment*, escolha **Deploy from a branch**, selecione o branch onde o código está (hoje `claude/mapa-de-prompts-app`, ou `main` depois do merge) e a pasta **/ (root)**. Depois, clique em **Save**.
3. Em um ou dois minutos, o painel fica em `https://gustavoseiti.github.io/Mapa-de-prompts/`.
4. Abra o painel e cole a URL, a chave e o token.
5. No Chrome ou no Edge, use **Instalar app** na barra de endereço para ter o painel como aplicativo de desktop.
6. Em outro dispositivo, use o **código de conexão** que aparece em **Conexões**.

### 3. Ligar o registro automático no Claude Code

No painel, abra **Conexões**: os comandos abaixo aparecem lá já preenchidos com os seus valores, prontos para copiar.

**App desktop e terminal no macOS ou Linux** (no Terminal):

```bash
curl -fsSL 'https://raw.githubusercontent.com/GustavoSeiti/Mapa-de-prompts/refs/heads/claude/mapa-de-prompts-app/instalar.sh' | MAPA_BASE='https://raw.githubusercontent.com/GustavoSeiti/Mapa-de-prompts/refs/heads/claude/mapa-de-prompts-app' bash -s -- 'URL' 'CHAVE' 'TOKEN'
```

**App desktop e terminal no Windows** (no PowerShell):

```powershell
& ([scriptblock]::Create((irm 'https://raw.githubusercontent.com/GustavoSeiti/Mapa-de-prompts/refs/heads/claude/mapa-de-prompts-app/instalar.ps1'))) -Base 'https://raw.githubusercontent.com/GustavoSeiti/Mapa-de-prompts/refs/heads/claude/mapa-de-prompts-app' -Url 'URL' -Chave 'CHAVE' -Token 'TOKEN'
```

O instalador:
- copia o hook para `~/.claude/mapa-de-prompts/`;
- guarda a configuração em `~/.claude/mapa-de-prompts.conf`, legível só pelo seu usuário;
- acrescenta os hooks em `~/.claude/settings.json`, sem mexer no resto e guardando uma cópia em `settings.json.antes-do-mapa`;
- testa a conexão com o banco.

Ele precisa de `python3` ou `node` no macOS e no Linux, e do Git Bash no Windows (o Claude Code já usa). Vale para as sessões abertas depois da instalação. Para desligar, rode o mesmo comando com `--remover` (ou `-Remover` no PowerShell) no lugar dos valores.

**Sessões na nuvem** (claude.ai/code, no navegador ou no app): em uma sessão, abra o menu do ambiente na barra de título e clique em **Edit**.
1. **Network access**: adicione o domínio do seu projeto (`….supabase.co`) em *Allowed domains*.
2. **Environment variables**: `MAPA_URL=…` e `MAPA_CHAVE=…`.
3. **Network secrets**: um segredo para o domínio do projeto, cabeçalho `x-mapa-token`, com o valor do token.
4. **Setup script**:

   ```bash
   curl -fsSL 'https://raw.githubusercontent.com/GustavoSeiti/Mapa-de-prompts/refs/heads/claude/mapa-de-prompts-app/instalar.sh' | MAPA_BASE='https://raw.githubusercontent.com/GustavoSeiti/Mapa-de-prompts/refs/heads/claude/mapa-de-prompts-app' bash -s -- --nuvem
   ```

Vale para as sessões novas. Também dá para pedir a uma sessão na nuvem: "configure o Mapa de prompts neste ambiente". O Claude propõe as mudanças e você aprova.

**Alternativa: plugin do Claude Code.** Este repositório também é um marketplace de plugins. Quando o código estiver no branch `main`, instale com:

```
/plugin install mapa-de-prompts --marketplace GustavoSeiti/Mapa-de-prompts
```

O plugin pede a URL, a chave e o token. O token fica no armazenamento seguro do Claude Code. No app desktop, o caminho é: botão **+** ao lado da caixa de mensagem › **Plugins** › **Add marketplace** (`GustavoSeiti/Mapa-de-prompts`) › **Add plugin**.

## O que é enviado e o que não é

São enviados ao seu banco:
- o texto dos seus prompts (o primeiro e o último de cada sessão; até 20 mil caracteres);
- a última resposta do Claude (até 6 mil caracteres);
- o nome da pasta do projeto;
- o nome do computador (nas sessões locais);
- a origem;
- o link da conversa (nas sessões na nuvem).

Não são enviados:
- o conteúdo das ferramentas: arquivos lidos ou escritos, comandos e resultados (dos eventos de ferramenta vai só o nome da ferramenta);
- as suas credenciais do Claude.

As tabelas ficam em um esquema que a API do Supabase não expõe, e toda leitura e escrita passa por funções que exigem o token. O token e a chave ficam salvos só no navegador de cada dispositivo e nos arquivos de configuração do seu computador. Este repositório não guarda nenhum segredo.

## Limitações

- O registro cobre o **Claude Code** (app desktop, terminal, VS Code e nuvem). Conversas comuns no claude.ai, fora do Claude Code, não têm hooks e não são registradas.
- Sessões locais não têm link na web. O painel oferece o comando de retomada, e a sessão também aparece na lista do app desktop.
- Vale para sessões **abertas depois** de ligar o registro. Sessões que já estavam abertas entram a partir do próximo prompt, depois de reiniciadas.
- Se o banco estiver fora do ar no momento de um evento, o evento é descartado (o Claude nunca é bloqueado). O próximo evento corrige o status.
- O plano gratuito do Supabase pausa projetos depois de 7 dias sem uso. Se isso acontecer, reative o projeto no painel do Supabase.
- O painel consulta o banco a cada 5 segundos com a aba aberta e a cada minuto em segundo plano.

## Estrutura

| Arquivo | O que é |
|---|---|
| `index.html` | O painel (HTML, CSS e JavaScript, sem dependências nem build) |
| `manifest.webmanifest`, `sw.js`, `icones/` | O que torna o painel instalável como aplicativo |
| `supabase/setup.sql` | Banco: tabelas, regras de status e as funções da API |
| `plugin/hooks/mapa-hook.sh` | O hook: lê o evento do Claude Code e envia ao banco (só usa `bash` e `curl`) |
| `plugin/` e `.claude-plugin/marketplace.json` | O mesmo hook empacotado como plugin do Claude Code |
| `instalar.sh`, `instalar.ps1` | Instaladores para macOS/Linux/nuvem e para Windows |

Ao mover o código para o `main`, troque a constante `RAMO` no `index.html` e os endereços deste README de `claude/mapa-de-prompts-app` para `main`.
