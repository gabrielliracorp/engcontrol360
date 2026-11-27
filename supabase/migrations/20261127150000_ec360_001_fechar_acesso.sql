-- 001: fecha o acesso aberto do EngControl 360 (27/11/2026).
-- Antes: qualquer conta (o cadastro é aberto) podia mudar as próprias permissões, ler tudo e apagar arquivos.
-- Agora: ninguém muda a própria permissão (só quem gerencia usuários), conta nova nasce sem permissão nenhuma e não lê
-- nada, e no armazenamento só envia, troca ou apaga quem tem a permissão. Quem já estava liberado continua igual.

create or replace function public.liberado() returns boolean
language sql stable security definer set search_path = public as $$
  select exists (select 1 from public.profiles p
                  where p.id = auth.uid() and p.ativo is true and coalesce(cardinality(p.permissoes), 0) > 0)
$$;

-- conta nova entra como pedido pendente (o primeiro usuário do sistema continua administrador)
create or replace function public.handle_new_user() returns trigger
language plpgsql security definer set search_path = public as $$
declare v_eh_primeiro boolean;
begin
  select not exists (select 1 from public.profiles) into v_eh_primeiro;
  insert into public.profiles (id, email, nome, cargo, perfil, permissoes, ativo)
  values (
    new.id, new.email,
    coalesce(new.raw_user_meta_data->>'nome', new.email),
    new.raw_user_meta_data->>'cargo',
    case when v_eh_primeiro then 'admin' else 'visualizador' end,
    case when v_eh_primeiro then array[
      'obra_criar','obra_editar','obra_excluir','planta_alterar',
      'ponto_criar','ponto_editar','ponto_excluir',
      'foto_upload','foto_excluir',
      'marcacao_criar','marcacao_editar_propria','marcacao_editar_outros',
      'marcacao_excluir_propria','marcacao_excluir_outros',
      'marcacao_resolver','resposta_criar',
      'usuario_gerenciar','backup_exportar','backup_importar',
      'auditoria_ver','relatorio_gerar'
    ] else array[]::text[] end,
    true
  );
  return new;
end; $$;

-- fichas: só o próprio dono (para ver que está pendente) ou quem está liberado lê; só quem gerencia usuários muda
drop policy if exists atualizar_proprio_profile on public.profiles;
drop policy if exists ler_profiles on public.profiles;
create policy ler_profiles on public.profiles for select to authenticated using (id = auth.uid() or public.liberado());

drop policy if exists ler_obras on public.obras;
create policy ler_obras on public.obras for select to authenticated using (public.liberado());
drop policy if exists ler_pontos on public.pontos;
create policy ler_pontos on public.pontos for select to authenticated using (public.liberado());
drop policy if exists ler_fotos on public.fotos;
create policy ler_fotos on public.fotos for select to authenticated using (public.liberado());
drop policy if exists ler_marcacoes on public.marcacoes;
create policy ler_marcacoes on public.marcacoes for select to authenticated using (public.liberado());
drop policy if exists ler_respostas on public.respostas;
create policy ler_respostas on public.respostas for select to authenticated using (public.liberado());
drop policy if exists ler_plantas on public.plantas;
create policy ler_plantas on public.plantas for select to authenticated using (public.liberado());

drop policy if exists gravar_auditoria on public.auditoria;
create policy gravar_auditoria on public.auditoria for insert to authenticated
  with check (public.liberado() and usuario_id = auth.uid());

-- armazenamento (o endereço público de cada foto continua abrindo: balde público não passa por estas regras)
drop policy if exists fotos_select on storage.objects;
create policy fotos_select on storage.objects for select to authenticated
  using (bucket_id = 'fotos' and public.liberado());
drop policy if exists fotos_insert on storage.objects;
create policy fotos_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'fotos' and public.tem_permissao('foto_upload'));
drop policy if exists fotos_update on storage.objects;
create policy fotos_update on storage.objects for update to authenticated
  using (bucket_id = 'fotos' and public.tem_permissao('foto_excluir'))
  with check (bucket_id = 'fotos' and public.tem_permissao('foto_excluir'));
-- apaga quem pode excluir foto, ponto ou obra; quem enviou só limpa o arquivo que não chegou a virar foto
drop policy if exists fotos_delete on storage.objects;
create policy fotos_delete on storage.objects for delete to authenticated
  using (bucket_id = 'fotos' and (
    public.tem_permissao('foto_excluir') or public.tem_permissao('ponto_excluir') or public.tem_permissao('obra_excluir')
    or (owner_id = auth.uid()::text and public.liberado()
        and not exists (select 1 from public.fotos f where f.storage_path = objects.name))));

drop policy if exists plantas_select on storage.objects;
create policy plantas_select on storage.objects for select to authenticated
  using (bucket_id = 'plantas' and public.liberado());
drop policy if exists plantas_insert on storage.objects;
create policy plantas_insert on storage.objects for insert to authenticated
  with check (bucket_id = 'plantas' and public.tem_permissao('planta_alterar'));
drop policy if exists plantas_update on storage.objects;
create policy plantas_update on storage.objects for update to authenticated
  using (bucket_id = 'plantas' and public.tem_permissao('planta_alterar'))
  with check (bucket_id = 'plantas' and public.tem_permissao('planta_alterar'));
drop policy if exists plantas_delete on storage.objects;
create policy plantas_delete on storage.objects for delete to authenticated
  using (bucket_id = 'plantas' and (public.tem_permissao('planta_alterar') or public.tem_permissao('obra_excluir')));
