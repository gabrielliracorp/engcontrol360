-- 002: login do PLANEJA IMPACTO e permissão por obra (27/11/2026).
-- Quem entra é quem tem acesso ativo no PLANEJA (a função "entrar-planeja" grava aqui o que a pessoa pode, por 12 horas).
-- Todo mundo que entra vê tudo. Muda só: o master; a engenharia nas obras dela (tudo da obra); o estagiário nas obras
-- dele (sobe foto, marca e responde, sem apagar). Criar e excluir obra e ver a auditoria: só o master.

alter table public.obras add column if not exists planeja_codigo text;
update public.obras set planeja_codigo = 'iguatu'    where id = '2b433035-90bc-487b-b7da-b7915540ba45' and planeja_codigo is null;
update public.obras set planeja_codigo = 'horto'     where id = 'df7f40e4-ede7-4b73-8a50-343e0cb411d7' and planeja_codigo is null;
update public.obras set planeja_codigo = 'itapipoca' where id = '00e5c20d-da50-43db-a934-b95dc6f0b301' and planeja_codigo is null;

alter table public.profiles
  add column if not exists planeja_user_id uuid unique,
  add column if not exists planeja_email text,
  add column if not exists planeja_master boolean not null default false,
  add column if not exists planeja_obras jsonb not null default '{}'::jsonb,
  add column if not exists planeja_lista jsonb,
  add column if not exists planeja_ate timestamptz;
-- contas que já estavam liberadas podem ser ligadas, pelo e-mail, ao login do PLANEJA (o histórico delas continua)
update public.profiles set planeja_email = lower(email)
 where planeja_email is null and planeja_user_id is null and cardinality(permissoes) > 0;

create or replace function public.liberado() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid() and p.ativo is true and p.planeja_user_id is not null and p.planeja_ate > now())
$$;

create or replace function public.eh_master() returns boolean
language sql stable security definer set search_path = public as $$
  select public.liberado() and exists (select 1 from public.profiles p where p.id = auth.uid() and p.planeja_master)
$$;

-- as duas listas são as mesmas de PERMS_NIVEL no index.html
create or replace function public.pode_obra(p_obra uuid, p_perm text) returns boolean
language sql stable security definer set search_path = public as $$
  select public.liberado() and (public.eh_master() or coalesce((
    select case p.planeja_obras ->> o.planeja_codigo
             when 'eng' then p_perm = any (array['obra_editar','planta_alterar','ponto_criar','ponto_editar','ponto_excluir',
                    'foto_upload','foto_excluir','marcacao_criar','marcacao_editar_propria','marcacao_editar_outros',
                    'marcacao_excluir_propria','marcacao_excluir_outros','marcacao_resolver','resposta_criar'])
             when 'estagio' then p_perm = any (array['foto_upload','marcacao_criar','marcacao_editar_propria','resposta_criar'])
             else false
           end
      from public.profiles p, public.obras o
     where p.id = auth.uid() and o.id = p_obra), false))
$$;

create or replace function public.obra_do_ponto(p uuid) returns uuid
language sql stable security definer set search_path = public as $$ select obra_id from public.pontos where id = p $$;
create or replace function public.obra_da_foto(p uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select pt.obra_id from public.fotos f join public.pontos pt on pt.id = f.ponto_id where f.id = p $$;
create or replace function public.obra_da_marcacao(p uuid) returns uuid
language sql stable security definer set search_path = public as $$
  select public.obra_da_foto(foto_id) from public.marcacoes where id = p $$;
-- a pasta do arquivo é o código da obra; nome torto não pode dar erro, só negar
create or replace function public.uuid_ou_nulo(t text) returns uuid
language sql immutable set search_path = public as $$
  select case when t ~ '^[0-9a-fA-F]{8}-([0-9a-fA-F]{4}-){3}[0-9a-fA-F]{12}$' then t::uuid end $$;

-- obras
drop policy if exists criar_obra on public.obras;
create policy criar_obra on public.obras for insert to authenticated with check (public.eh_master());
drop policy if exists editar_obra on public.obras;
create policy editar_obra on public.obras for update to authenticated
  using (public.pode_obra(id, 'obra_editar')) with check (public.pode_obra(id, 'obra_editar'));
drop policy if exists excluir_obra on public.obras;
create policy excluir_obra on public.obras for delete to authenticated using (public.eh_master());

-- só o master liga a obra a um contrato do PLANEJA (quem muda a ligação muda quem pode editar)
create or replace function public.obras_trava_codigo() returns trigger
language plpgsql security definer set search_path = public as $$
begin
  if new.planeja_codigo is distinct from old.planeja_codigo and auth.uid() is not null and not public.eh_master() then
    raise exception 'Só o administrador muda a ligação da obra com o PLANEJA IMPACTO';
  end if;
  return new;
end $$;
drop trigger if exists obras_trava_codigo on public.obras;
create trigger obras_trava_codigo before update on public.obras for each row execute function public.obras_trava_codigo();

-- pontos e plantas
drop policy if exists criar_ponto on public.pontos;
create policy criar_ponto on public.pontos for insert to authenticated with check (public.pode_obra(obra_id, 'ponto_criar'));
drop policy if exists editar_ponto on public.pontos;
create policy editar_ponto on public.pontos for update to authenticated
  using (public.pode_obra(obra_id, 'ponto_editar')) with check (public.pode_obra(obra_id, 'ponto_editar'));
drop policy if exists excluir_ponto on public.pontos;
create policy excluir_ponto on public.pontos for delete to authenticated using (public.pode_obra(obra_id, 'ponto_excluir'));
drop policy if exists alterar_planta on public.plantas;
create policy alterar_planta on public.plantas for all to authenticated
  using (public.pode_obra(obra_id, 'planta_alterar')) with check (public.pode_obra(obra_id, 'planta_alterar'));

-- fotos
drop policy if exists upload_foto on public.fotos;
create policy upload_foto on public.fotos for insert to authenticated with check (
  public.pode_obra(public.obra_do_ponto(ponto_id), 'foto_upload') and criado_por = auth.uid()
  and storage_path like public.obra_do_ponto(ponto_id)::text || '/%');
drop policy if exists excluir_foto on public.fotos;
create policy excluir_foto on public.fotos for delete to authenticated
  using (public.pode_obra(public.obra_do_ponto(ponto_id), 'foto_excluir'));

-- marcações e respostas
drop policy if exists criar_marcacao on public.marcacoes;
create policy criar_marcacao on public.marcacoes for insert to authenticated with check (
  public.pode_obra(public.obra_da_foto(foto_id), 'marcacao_criar') and criado_por = auth.uid());
drop policy if exists editar_marcacao on public.marcacoes;
create policy editar_marcacao on public.marcacoes for update to authenticated using (
  public.pode_obra(public.obra_da_foto(foto_id), 'marcacao_editar_outros')
  or public.pode_obra(public.obra_da_foto(foto_id), 'marcacao_resolver')
  or (criado_por = auth.uid() and public.pode_obra(public.obra_da_foto(foto_id), 'marcacao_editar_propria')))
 with check (
  public.pode_obra(public.obra_da_foto(foto_id), 'marcacao_editar_outros')
  or public.pode_obra(public.obra_da_foto(foto_id), 'marcacao_resolver')
  or (criado_por = auth.uid() and public.pode_obra(public.obra_da_foto(foto_id), 'marcacao_editar_propria')));
drop policy if exists excluir_marcacao on public.marcacoes;
create policy excluir_marcacao on public.marcacoes for delete to authenticated using (
  public.pode_obra(public.obra_da_foto(foto_id), 'marcacao_excluir_outros')
  or (criado_por = auth.uid() and public.pode_obra(public.obra_da_foto(foto_id), 'marcacao_excluir_propria')));
drop policy if exists criar_resposta on public.respostas;
create policy criar_resposta on public.respostas for insert to authenticated with check (
  public.pode_obra(public.obra_da_marcacao(marcacao_id), 'resposta_criar') and usuario_id = auth.uid());

-- fichas: quem muda é só a função de entrada (chave de serviço); cada um lê a sua, o master lê todas
drop policy if exists admin_gerencia_usuarios on public.profiles;
drop policy if exists ler_profiles on public.profiles;
create policy ler_profiles on public.profiles for select to authenticated using (id = auth.uid() or public.eh_master());
drop policy if exists ler_auditoria on public.auditoria;
create policy ler_auditoria on public.auditoria for select to authenticated using (public.eh_master());

-- armazenamento: fotos/<obra>/<ponto>/<foto>.jpg e plantas/<obra>.<ext>
drop policy if exists fotos_insert on storage.objects;
create policy fotos_insert on storage.objects for insert to authenticated with check (
  bucket_id = 'fotos' and public.pode_obra(public.uuid_ou_nulo(split_part(name, '/', 1)), 'foto_upload'));
drop policy if exists fotos_update on storage.objects;
create policy fotos_update on storage.objects for update to authenticated
  using (bucket_id = 'fotos' and public.pode_obra(public.uuid_ou_nulo(split_part(name, '/', 1)), 'foto_excluir'))
  with check (bucket_id = 'fotos' and public.pode_obra(public.uuid_ou_nulo(split_part(name, '/', 1)), 'foto_excluir'));
drop policy if exists fotos_delete on storage.objects;
create policy fotos_delete on storage.objects for delete to authenticated using (
  bucket_id = 'fotos' and (
    public.pode_obra(public.uuid_ou_nulo(split_part(name, '/', 1)), 'foto_excluir')
    or public.pode_obra(public.uuid_ou_nulo(split_part(name, '/', 1)), 'ponto_excluir')
    or public.eh_master()
    or (owner_id = auth.uid()::text and public.liberado()
        and not exists (select 1 from public.fotos f where f.storage_path = objects.name))));
drop policy if exists plantas_insert on storage.objects;
create policy plantas_insert on storage.objects for insert to authenticated with check (
  bucket_id = 'plantas' and public.pode_obra(public.uuid_ou_nulo(split_part(name, '.', 1)), 'planta_alterar'));
drop policy if exists plantas_update on storage.objects;
create policy plantas_update on storage.objects for update to authenticated
  using (bucket_id = 'plantas' and public.pode_obra(public.uuid_ou_nulo(split_part(name, '.', 1)), 'planta_alterar'))
  with check (bucket_id = 'plantas' and public.pode_obra(public.uuid_ou_nulo(split_part(name, '.', 1)), 'planta_alterar'));
drop policy if exists plantas_delete on storage.objects;
create policy plantas_delete on storage.objects for delete to authenticated using (
  bucket_id = 'plantas' and (public.pode_obra(public.uuid_ou_nulo(split_part(name, '.', 1)), 'planta_alterar') or public.eh_master()));

drop function if exists public.tem_permissao(text);
