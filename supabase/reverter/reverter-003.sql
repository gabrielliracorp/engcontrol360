-- Reabre a gravação no EngControl antigo, como antes da 003. Usar só depois de pôr o novo em só consulta e rodar a volta.
begin;
grant insert, update, delete on public.obras, public.plantas, public.pontos, public.fotos, public.marcacoes,
  public.respostas, public.auditoria, public.profiles to anon, authenticated;
drop policy if exists so_consulta_incluir on storage.objects;
drop policy if exists so_consulta_trocar on storage.objects;
drop policy if exists so_consulta_apagar on storage.objects;
commit;
