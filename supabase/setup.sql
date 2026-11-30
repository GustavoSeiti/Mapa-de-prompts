-- =====================================================================
-- Mapa de prompts: banco de dados (Supabase / PostgreSQL)
--
-- Como usar: no painel do Supabase, abra "SQL Editor", cole este arquivo
-- inteiro e clique em "Run". A última linha do resultado mostra o seu token.
-- Pode ser executado de novo para atualizar: as sessões e o token são mantidos.
--
-- Segurança: as tabelas ficam no esquema "mapa", que a API do Supabase não
-- expõe. O painel e os hooks só falam com as funções "mapa_*" abaixo, e toda
-- função exige o token gerado aqui.
-- =====================================================================

create schema if not exists mapa;
revoke all on schema mapa from public;

create table if not exists mapa.config (
  id int primary key default 1 check (id = 1),
  token text not null,
  preferencias jsonb not null default '{}'::jsonb,
  criado_em timestamptz not null default now()
);

create sequence if not exists mapa.versao_seq;

create table if not exists mapa.sessoes (
  id text primary key,                 -- session_id do Claude Code
  sessao_remota text,                  -- cse_… (sessões na nuvem)
  link text,                           -- https://claude.ai/code/session_…
  origem text,                         -- 'nuvem' ou 'local'
  onde text,                           -- de onde o Claude Code rodou (remote, claude-desktop, cli…)
  maquina text,                        -- nome do computador (sessões locais)
  cwd text,
  projeto text,
  titulo text,
  titulo_sessao text,                  -- título que o próprio Claude deu à sessão, quando informado
  modelo text,
  primeiro_prompt text,
  ultimo_prompt text,
  ultima_resposta text,
  prompts int not null default 0,
  status text not null default 'rodando',
  detalhe text,
  notas text,
  arquivada boolean not null default false,
  excluida boolean not null default false,
  criado_em timestamptz not null default now(),
  atualizado_em timestamptz not null default now(),
  status_em timestamptz not null default now(),
  historico jsonb not null default '[]'::jsonb,
  versao bigint not null default nextval('mapa.versao_seq')
);
create index if not exists sessoes_versao_idx on mapa.sessoes (versao);

create table if not exists mapa.fontes (
  chave text primary key,
  origem text,
  onde text,
  maquina text,
  eventos bigint not null default 0,
  primeiro_em timestamptz not null default now(),
  ultimo_em timestamptz not null default now()
);

alter table mapa.config enable row level security;
alter table mapa.sessoes enable row level security;
alter table mapa.fontes enable row level security;

insert into mapa.config (id, token)
values (1, replace(gen_random_uuid()::text || gen_random_uuid()::text, '-', ''))
on conflict (id) do nothing;

-- ---------------------------------------------------------------------
-- Funções internas
-- ---------------------------------------------------------------------

create or replace function mapa.tocar() returns trigger
language plpgsql set search_path = ''
as $$
begin
  new.versao := nextval('mapa.versao_seq');
  return new;
end
$$;

drop trigger if exists sessoes_versao on mapa.sessoes;
create trigger sessoes_versao before update on mapa.sessoes
for each row execute function mapa.tocar();

-- Primeira linha não vazia de um texto, com no máximo n caracteres.
create or replace function mapa.resumir(t text, n int default 90) returns text
language sql immutable set search_path = ''
as $$
  select case when length(l) > n then rtrim(left(l, n - 1)) || '…' else l end
  from (
    select regexp_replace(btrim(x), '\s+', ' ', 'g') as l
    from regexp_split_to_table(coalesce(t, ''), E'\n') with ordinality as r(x, i)
    where btrim(x) <> ''
    order by i
    limit 1
  ) q
$$;

-- Acrescenta um item ao histórico, guardando os 80 mais recentes.
create or replace function mapa.anexar(h jsonb, item jsonb) returns jsonb
language sql immutable set search_path = ''
as $$
  select coalesce(jsonb_agg(x order by i), '[]'::jsonb)
  from (
    select x, i
    from jsonb_array_elements(coalesce(h, '[]'::jsonb) || jsonb_build_array(item)) with ordinality as a(x, i)
    order by i desc
    limit 80
  ) q
$$;

-- Link da conversa: só para sessões na nuvem, a partir do id real da sessão.
create or replace function mapa.link(remota text) returns text
language sql immutable set search_path = ''
as $$
  select case when remota ~ '^cse_[A-Za-z0-9]{6,80}$'
    then 'https://claude.ai/code/session_' || substr(remota, 5) end
$$;

create or replace function mapa.exigir(p_token text) returns void
language plpgsql stable security definer set search_path = ''
as $$
begin
  if p_token is null or length(p_token) < 20
     or not exists (select 1 from mapa.config c where c.id = 1 and c.token = p_token) then
    raise exception 'Token do Mapa de prompts inválido.' using errcode = '42501';
  end if;
end
$$;

create or replace function mapa.cartao(s mapa.sessoes) returns jsonb
language sql stable set search_path = ''
as $$
  select case when s.excluida
    then jsonb_build_object('id', s.id, 'excluida', true, 'versao', s.versao)
    else jsonb_build_object(
      'id', s.id, 'titulo', s.titulo, 'projeto', s.projeto, 'status', s.status, 'detalhe', s.detalhe,
      'origem', s.origem, 'onde', s.onde, 'maquina', s.maquina, 'link', s.link, 'cwd', s.cwd,
      'prompts', s.prompts, 'resumo', mapa.resumir(s.ultimo_prompt, 160),
      'criado_em', s.criado_em, 'atualizado_em', s.atualizado_em, 'status_em', s.status_em,
      'arquivada', s.arquivada, 'tem_notas', coalesce(s.notas, '') <> '', 'versao', s.versao)
  end
$$;

-- ---------------------------------------------------------------------
-- API usada pelos hooks do Claude Code
-- Recebe o JSON do hook exatamente como o Claude Code o entrega.
-- Cabeçalhos: x-mapa-token (obrigatório), x-mapa-origem, x-mapa-sessao,
-- x-mapa-onde, x-mapa-maquina.
-- ---------------------------------------------------------------------

create or replace function public.mapa_evento(jsonb) returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
declare
  e jsonb := $1;
  h jsonb;
  v_ev text;
  v_sid text;
  v_agora timestamptz := now();
  s mapa.sessoes%rowtype;
  v_existe boolean;
  v_novo text;
  v_det text;
  v_mudar_det boolean := false;
  v_fonte text;
  v_prompt text;
  v_eh_prompt boolean := false;
  v_origem text;
  v_remota text;
  v_onde text;
  v_maquina text;
  v_cwd text;
  v_projeto text;
  v_titulo_sessao text;
  v_modelo text;
  v_item jsonb;
  v_tipo text;
  v_msg text;
begin
  begin
    h := coalesce(nullif(current_setting('request.headers', true), '')::jsonb, '{}'::jsonb);
  exception when others then
    h := '{}'::jsonb;
  end;
  perform mapa.exigir(h->>'x-mapa-token');

  if e is null or jsonb_typeof(e) <> 'object' then
    return jsonb_build_object('ok', false, 'motivo', 'corpo inválido');
  end if;
  v_ev := e->>'hook_event_name';
  v_sid := e->>'session_id';
  if v_ev is null or v_sid is null or v_sid !~ '^[A-Za-z0-9_.:-]{1,128}$' then
    return jsonb_build_object('ok', false, 'motivo', 'evento sem sessão');
  end if;

  v_origem := case when h->>'x-mapa-origem' in ('nuvem', 'local') then h->>'x-mapa-origem' end;
  v_remota := case when h->>'x-mapa-sessao' ~ '^cse_[A-Za-z0-9]{6,80}$' then h->>'x-mapa-sessao' end;
  v_onde := case when h->>'x-mapa-onde' ~ '^[A-Za-z0-9_.-]{1,40}$' then h->>'x-mapa-onde' end;
  v_maquina := case when h->>'x-mapa-maquina' ~ '^[A-Za-z0-9_.-]{1,80}$' then h->>'x-mapa-maquina' end;
  v_cwd := nullif(left(e->>'cwd', 500), '');
  v_projeto := nullif(left(regexp_replace(rtrim(v_cwd, '/\'), '^.*[/\\]', ''), 120), '');
  v_titulo_sessao := nullif(left(btrim(coalesce(e->>'session_title', '')), 200), '');
  v_modelo := nullif(left(e->>'model', 80), '');

  insert into mapa.fontes as f (chave, origem, onde, maquina, eventos, primeiro_em, ultimo_em)
  values (coalesce(v_origem, '?') || '|' || coalesce(v_onde, '?') || '|' || coalesce(v_maquina, ''),
          v_origem, v_onde, v_maquina, 1, v_agora, v_agora)
  on conflict (chave) do update set eventos = f.eventos + 1, ultimo_em = excluded.ultimo_em;

  select * into s from mapa.sessoes where id = v_sid for update;
  v_existe := found;

  if v_ev = 'UserPromptSubmit' then
    v_fonte := coalesce(e->>'source', 'user');
    v_prompt := nullif(left(e->>'prompt', 20000), '');
    v_eh_prompt := v_fonte in ('user', 'sdk') and v_prompt is not null;
    v_novo := 'rodando';
    v_det := case when v_eh_prompt then null else 'Retomada automaticamente' end;
    v_mudar_det := true;
  elsif v_ev in ('PreToolUse', 'PostToolUse', 'SubagentStart', 'SubagentStop', 'PreCompact', 'PostCompact') then
    v_novo := 'rodando';
    if not v_existe or s.status <> 'rodando' then
      v_det := null;
      v_mudar_det := true;
    end if;
  elsif v_ev = 'PermissionRequest' then
    v_novo := 'bloqueado';
    v_det := left('Precisa de permissão para usar ' || coalesce(e->>'tool_name', 'uma ferramenta'), 300);
    v_mudar_det := true;
  elsif v_ev = 'Notification' then
    v_tipo := coalesce(e->>'notification_type', '');
    v_msg := left(coalesce(e->>'message', ''), 300);
    if v_tipo in ('permission_prompt', 'elicitation_dialog') or (v_tipo = '' and v_msg ilike '%permission%') then
      v_novo := 'bloqueado';
      v_det := nullif(v_msg, '');
      v_mudar_det := true;
    elsif v_tipo = 'idle_prompt' or (v_tipo = '' and v_msg ilike '%waiting for your input%') then
      if v_existe and s.status in ('rodando', 'bloqueado') then
        v_novo := 'revisao';
        v_det := null;
        v_mudar_det := true;
      end if;
    else
      return jsonb_build_object('ok', true);
    end if;
  elsif v_ev = 'Stop' then
    if jsonb_typeof(e->'background_tasks') = 'array' and jsonb_array_length(e->'background_tasks') > 0 then
      v_novo := 'rodando';
      v_det := 'Trabalhando em segundo plano';
    else
      v_novo := 'revisao';
      v_det := null;
    end if;
    v_mudar_det := true;
  elsif v_ev = 'StopFailure' then
    v_novo := 'bloqueado';
    v_det := 'A resposta foi interrompida por um erro';
    v_mudar_det := true;
  elsif v_ev = 'SessionStart' then
    if not v_existe then
      return jsonb_build_object('ok', true);
    end if;
  elsif v_ev = 'SessionEnd' then
    if not v_existe then
      return jsonb_build_object('ok', true);
    end if;
    if s.status <> 'concluido' then
      v_novo := 'concluido';
      v_det := 'Sessão encerrada';
      v_mudar_det := true;
    end if;
  else
    return jsonb_build_object('ok', true);
  end if;

  if not v_existe then
    if v_novo is null then
      return jsonb_build_object('ok', true);
    end if;
    insert into mapa.sessoes (
      id, sessao_remota, link, origem, onde, maquina, cwd, projeto, titulo_sessao, modelo,
      primeiro_prompt, ultimo_prompt, prompts, status, detalhe,
      criado_em, atualizado_em, status_em, historico, titulo)
    values (
      v_sid, v_remota, mapa.link(v_remota), v_origem, v_onde, v_maquina, v_cwd, v_projeto, v_titulo_sessao, v_modelo,
      case when v_eh_prompt then v_prompt end, case when v_eh_prompt then v_prompt end,
      case when v_eh_prompt then 1 else 0 end, v_novo, v_det,
      v_agora, v_agora, v_agora,
      jsonb_build_array(jsonb_strip_nulls(jsonb_build_object(
        's', v_novo, 'em', v_agora, 'ev', v_ev,
        'p', case when v_eh_prompt then mapa.resumir(v_prompt, 140) end, 'd', v_det))),
      coalesce(v_titulo_sessao, mapa.resumir(case when v_eh_prompt then v_prompt end),
               case when v_projeto is not null then 'Sessão em ' || v_projeto end, 'Sessão sem título'))
    on conflict (id) do nothing;
    if found then
      return jsonb_build_object('ok', true, 'nova', true);
    end if;
    select * into s from mapa.sessoes where id = v_sid for update;
  end if;

  -- Sessão excluída no painel só volta com um novo prompt seu.
  if s.excluida and not v_eh_prompt then
    return jsonb_build_object('ok', true);
  end if;

  if v_eh_prompt then
    v_item := jsonb_build_object('s', coalesce(v_novo, s.status), 'em', v_agora, 'ev', v_ev, 'p', mapa.resumir(v_prompt, 140));
  elsif v_novo is not null and v_novo <> s.status then
    v_item := jsonb_strip_nulls(jsonb_build_object('s', v_novo, 'em', v_agora, 'ev', v_ev, 'd', v_det));
  end if;

  update mapa.sessoes set
    sessao_remota = coalesce(v_remota, sessao_remota),
    link = coalesce(mapa.link(v_remota), link),
    origem = coalesce(v_origem, origem),
    onde = coalesce(v_onde, onde),
    maquina = coalesce(v_maquina, maquina),
    cwd = coalesce(v_cwd, cwd),
    projeto = coalesce(v_projeto, projeto),
    titulo_sessao = coalesce(v_titulo_sessao, titulo_sessao),
    modelo = coalesce(v_modelo, modelo),
    primeiro_prompt = case when v_eh_prompt and primeiro_prompt is null then v_prompt else primeiro_prompt end,
    ultimo_prompt = case when v_eh_prompt then v_prompt else ultimo_prompt end,
    prompts = prompts + case when v_eh_prompt then 1 else 0 end,
    ultima_resposta = case when v_ev = 'Stop' and nullif(e->>'last_assistant_message', '') is not null
                           then left(e->>'last_assistant_message', 6000) else ultima_resposta end,
    status = coalesce(v_novo, status),
    status_em = case when v_novo is not null and v_novo <> status then v_agora else status_em end,
    detalhe = case when v_mudar_det then v_det else detalhe end,
    arquivada = case when v_eh_prompt then false else arquivada end,
    excluida = case when v_eh_prompt then false else excluida end,
    atualizado_em = v_agora,
    historico = case when v_item is null then historico else mapa.anexar(historico, v_item) end,
    titulo = coalesce(
      v_titulo_sessao, titulo_sessao,
      mapa.resumir(case when v_eh_prompt and primeiro_prompt is null then v_prompt else primeiro_prompt end),
      case when coalesce(v_projeto, projeto) is not null then 'Sessão em ' || coalesce(v_projeto, projeto) end,
      'Sessão sem título')
  where id = v_sid;

  return jsonb_build_object('ok', true);
end
$$;

-- ---------------------------------------------------------------------
-- API usada pelo painel
-- ---------------------------------------------------------------------

-- Sessões alteradas depois da versão p_desde (0 = todas), fontes e preferências.
create or replace function public.mapa_listar(p_token text, p_desde bigint default 0)
returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
begin
  perform mapa.exigir(p_token);
  return jsonb_build_object(
    'agora', now(),
    'versao', (select coalesce(max(versao), 0) from mapa.sessoes),
    'sessoes', coalesce((
      select jsonb_agg(mapa.cartao(s) order by s.versao)
      from mapa.sessoes s
      where s.versao > coalesce(p_desde, 0)
        and (coalesce(p_desde, 0) > 0 or not s.excluida)), '[]'::jsonb),
    'fontes', coalesce((
      select jsonb_agg(jsonb_build_object('origem', f.origem, 'onde', f.onde, 'maquina', f.maquina,
                                          'eventos', f.eventos, 'ultimo_em', f.ultimo_em) order by f.ultimo_em desc)
      from mapa.fontes f), '[]'::jsonb),
    'preferencias', (select c.preferencias from mapa.config c where c.id = 1)
  );
end
$$;

create or replace function public.mapa_detalhe(p_token text, p_id text) returns jsonb
language plpgsql stable security definer set search_path = ''
as $$
declare
  r jsonb;
begin
  perform mapa.exigir(p_token);
  select mapa.cartao(s) || jsonb_build_object(
           'primeiro_prompt', s.primeiro_prompt, 'ultimo_prompt', s.ultimo_prompt,
           'ultima_resposta', s.ultima_resposta, 'notas', s.notas, 'historico', s.historico,
           'modelo', s.modelo, 'sessao_remota', s.sessao_remota)
    into r
  from mapa.sessoes s
  where s.id = p_id and not s.excluida;
  if r is null then
    raise exception 'Sessão não encontrada.' using errcode = 'P0002';
  end if;
  return r;
end
$$;

-- Ações do painel: concluir, reabrir, arquivar, desarquivar, excluir, notas.
create or replace function public.mapa_acao(p_token text, p_id text, p_acao text, p_texto text default null)
returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
declare
  s mapa.sessoes%rowtype;
  v_agora timestamptz := now();
  v_novo text;
begin
  perform mapa.exigir(p_token);
  select * into s from mapa.sessoes where id = p_id and not excluida for update;
  if not found then
    raise exception 'Sessão não encontrada.' using errcode = 'P0002';
  end if;

  if p_acao = 'concluir' then
    v_novo := 'concluido';
  elsif p_acao = 'reabrir' then
    v_novo := 'revisao';
  elsif p_acao = 'arquivar' then
    update mapa.sessoes set arquivada = true where id = p_id;
  elsif p_acao = 'desarquivar' then
    update mapa.sessoes set arquivada = false where id = p_id;
  elsif p_acao = 'notas' then
    update mapa.sessoes set notas = nullif(left(coalesce(p_texto, ''), 20000), '') where id = p_id;
  elsif p_acao = 'excluir' then
    update mapa.sessoes set excluida = true, arquivada = false, titulo = null, titulo_sessao = null,
      primeiro_prompt = null, ultimo_prompt = null, ultima_resposta = null, notas = null,
      historico = '[]'::jsonb, prompts = 0
    where id = p_id;
  else
    raise exception 'Ação desconhecida: %', p_acao using errcode = '22023';
  end if;

  if v_novo is not null and v_novo <> s.status then
    update mapa.sessoes set
      status = v_novo,
      status_em = v_agora,
      detalhe = case when v_novo = 'concluido' then 'Marcada como concluída por você' else null end,
      historico = mapa.anexar(historico, jsonb_build_object('s', v_novo, 'em', v_agora, 'ev', 'manual'))
    where id = p_id;
  end if;

  return jsonb_build_object('ok', true);
end
$$;

create or replace function public.mapa_preferencias(p_token text, p_valor jsonb default null) returns jsonb
language plpgsql volatile security definer set search_path = ''
as $$
declare
  r jsonb;
begin
  perform mapa.exigir(p_token);
  if p_valor is not null then
    if jsonb_typeof(p_valor) <> 'object' or length(p_valor::text) > 4000 then
      raise exception 'Preferências inválidas.' using errcode = '22023';
    end if;
    update mapa.config set preferencias = p_valor where id = 1;
  end if;
  select c.preferencias into r from mapa.config c where c.id = 1;
  return r;
end
$$;

-- Permissões: só as funções da API ficam acessíveis pela chave publicável.
revoke all on all functions in schema mapa from public;
revoke all on function public.mapa_evento(jsonb) from public;
revoke all on function public.mapa_listar(text, bigint) from public;
revoke all on function public.mapa_detalhe(text, text) from public;
revoke all on function public.mapa_acao(text, text, text, text) from public;
revoke all on function public.mapa_preferencias(text, jsonb) from public;

do $$
declare
  r text;
begin
  foreach r in array array['anon', 'authenticated', 'service_role'] loop
    if exists (select 1 from pg_roles where rolname = r) then
      execute format('grant execute on function public.mapa_evento(jsonb) to %I', r);
      execute format('grant execute on function public.mapa_listar(text, bigint) to %I', r);
      execute format('grant execute on function public.mapa_detalhe(text, text) to %I', r);
      execute format('grant execute on function public.mapa_acao(text, text, text, text) to %I', r);
      execute format('grant execute on function public.mapa_preferencias(text, jsonb) to %I', r);
    end if;
  end loop;
end
$$;

notify pgrst, 'reload schema';

select 'Seu token do Mapa de prompts: ' || token as resultado from mapa.config where id = 1;
