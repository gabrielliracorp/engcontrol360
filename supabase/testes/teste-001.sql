-- Conferência da 001. Roda numa transação que volta atrás: não grava nada.
-- Cada bloco entra como um usuário (role authenticated + o "sub" dele) e confere o que ele consegue fazer.
do $$
declare
  novo uuid := '00000000-0000-4000-8000-000000000001';
  adm uuid; env uuid; exc uuid; foto text; n int; ok boolean;
begin
  select id into adm from public.profiles where 'usuario_gerenciar' = any(permissoes) and ativo limit 1;
  select id into env from public.profiles where 'foto_upload' = any(permissoes) and not 'foto_excluir' = any(permissoes) limit 1;
  select id into exc from public.profiles where 'foto_excluir' = any(permissoes) and not 'obra_excluir' = any(permissoes) limit 1;
  select storage_path into foto from public.fotos limit 1;
  assert adm is not null and env is not null and exc is not null and foto is not null, 'faltam usuarios de teste';
  insert into auth.users (id, email, aud, role) values (novo, 'teste-001@exemplo.invalid', 'authenticated', 'authenticated');
  assert (select cardinality(permissoes) from public.profiles where id = novo) = 0, 'conta nova nasceu com permissao';
  perform set_config('storage.allow_delete_query', 'true', true);

  -- conta nova: nao le, nao se promove, nao envia, nao apaga
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', novo, 'role', 'authenticated')::text, true);
  update public.profiles set permissoes = array['obra_excluir','usuario_gerenciar'] where id = novo;
  get diagnostics n = row_count; assert n = 0, 'conta nova se promoveu';
  assert (select count(*) from public.obras) = 0, 'conta nova le obras';
  assert (select count(*) from public.fotos) = 0, 'conta nova le fotos';
  assert (select count(*) from public.profiles) = 1, 'conta nova le outras fichas';
  assert (select count(*) from storage.objects) = 0, 'conta nova lista arquivos';
  delete from storage.objects where bucket_id = 'fotos' and name = foto;
  get diagnostics n = row_count; assert n = 0, 'conta nova apagou arquivo';
  begin
    insert into storage.objects (bucket_id, name, owner_id) values ('fotos', 'teste/novo.jpg', novo::text); ok := true;
  exception when insufficient_privilege then ok := false; end;
  assert not ok, 'conta nova enviou arquivo';

  -- quem envia mas nao exclui
  perform set_config('request.jwt.claims', json_build_object('sub', env, 'role', 'authenticated')::text, true);
  assert (select count(*) from public.obras) > 0, 'liberado nao le obras';
  update public.profiles set permissoes = array_append(permissoes, 'obra_excluir') where id = env;
  get diagnostics n = row_count; assert n = 0, 'usuario mudou a propria permissao';
  insert into storage.objects (bucket_id, name, owner_id) values ('fotos', 'teste/env.jpg', env::text);
  delete from storage.objects where bucket_id = 'fotos' and name = foto;
  get diagnostics n = row_count; assert n = 0, 'sem foto_excluir apagou foto';
  delete from storage.objects where bucket_id = 'fotos' and name = 'teste/env.jpg';
  get diagnostics n = row_count; assert n = 1, 'nao limpou o proprio envio que falhou';
  delete from storage.objects where bucket_id = 'plantas';
  get diagnostics n = row_count; assert n = 0, 'sem planta_alterar apagou planta';
  insert into public.auditoria (usuario_id, usuario_nome, acao, entidade, descricao) values (env, 't', 'login', 'sistema', 't');

  -- quem exclui foto continua excluindo
  perform set_config('request.jwt.claims', json_build_object('sub', exc, 'role', 'authenticated')::text, true);
  delete from storage.objects where bucket_id = 'fotos' and name = foto;
  get diagnostics n = row_count; assert n = 1, 'quem exclui foto nao conseguiu';

  -- administrador continua mudando permissoes
  perform set_config('request.jwt.claims', json_build_object('sub', adm, 'role', 'authenticated')::text, true);
  update public.profiles set cargo = cargo where id = env;
  get diagnostics n = row_count; assert n = 1, 'administrador nao muda ficha';
  perform set_config('role', 'postgres', true);
end $$;
