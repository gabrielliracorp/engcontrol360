-- Volta as regras para como estavam antes da 001 (reabre a falha; usar só se a 001 quebrar o uso).
begin;
create policy atualizar_proprio_profile on public.profiles for update to authenticated using (id = auth.uid()) with check (id = auth.uid());
drop policy ler_profiles on public.profiles;
create policy ler_profiles on public.profiles for select to authenticated using (true);
drop policy ler_obras on public.obras;       create policy ler_obras on public.obras for select to authenticated using (true);
drop policy ler_pontos on public.pontos;     create policy ler_pontos on public.pontos for select to authenticated using (true);
drop policy ler_fotos on public.fotos;       create policy ler_fotos on public.fotos for select to authenticated using (true);
drop policy ler_marcacoes on public.marcacoes; create policy ler_marcacoes on public.marcacoes for select to authenticated using (true);
drop policy ler_respostas on public.respostas; create policy ler_respostas on public.respostas for select to authenticated using (true);
drop policy ler_plantas on public.plantas;   create policy ler_plantas on public.plantas for select to authenticated using (true);
drop policy gravar_auditoria on public.auditoria;
create policy gravar_auditoria on public.auditoria for insert to authenticated with check (true);
drop policy fotos_select on storage.objects; create policy fotos_select on storage.objects for select to public using (bucket_id = 'fotos');
drop policy fotos_insert on storage.objects; create policy fotos_insert on storage.objects for insert to authenticated with check (bucket_id = 'fotos');
drop policy fotos_update on storage.objects; create policy fotos_update on storage.objects for update to authenticated using (bucket_id = 'fotos');
drop policy fotos_delete on storage.objects; create policy fotos_delete on storage.objects for delete to authenticated using (bucket_id = 'fotos');
drop policy plantas_select on storage.objects; create policy plantas_select on storage.objects for select to public using (bucket_id = 'plantas');
drop policy plantas_insert on storage.objects; create policy plantas_insert on storage.objects for insert to authenticated with check (bucket_id = 'plantas');
drop policy plantas_update on storage.objects; create policy plantas_update on storage.objects for update to authenticated using (bucket_id = 'plantas');
drop policy plantas_delete on storage.objects; create policy plantas_delete on storage.objects for delete to authenticated using (bucket_id = 'plantas');
create or replace function public.handle_new_user() returns trigger language plpgsql security definer as $$
declare v_eh_primeiro boolean;
begin
  select not exists (select 1 from public.profiles) into v_eh_primeiro;
  insert into public.profiles (id, email, nome, cargo, perfil, permissoes, ativo)
  values (new.id, new.email, coalesce(new.raw_user_meta_data->>'nome', new.email), new.raw_user_meta_data->>'cargo',
    case when v_eh_primeiro then 'admin' else 'visualizador' end,
    case when v_eh_primeiro then array['obra_criar','obra_editar','obra_excluir','planta_alterar','ponto_criar','ponto_editar','ponto_excluir',
      'foto_upload','foto_excluir','marcacao_criar','marcacao_editar_propria','marcacao_editar_outros','marcacao_excluir_propria',
      'marcacao_excluir_outros','marcacao_resolver','resposta_criar','usuario_gerenciar','backup_exportar','backup_importar',
      'auditoria_ver','relatorio_gerar'] else array['resposta_criar'] end,
    true);
  return new;
end; $$;
drop function public.liberado();
commit;
