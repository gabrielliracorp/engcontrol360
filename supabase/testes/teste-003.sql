-- Conferência da 003 e do reverter. Roda numa transação que volta atrás: não grava nada.
begin;
create temp table antes on commit drop as select (select string_agg(relname || ' ' || array_to_string(relacl, ' '), '; ' order by relname) from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r') || ' | ' || (select string_agg(policyname || ' ' || coalesce(qual,'') || coalesce(with_check,''), '; ' order by policyname) from pg_policies where schemaname = 'storage') as t;

insert into auth.users (id, email, aud, role) values ('00000000-0000-4000-8000-00000000000a', 'teste-003@exemplo.invalid', 'authenticated', 'authenticated');
update public.profiles set planeja_user_id = id, planeja_ate = now() + interval '1 hour', ativo = true, planeja_master = true where id = '00000000-0000-4000-8000-00000000000a';

do $$
declare m uuid := '00000000-0000-4000-8000-00000000000a'; pm uuid; o uuid; ok boolean; n int;
begin
  select p.obra_id, p.id into o, pm from public.pontos p limit 1;
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', m)::text, true);
  -- tabela: incluir
  begin insert into public.pontos (obra_id, nome, x, y, numero, criado_por) values (o, 'teste', 1, 1, 998, m); ok := true;
  exception when insufficient_privilege then ok := false; end;
  assert ok = true, 'antes: incluir ponto';
  -- tabela: editar
  begin update public.obras set obs = obs where id = o; get diagnostics n = row_count; ok := n = 1;
  exception when insufficient_privilege then ok := false; end;
  assert ok = true, 'antes: editar obra';
  -- tabela: apagar
  begin delete from public.pontos where numero = 998; ok := true; exception when insufficient_privilege then ok := false; end;
  assert ok = true, 'antes: apagar ponto';
  -- arquivo: enviar
  begin insert into storage.objects (bucket_id, name, owner_id) values ('fotos', o || '/' || pm || '/antes.jpg', m::text); ok := true;
  exception when insufficient_privilege then ok := false; end;
  assert ok = true, 'antes: enviar arquivo';
  -- ler continua
  assert (select count(*) from public.obras) = 3 and (select count(*) from public.fotos) > 0, 'antes: parou de ler';
  assert (select count(*) from storage.objects where bucket_id = 'fotos') > 0, 'antes: parou de ver os arquivos';
  perform set_config('role', 'postgres', true);
end $$;
-- EngControl 360 só consulta: o sistema passou a viver dentro do PLANEJA IMPACTO (virada).
-- Ler continua igual; ninguém logado grava mais aqui. As funções do servidor (entrada pelo PLANEJA) e o roteiro de
-- volta (chave de serviço / postgres) continuam gravando. Desfazer: supabase/reverter/reverter-003.sql.
-- tabelas: tira a permissão de gravar (a tela antiga recebe erro, em vez de fingir que salvou)
revoke insert, update, delete on public.obras, public.plantas, public.pontos, public.fotos, public.marcacoes,
  public.respostas, public.auditoria, public.profiles from anon, authenticated;
-- arquivos: uma trava por cima das regras de antes, que ficam como estão
drop policy if exists so_consulta_incluir on storage.objects;
create policy so_consulta_incluir on storage.objects as restrictive for insert to anon, authenticated
  with check (bucket_id not in ('fotos', 'plantas'));
drop policy if exists so_consulta_trocar on storage.objects;
create policy so_consulta_trocar on storage.objects as restrictive for update to anon, authenticated
  using (bucket_id not in ('fotos', 'plantas'));
drop policy if exists so_consulta_apagar on storage.objects;
create policy so_consulta_apagar on storage.objects as restrictive for delete to anon, authenticated
  using (bucket_id not in ('fotos', 'plantas'));


do $$
declare m uuid := '00000000-0000-4000-8000-00000000000a'; pm uuid; o uuid; ok boolean; n int;
begin
  select p.obra_id, p.id into o, pm from public.pontos p limit 1;
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', m)::text, true);
  -- tabela: incluir
  begin insert into public.pontos (obra_id, nome, x, y, numero, criado_por) values (o, 'teste', 1, 1, 998, m); ok := true;
  exception when insufficient_privilege then ok := false; end;
  assert ok = false, 'depois: incluir ponto';
  -- tabela: editar
  begin update public.obras set obs = obs where id = o; get diagnostics n = row_count; ok := n = 1;
  exception when insufficient_privilege then ok := false; end;
  assert ok = false, 'depois: editar obra';
  -- tabela: apagar
  begin delete from public.pontos where numero = 998; ok := true; exception when insufficient_privilege then ok := false; end;
  assert ok = false, 'depois: apagar ponto';
  -- arquivo: enviar
  begin insert into storage.objects (bucket_id, name, owner_id) values ('fotos', o || '/' || pm || '/depois.jpg', m::text); ok := true;
  exception when insufficient_privilege then ok := false; end;
  assert ok = false, 'depois: enviar arquivo';
  -- ler continua
  assert (select count(*) from public.obras) = 3 and (select count(*) from public.fotos) > 0, 'depois: parou de ler';
  assert (select count(*) from storage.objects where bucket_id = 'fotos') > 0, 'depois: parou de ver os arquivos';
  perform set_config('role', 'postgres', true);
end $$;
-- Reabre a gravação no EngControl antigo, como antes da 003. Usar só depois de pôr o novo em só consulta e rodar a volta.
grant insert, update, delete on public.obras, public.plantas, public.pontos, public.fotos, public.marcacoes,
  public.respostas, public.auditoria, public.profiles to anon, authenticated;
drop policy if exists so_consulta_incluir on storage.objects;
drop policy if exists so_consulta_trocar on storage.objects;
drop policy if exists so_consulta_apagar on storage.objects;

do $$ declare a text; b text; begin select t into a from antes; select (select string_agg(relname || ' ' || array_to_string(relacl, ' '), '; ' order by relname) from pg_class where relnamespace = 'public'::regnamespace and relkind = 'r') || ' | ' || (select string_agg(policyname || ' ' || coalesce(qual,'') || coalesce(with_check,''), '; ' order by policyname) from pg_policies where schemaname = 'storage') into b; assert a = b, 'o reverter nao devolveu igual'; end $$;

do $$
declare m uuid := '00000000-0000-4000-8000-00000000000a'; pm uuid; o uuid; ok boolean; n int;
begin
  select p.obra_id, p.id into o, pm from public.pontos p limit 1;
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', m)::text, true);
  -- tabela: incluir
  begin insert into public.pontos (obra_id, nome, x, y, numero, criado_por) values (o, 'teste', 1, 1, 998, m); ok := true;
  exception when insufficient_privilege then ok := false; end;
  assert ok = true, 'revertido: incluir ponto';
  -- tabela: editar
  begin update public.obras set obs = obs where id = o; get diagnostics n = row_count; ok := n = 1;
  exception when insufficient_privilege then ok := false; end;
  assert ok = true, 'revertido: editar obra';
  -- tabela: apagar
  begin delete from public.pontos where numero = 998; ok := true; exception when insufficient_privilege then ok := false; end;
  assert ok = true, 'revertido: apagar ponto';
  -- arquivo: enviar
  begin insert into storage.objects (bucket_id, name, owner_id) values ('fotos', o || '/' || pm || '/revertido.jpg', m::text); ok := true;
  exception when insufficient_privilege then ok := false; end;
  assert ok = true, 'revertido: enviar arquivo';
  -- ler continua
  assert (select count(*) from public.obras) = 3 and (select count(*) from public.fotos) > 0, 'revertido: parou de ler';
  assert (select count(*) from storage.objects where bucket_id = 'fotos') > 0, 'revertido: parou de ver os arquivos';
  perform set_config('role', 'postgres', true);
end $$;
select 'teste-003 OK' as resultado;
rollback;
