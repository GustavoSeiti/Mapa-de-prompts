# Mapa de prompts

Painel para acompanhar os prompts e tarefas que você está executando no Claude Code (e em outras ferramentas de IA): o que está rodando, o que espera sua revisão, o que está bloqueado e o que ficou parado tempo demais. Cada cartão leva direto à conversa correspondente.

A aplicação inteira está em um único arquivo, `index.html`, com HTML, CSS e JavaScript puros, sem build e sem dependências.

## Como usar

1. **Adicionar:** digite o título na barra "Nova tarefa", cole o link da conversa (opcional), escolha o status e clique em **Adicionar** (ou tecle Enter). Para preencher descrição, prompt original, projeto, prioridade e observações, use **Mais campos**.
2. **Mudar o status:** use o seletor no próprio cartão ou na linha da lista. Não é preciso abrir a tarefa.
3. **Abrir a conversa:** o botão **Conversa ↗** abre o link em uma nova aba. Ele só aparece quando há um link `https://` registrado.
4. **Ver e editar detalhes:** clique no título ou em **Detalhes**. Ali ficam todos os campos, a data de criação editável, a última atualização, o histórico de status, **Copiar prompt** e **Excluir**. A exclusão pede confirmação e pode ser desfeita pelo aviso que aparece em seguida.
5. **Encontrar tarefas:**
   - A busca procura no título, na descrição, no projeto e nas observações, sem diferenciar acentos. Atalho: `/`.
   - Há filtros por status e por projeto.
   - A ordenação pode ser por última atualização (mais recente ou mais antiga), por data de criação ou por prioridade.
   - **Só o que precisa de mim** mostra as tarefas aguardando revisão, as bloqueadas e as paradas além do limite.
   - Os indicadores do topo também funcionam como filtros. Clique em um deles para filtrar e clique de novo para desfazer.
6. **Quadro ou lista:** alterne entre o Kanban por status e a lista compacta, útil quando há muitas tarefas. Na coluna de concluídas e canceladas aparecem as 15 mais recentes, e **Mostrar mais** exibe o restante.
7. **Alertas de tarefas paradas:** em **Alertas e dados**, defina para cada status quantas horas sem atualização fazem a tarefa aparecer como "Parada" (0 desliga). Os padrões são: não iniciada 72 h, em execução 3 h, aguardando revisão 12 h e bloqueada 48 h. O aviso é apenas informativo e não muda nada na tarefa.

Atalho de teclado: `n` leva ao campo de nova tarefa.

### Status

| Status | Significado |
|---|---|
| Não iniciado | Registrada, ainda não começou |
| Em execução | O prompt está rodando |
| Aguardando minha revisão | Terminou ou pediu algo; é a sua vez (destacado em azul) |
| Aguardando informação / bloqueado | Parada à espera de informação, autorização ou outro requisito |
| Concluído | Finalizada |
| Cancelado | Abandonada |

## Persistência

A página escolhe sozinha onde salvar e mostra no topo qual armazenamento está em uso:

| Onde a página roda | Onde os dados ficam | Observações |
|---|---|---|
| Publicada como **artefato do Claude** (claude.ai) | Banco do artefato, coleção `prompts` (e `config/alertas`) | Sincroniza entre dispositivos e abas em tempo real, sobrevive a novas versões da página e pode ser lido e escrito pelo Claude |
| Aberta como arquivo local, no GitHub Pages ou em qualquer servidor estático | `localStorage` do navegador | Vale só para aquele navegador e aquele endereço; limpar os dados do site apaga as tarefas; tem limite de alguns MB |

**Backup e migração:** em **Alertas e dados**, o botão **Copiar backup** copia todas as tarefas em JSON, e **Importar** recebe esse JSON em qualquer outra instância. É assim que se move o conteúdo do navegador para o artefato, ou para um backend futuro.

### Migrar para um backend próprio

Toda a leitura e escrita passa por um adaptador com cinco operações (`start`, `put`, `patch`, `del` e `putCfg`), em `localStore()` e `dbStore()` no `index.html`. Para usar uma API própria (Supabase, Firebase, um servidor REST etc.), basta escrever um terceiro adaptador com essas mesmas operações e escolhê-lo no `boot()`. A interface não precisa mudar.

## Integração com o Claude (e outras ferramentas)

A aplicação **não** tem acesso automático à sua conta, aos seus chats nem ao estado de execução do Claude Code. Nenhum status ou link é inventado: tudo vem do que você registra ou de uma integração que escreva no banco.

O formato dos dados foi pensado para integrações. Cada tarefa é um documento `prompts/<id>`:

```json
{
  "titulo": "Refatorar módulo de pagamentos",
  "status": "rodando",
  "link": "https://claude.ai/code/session_…",
  "projeto": "Backend",
  "descricao": "…", "prompt": "…", "observacoes": "…",
  "prioridade": "alta",
  "criadoEm": 1796063504023,
  "atualizadoEm": 1796063504023,
  "historico": [{ "s": "rodando", "em": 1796063504023 }],
  "onde": "Claude · chat"
}
```

- `status` aceita `nao_iniciado`, `rodando`, `revisao`, `bloqueado`, `concluido` e `cancelado`. Também aceita `pronto`, tratado como "aguardando minha revisão".
- As datas são em milissegundos. A última atualização é o maior valor entre `atualizadoEm`, `rodandoEm`, `prontoEm` e `concluidoEm`.
- Campos extras são preservados quando você edita a tarefa pela interface.

Esse formato é compatível com o registro automático da skill "Mapa de prompts" (campos `titulo`, `onde`, `link`, `chat`, `status: rodando/pronto`, `criadoEm`, `rodandoEm`, `prontoEm`). Para que os chats do Claude se registrem sozinhos neste quadro, aponte a skill para o slug do artefato publicado.

## Limitações e próximos passos

- Sem API do Claude Code com o estado das sessões, a atualização de status é manual, ou feita por um agente que escreva no banco (como a skill acima).
- No modo `localStorage`, os dados não saem do navegador. Use o artefato ou o backup em JSON.
- Possíveis evoluções:
  - arrastar e soltar entre colunas;
  - notificações do navegador para tarefas paradas;
  - etiquetas;
  - importação de sessões via API quando houver uma integração autorizada.
