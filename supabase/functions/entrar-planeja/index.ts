// Só liga a regra (entrar.js) ao ambiente. A conferência de quem chama é feita lá, com o token do PLANEJA IMPACTO,
// por isso verify_jwt = false (config.toml).
import { createClient } from 'npm:@supabase/supabase-js@2';
import { atender } from './entrar.js';

const admin = createClient(Deno.env.get('SUPABASE_URL')!, Deno.env.get('SUPABASE_SERVICE_ROLE_KEY')!, {
  auth: { persistSession: false, autoRefreshToken: false },
});

Deno.serve((req) => atender(req, {
  buscar: fetch,
  admin,
  agora: () => Date.now(),
  senhaAleatoria: () => crypto.randomUUID() + crypto.randomUUID(),
}));
