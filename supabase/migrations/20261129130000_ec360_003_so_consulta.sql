-- EngControl 360 só consulta: o sistema passou a viver dentro do PLANEJA IMPACTO (virada).
-- Ler continua igual; ninguém logado grava mais aqui. As funções do servidor (entrada pelo PLANEJA) e o roteiro de
-- volta (chave de serviço / postgres) continuam gravando. Desfazer: supabase/reverter/reverter-003.sql.
begin;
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
commit;
