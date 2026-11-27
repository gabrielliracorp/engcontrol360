// Entrada no EngControl 360 com o login do PLANEJA IMPACTO.
// Recebe o token de uma sessão do PLANEJA, confere no PLANEJA quem é a pessoa e o que ela tem, grava na ficha daqui
// (por 12 horas) e devolve um código de uso único que a tela troca por uma sessão do EngControl.

// endereço e chave PÚBLICA do banco do PLANEJA (a mesma que vai no navegador; quem protege é a RLS de lá + o token)
export const PLANEJA_URL = 'https://fuxmorjkwhrmhxkrlptx.supabase.co';
export const PLANEJA_ANON = 'eyJhbGciOiJIUzI1NiIsInR5cCI6IkpXVCJ9.eyJpc3MiOiJzdXBhYmFzZSIsInJlZiI6ImZ1eG1vcmprd2hybWh4a3JscHR4Iiwicm9sZSI6ImFub24iLCJpYXQiOjE3ODkyMzA1NzQsImV4cCI6MjEwNDgwNjU3NH0.nj-W5V4UiQJjvwk5oGd0LVjZ3bBgbDGoX86VJvlecdQ';
export const VALIDADE_MS = 12 * 60 * 60 * 1000;
const ORIGENS = ['https://engcontrol360-blush.vercel.app', 'https://impacto-gestao-obras.vercel.app'];

// O que a pessoa é em cada obra dela. Soma o perfil principal com os adicionais; vale o maior.
// Engenharia = 'eng'; estagiário = 'estagio'; almoxarife, RH e compras não editam (entram só para ver).
export function acessoDoPerfil(perfil, papeis, obras) {
  const master = perfil.papel === 'master';
  const principal = perfil.papel_codigo || (perfil.papel === 'engenharia' ? 'eng' : perfil.papel);
  let nivel = '';
  for (const cod of [principal, ...(Array.isArray(perfil.perfis_extra) ? perfil.perfis_extra : [])]) {
    const p = (papeis || []).find(x => x.codigo === cod);
    if (cod === 'estagio' || /estagi/i.test((p && p.nome) || '')) { if (!nivel) nivel = 'estagio'; continue; }
    if (cod === 'almox' || cod === 'rh' || cod === 'compras') continue;
    if (p ? p.base === 'engenharia' : cod === 'eng') nivel = 'eng';
  }
  const dela = {};
  if (!master && nivel) {
    for (const id of perfil.obras || []) {
      const o = (obras || []).find(x => x.id === id);
      if (o && o.codigo && !o.excluido) dela[o.codigo] = nivel;
    }
  }
  return { master, obras: dela };
}

function resposta(origem, status, corpo) {
  const h = { 'Content-Type': 'application/json', 'Vary': 'Origin' };
  if (ORIGENS.includes(origem)) {
    h['Access-Control-Allow-Origin'] = origem;
    h['Access-Control-Allow-Headers'] = 'authorization, apikey, content-type, x-client-info';
    h['Access-Control-Allow-Methods'] = 'POST, OPTIONS';
  }
  return new Response(corpo === null ? null : JSON.stringify(corpo), { status, headers: h });
}

class Recusa extends Error { constructor(status, msg) { super(msg); this.status = status; } }
// erro do banco daqui não pode virar "não achei": a pessoa ganharia uma ficha nova
function ok(r) { if (r.error) throw new Error(r.error.message); return r.data; }

async function planeja(buscar, caminho, token) {
  const r = await buscar(PLANEJA_URL + caminho, { headers: { apikey: PLANEJA_ANON, Authorization: 'Bearer ' + token } });
  if (r.status === 401 || r.status === 403) throw new Recusa(401, 'Sua sessão do PLANEJA IMPACTO venceu. Entre de novo.');
  if (!r.ok) throw new Recusa(502, 'O PLANEJA IMPACTO não respondeu. Tente de novo em instantes.');
  return r.json();
}

export async function entrar(token, { buscar, admin, agora, senhaAleatoria }) {
  const u = await planeja(buscar, '/auth/v1/user', token);
  if (!u || !u.id || !u.email) throw new Recusa(401, 'Sua sessão do PLANEJA IMPACTO venceu. Entre de novo.');
  const email = String(u.email).toLowerCase();
  const [perfis, papeis, obras] = await Promise.all([
    planeja(buscar, `/rest/v1/gobras_perfis?user_id=eq.${encodeURIComponent(u.id)}&select=nome,papel,papel_codigo,perfis_extra,obras,ativo`, token),
    planeja(buscar, '/rest/v1/gobras_papeis?select=codigo,nome,base', token),
    planeja(buscar, '/rest/v1/gobras_obras?select=id,codigo,nome,excluido&order=nome', token),
  ]);
  const perfil = perfis[0];

  const fichas = () => admin.from('profiles').select('id,email,planeja_user_id,planeja_email');
  let ficha = ok(await fichas().eq('planeja_user_id', u.id).maybeSingle());
  if (!perfil || !perfil.ativo) {
    if (ficha) ok(await admin.from('profiles').update({ ativo: false, planeja_ate: null }).eq('id', ficha.id));
    throw new Recusa(403, 'Seu acesso ao PLANEJA IMPACTO está desativado.');
  }

  if (!ficha) {
    // conta que já existia no EngControl: liga pelo e-mail e troca a senha antiga (daqui em diante vale a do PLANEJA)
    ficha = ok(await fichas().eq('planeja_email', email).is('planeja_user_id', null).maybeSingle());
    if (ficha) ok(await admin.auth.admin.updateUserById(ficha.id, { password: senhaAleatoria() }));
  }
  if (!ficha) {
    const sobra = ok(await fichas().eq('email', email).maybeSingle());
    if (sobra) {
      // cadastro feito por fora e nunca liberado, com o e-mail desta pessoa: não pode herdar o acesso dela
      if (sobra.planeja_user_id || sobra.planeja_email) throw new Recusa(409, 'Este e-mail já está ligado a outro usuário do EngControl. Avise o administrador.');
      ok(await admin.auth.admin.deleteUser(sobra.id));
    }
    const novo = ok(await admin.auth.admin.createUser({ email, password: senhaAleatoria(), email_confirm: true, user_metadata: { nome: perfil.nome } }));
    ficha = { id: novo.user.id, email };
  }

  const acesso = acessoDoPerfil(perfil, papeis, obras);
  const niveis = Object.values(acesso.obras);
  const principal = (papeis || []).find(p => p.codigo === (perfil.papel_codigo || (perfil.papel === 'engenharia' ? 'eng' : perfil.papel)));
  ok(await admin.from('profiles').update({
    nome: perfil.nome || email,
    cargo: principal ? String(principal.nome).split('—')[0].trim() : null,
    perfil: acesso.master ? 'admin' : niveis.includes('eng') ? 'campo' : niveis.includes('estagio') ? 'customizado' : 'visualizador',
    ativo: true,
    planeja_user_id: u.id,
    planeja_email: email,
    planeja_master: acesso.master,
    planeja_obras: acesso.obras,
    planeja_lista: acesso.master ? obras.filter(o => !o.excluido).map(o => ({ codigo: o.codigo, nome: o.nome })) : null,
    planeja_ate: new Date(agora() + VALIDADE_MS).toISOString(),
    editado_em: new Date(agora()).toISOString(),
  }).eq('id', ficha.id));

  const link = ok(await admin.auth.admin.generateLink({ type: 'magiclink', email: ficha.email }));
  return { token_hash: link.properties.hashed_token };
}

export async function atender(req, deps) {
  const origem = req.headers.get('origin') || '';
  if (req.method === 'OPTIONS') return resposta(origem, 204, null);
  if (req.method !== 'POST') return resposta(origem, 405, { erro: 'Use POST.' });
  let token = '';
  try { token = String((await req.json()).token || ''); } catch (_) { /* corpo torto cai na recusa abaixo */ }
  if (!/^[\w-]+\.[\w-]+\.[\w-]+$/.test(token)) return resposta(origem, 400, { erro: 'Faltou a sessão do PLANEJA IMPACTO.' });
  try {
    return resposta(origem, 200, await entrar(token, deps));
  } catch (e) {
    if (e instanceof Recusa) return resposta(origem, e.status, { erro: e.message });
    console.error('entrar-planeja:', e && e.message);
    return resposta(origem, 500, { erro: 'Não foi possível liberar o acesso. Tente de novo.' });
  }
}
