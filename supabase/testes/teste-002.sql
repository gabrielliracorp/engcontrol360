-- Conferência da 002. Roda numa transação que volta atrás: não grava nada.
-- Cria quatro pessoas de teste (master, engenharia e estagiário de UMA obra, e quem só vê) e confere o que cada uma faz.
do $$
declare
  m uuid := '00000000-0000-4000-8000-00000000000a';
  e uuid := '00000000-0000-4000-8000-00000000000b';
  s uuid := '00000000-0000-4000-8000-00000000000c';
  v uuid := '00000000-0000-4000-8000-00000000000d';
  minha uuid; outra uuid; pm uuid; po uuid; fm text; fid uuid; mid uuid; n int; ok boolean; u uuid; cod text;
begin
  select o.id, o.planeja_codigo into minha, cod from public.obras o
   where exists (select 1 from public.pontos p join public.fotos f on f.ponto_id = p.id where p.obra_id = o.id)
   order by o.nome limit 1;
  select o.id into outra from public.obras o where o.id <> minha
     and exists (select 1 from public.pontos p join public.fotos f on f.ponto_id = p.id where p.obra_id = o.id) limit 1;
  select p.id, f.id, f.storage_path into pm, fid, fm from public.pontos p join public.fotos f on f.ponto_id = p.id where p.obra_id = minha limit 1;
  select p.id into po from public.pontos p where p.obra_id = outra limit 1;
  assert minha is not null and outra is not null and cod is not null, 'faltam obras ligadas';
  assert (select count(*) from public.obras where planeja_codigo is not null) = 3, 'as tres obras deviam estar ligadas';

  foreach u in array array[m, e, s, v] loop
    insert into auth.users (id, email, aud, role) values (u, u::text || '@exemplo.invalid', 'authenticated', 'authenticated');
    update public.profiles set planeja_user_id = u, planeja_ate = now() + interval '1 hour', ativo = true where id = u;
  end loop;
  update public.profiles set planeja_master = true where id = m;
  update public.profiles set planeja_obras = jsonb_build_object(cod, 'eng') where id = e;
  update public.profiles set planeja_obras = jsonb_build_object(cod, 'estagio') where id = s;
  perform set_config('storage.allow_delete_query', 'true', true);
  perform set_config('role', 'authenticated', true);

  -- quem so ve
  perform set_config('request.jwt.claims', json_build_object('sub', v)::text, true);
  assert (select count(*) from public.obras) = 3 and (select count(*) from public.fotos) > 0, 'quem so ve nao le';
  assert (select count(*) from public.profiles) = 1, 'quem so ve le outras fichas';
  delete from public.fotos; get diagnostics n = row_count; assert n = 0, 'quem so ve apagou foto';
  delete from public.pontos; get diagnostics n = row_count; assert n = 0, 'quem so ve apagou ponto';
  update public.obras set obs = 'x'; get diagnostics n = row_count; assert n = 0, 'quem so ve editou obra';
  delete from storage.objects; get diagnostics n = row_count; assert n = 0, 'quem so ve apagou arquivo';
  update public.profiles set planeja_master = true where id = v; get diagnostics n = row_count; assert n = 0, 'quem so ve virou master';
  begin insert into storage.objects (bucket_id, name, owner_id) values ('fotos', minha || '/' || pm || '/v.jpg', v::text); ok := true;
  exception when insufficient_privilege then ok := false; end; assert not ok, 'quem so ve enviou arquivo';

  -- estagiario: sobe foto e marca na obra dele; nao apaga; nada na outra obra
  perform set_config('request.jwt.claims', json_build_object('sub', s)::text, true);
  insert into storage.objects (bucket_id, name, owner_id) values ('fotos', minha || '/' || pm || '/s.jpg', s::text);
  insert into public.fotos (ponto_id, data, storage_path, nome_arquivo, criado_por) values (pm, current_date, minha || '/' || pm || '/s.jpg', 's.jpg', s);
  insert into public.marcacoes (foto_id, numero, titulo, yaw, pitch, status, criado_por) values (fid, 99, 't', 0, 0, 'aberta', s) returning id into mid;
  insert into public.respostas (marcacao_id, autor, origem, texto, usuario_id) values (mid, 's', 'obra', 't', s);
  update public.marcacoes set titulo = 'meu' where id = mid; get diagnostics n = row_count; assert n = 1, 'estagiario nao editou a propria';
  delete from public.marcacoes where id = mid; get diagnostics n = row_count; assert n = 0, 'estagiario apagou marcacao';
  delete from public.fotos; get diagnostics n = row_count; assert n = 0, 'estagiario apagou foto';
  delete from storage.objects where name = fm; get diagnostics n = row_count; assert n = 0, 'estagiario apagou arquivo';
  delete from public.pontos; get diagnostics n = row_count; assert n = 0, 'estagiario apagou ponto';
  begin insert into public.pontos (obra_id, nome, x, y, numero, criado_por) values (minha, 't', 1, 1, 999, s); ok := true;
  exception when insufficient_privilege then ok := false; end; assert not ok, 'estagiario criou ponto';
  begin insert into storage.objects (bucket_id, name, owner_id) values ('fotos', outra || '/' || po || '/s.jpg', s::text); ok := true;
  exception when insufficient_privilege then ok := false; end; assert not ok, 'estagiario enviou em outra obra';
  begin insert into public.fotos (ponto_id, data, storage_path, nome_arquivo, criado_por) values (po, current_date, outra || '/x.jpg', 'x', s); ok := true;
  exception when insufficient_privilege then ok := false; end; assert not ok, 'estagiario gravou foto em outra obra';

  -- engenharia: tudo na obra dela, nada na outra
  perform set_config('request.jwt.claims', json_build_object('sub', e)::text, true);
  insert into public.pontos (obra_id, nome, x, y, numero, criado_por) values (minha, 't', 1, 1, 999, e);
  update public.obras set obs = 'x' where id = minha; get diagnostics n = row_count; assert n = 1, 'eng nao editou a obra dela';
  update public.obras set obs = 'x' where id = outra; get diagnostics n = row_count; assert n = 0, 'eng editou outra obra';
  begin update public.obras set planeja_codigo = 'outro' where id = minha; ok := true; exception when raise_exception then ok := false; end;
  assert not ok, 'eng mudou a ligacao da obra';
  begin update public.pontos set obra_id = outra where id = pm; ok := true; exception when insufficient_privilege then ok := false; end;
  assert not ok, 'eng moveu ponto para outra obra';
  delete from public.obras where id = minha; get diagnostics n = row_count; assert n = 0, 'eng excluiu obra';
  insert into storage.objects (bucket_id, name, owner_id) values ('plantas', minha || '.teste', e::text);
  begin insert into storage.objects (bucket_id, name, owner_id) values ('plantas', outra || '.teste', e::text); ok := true;
  exception when insufficient_privilege then ok := false; end; assert not ok, 'eng enviou planta em outra obra';
  delete from public.marcacoes where id = mid; get diagnostics n = row_count; assert n = 1, 'eng nao apagou marcacao';
  delete from storage.objects where name = fm; get diagnostics n = row_count; assert n = 1, 'eng nao apagou arquivo da obra';
  delete from storage.objects where bucket_id = 'fotos' and name like outra || '/%'; get diagnostics n = row_count; assert n = 0, 'eng apagou arquivo de outra obra';
  delete from public.fotos where id = fid; get diagnostics n = row_count; assert n = 1, 'eng nao apagou foto';
  delete from public.fotos where ponto_id = po; get diagnostics n = row_count; assert n = 0, 'eng apagou foto de outra obra';
  assert (select count(*) from public.auditoria) = 0, 'eng leu auditoria';

  -- master: tudo
  perform set_config('request.jwt.claims', json_build_object('sub', m)::text, true);
  update public.obras set obs = 'm' where id = outra; get diagnostics n = row_count; assert n = 1, 'master nao editou';
  insert into public.obras (nome, planeja_codigo, criado_por) values ('teste', 'teste', m);
  delete from public.obras where nome = 'teste'; get diagnostics n = row_count; assert n = 1, 'master nao excluiu';
  assert (select count(*) from public.profiles) >= 4, 'master nao le as fichas';

  -- acesso vencido: nao le nem grava
  perform set_config('role', 'postgres', true);
  update public.profiles set planeja_ate = now() - interval '1 minute' where id in (e, m);
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', e)::text, true);
  assert (select count(*) from public.obras) = 0, 'vencido ainda le';
  perform set_config('request.jwt.claims', json_build_object('sub', m)::text, true);
  delete from public.fotos; get diagnostics n = row_count; assert n = 0, 'master vencido apagou';

  -- conta antiga, so com a senha daqui (sem passar pelo PLANEJA): nada
  perform set_config('role', 'postgres', true);
  update public.profiles set planeja_user_id = null, planeja_ate = null, permissoes = array['foto_excluir'] where id = v;
  perform set_config('role', 'authenticated', true);
  perform set_config('request.jwt.claims', json_build_object('sub', v)::text, true);
  assert (select count(*) from public.obras) = 0, 'conta sem PLANEJA le';
  perform set_config('role', 'postgres', true);
end $$;
