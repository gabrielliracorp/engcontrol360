// node supabase/testes/testa-entrar.mjs — a função de entrada com o PLANEJA e o banco de mentira.
import assert from 'node:assert/strict';
import { atender, acessoDoPerfil, VALIDADE_MS } from '../functions/entrar-planeja/entrar.js';

const papeis = [
  { codigo: 'master', nome: 'Master — acesso total', base: 'master' },
  { codigo: 'eng', nome: 'Engenharia — as obras marcadas', base: 'engenharia' },
  { codigo: 'compras', nome: 'Compras — Central de Suprimentos', base: 'compras' },
  { codigo: 'estagio', nome: 'Estagiário — acompanha, não altera', base: 'engenharia' },
  { codigo: 'almox', nome: 'Almoxarife', base: 'engenharia' },
  { codigo: 'rh', nome: 'RH — Central de Canteiros', base: 'engenharia' },
];
const obras = [
  { id: 'o1', codigo: 'iguatu', nome: 'IGUATU', excluido: false },
  { id: 'o2', codigo: 'horto', nome: 'HORTO', excluido: false },
  { id: 'o3', codigo: 'velha', nome: 'VELHA', excluido: true },
];
const P = (papel, papel_codigo, extra = [], os = ['o1']) => ({ nome: 'Fulano', papel, papel_codigo, perfis_extra: extra, obras: os, ativo: true });
let n = 0; const T = (nome, f) => { f(); n++; console.log('ok', n, nome); };
const nivel = (...a) => acessoDoPerfil(P(...a), papeis, obras);

T('master edita tudo', () => assert.deepEqual(nivel('master', null), { master: true, obras: {} }));
T('engenheiro só nas obras dele', () => assert.deepEqual(nivel('engenharia', 'eng', [], ['o1', 'o3']).obras, { iguatu: 'eng' }));
T('perfil vazio de engenharia vale como engenharia', () => assert.deepEqual(nivel('engenharia', null).obras, { iguatu: 'eng' }));
T('estagiário', () => assert.deepEqual(nivel('engenharia', 'estagio', ['almox']).obras, { iguatu: 'estagio' }));
T('almoxarife só vê', () => assert.deepEqual(nivel('engenharia', 'almox').obras, {}));
T('RH só vê', () => assert.deepEqual(nivel('engenharia', 'almox', ['rh']).obras, {}));
T('compras com almox só vê', () => assert.deepEqual(nivel('compras', 'compras', ['almox']).obras, {}));
T('engenheiro que também é almox continua engenheiro', () => assert.deepEqual(nivel('engenharia', 'eng', ['almox']).obras, { iguatu: 'eng' }));
T('almox com adicional de engenharia edita', () => assert.deepEqual(nivel('engenharia', 'almox', ['eng']).obras, { iguatu: 'eng' }));
T('sem obra marcada, nada', () => assert.deepEqual(nivel('engenharia', 'eng', [], []).obras, {}));

// banco daqui de mentira
function banco(fichas = []) {
  const feito = { apagadas: [], senhas: [], criadas: [], links: [] };
  const admin = {
    feito, fichas,
    from() {
      const f = []; let mud = null, um = false;
      const q = {
        select() { return q; }, eq(c, v) { f.push(x => x[c] === v); return q; }, is(c) { f.push(x => x[c] == null); return q; },
        update(m) { mud = m; return q; }, maybeSingle() { um = true; return q; },
        then(res) {
          const achou = fichas.filter(x => f.every(g => g(x)));
          if (mud) achou.forEach(x => Object.assign(x, mud));
          res({ data: um ? achou[0] || null : achou, error: null });
        },
      };
      return q;
    },
    auth: { admin: {
      async updateUserById(id) { feito.senhas.push(id); return { data: {}, error: null }; },
      async deleteUser(id) { feito.apagadas.push(id); fichas.splice(fichas.findIndex(x => x.id === id), 1); return { data: {}, error: null }; },
      async createUser({ email }) { const id = 'novo' + feito.criadas.length; feito.criadas.push(email); fichas.push({ id, email, planeja_user_id: null, planeja_email: null }); return { data: { user: { id } }, error: null }; },
      async generateLink({ email }) { feito.links.push(email); return { data: { properties: { hashed_token: 'cod-' + email } }, error: null }; },
    } },
  };
  return admin;
}
const planejaFalso = (perfil, user = { id: 'u1', email: 'Fulano@X.com' }, status = 200) => async (url, o) => {
  assert.ok(url.startsWith('https://fuxmorjkwhrmhxkrlptx.supabase.co/'));
  assert.equal(o.headers.Authorization, 'Bearer a.b.c');
  const corpo = url.includes('/auth/v1/user') ? user : url.includes('gobras_perfis') ? (perfil ? [perfil] : []) : url.includes('gobras_papeis') ? papeis : obras;
  return new Response(JSON.stringify(corpo), { status });
};
const pedir = async (deps, corpo = { token: 'a.b.c' }, origem = 'https://impacto-gestao-obras.vercel.app', metodo = 'POST') => {
  const r = await atender(new Request('https://x/f', { method: metodo, headers: { origin: origem }, body: metodo === 'POST' ? JSON.stringify(corpo) : undefined }), deps);
  return { status: r.status, cors: r.headers.get('access-control-allow-origin'), d: r.status === 204 ? null : await r.json() };
};
const agora = () => 1_000_000;
const deps = (admin, buscar) => ({ admin, buscar, agora, senhaAleatoria: () => 'aleatoria' });
const TA = async (nome, f) => { await f(); n++; console.log('ok', n, nome); };

await TA('pessoa nova ganha conta, acesso por 12 h e código', async () => {
  const a = banco(); const r = await pedir(deps(a, planejaFalso(P('engenharia', 'eng'))));
  assert.equal(r.status, 200); assert.equal(r.d.token_hash, 'cod-fulano@x.com'); assert.equal(r.cors, 'https://impacto-gestao-obras.vercel.app');
  const f = a.fichas[0];
  assert.deepEqual([f.planeja_user_id, f.perfil, f.planeja_master, f.planeja_obras, f.planeja_lista], ['u1', 'campo', false, { iguatu: 'eng' }, null]);
  assert.equal(Date.parse(f.planeja_ate), agora() + VALIDADE_MS); assert.equal(f.cargo, 'Engenharia');
});
await TA('conta antiga é ligada pelo e-mail do PLANEJA e perde a senha velha; o link sai no e-mail daqui', async () => {
  const a = banco([{ id: 'antiga', email: 'outro@y.com', planeja_email: 'fulano@x.com', planeja_user_id: null }]);
  const r = await pedir(deps(a, planejaFalso(P('master', null))));
  assert.equal(r.d.token_hash, 'cod-outro@y.com'); assert.deepEqual(a.feito.senhas, ['antiga']); assert.deepEqual(a.feito.criadas, []);
  assert.equal(a.fichas[0].perfil, 'admin'); assert.equal(a.fichas[0].planeja_lista.length, 2);
});
await TA('segunda entrada acha pela pessoa e não mexe na senha', async () => {
  const a = banco([{ id: 'f', email: 'fulano@x.com', planeja_email: 'fulano@x.com', planeja_user_id: 'u1' }]);
  await pedir(deps(a, planejaFalso(P('engenharia', 'almox'))));
  assert.deepEqual(a.feito.senhas, []); assert.equal(a.fichas[0].perfil, 'visualizador'); assert.deepEqual(a.fichas[0].planeja_obras, {});
});
await TA('cadastro feito por fora com o e-mail da pessoa é apagado, não herdado', async () => {
  const a = banco([{ id: 'intruso', email: 'fulano@x.com', planeja_email: null, planeja_user_id: null }]);
  await pedir(deps(a, planejaFalso(P('engenharia', 'eng'))));
  assert.deepEqual(a.feito.apagadas, ['intruso']); assert.equal(a.feito.criadas.length, 1);
});
await TA('e-mail já ligado a outra pessoa: recusa sem apagar', async () => {
  const a = banco([{ id: 'x', email: 'fulano@x.com', planeja_email: 'z@z.com', planeja_user_id: 'u9' }]);
  const r = await pedir(deps(a, planejaFalso(P('engenharia', 'eng'))));
  assert.equal(r.status, 409); assert.deepEqual(a.feito.apagadas, []); assert.deepEqual(a.feito.links, []);
});
await TA('desativado no PLANEJA: recusa e fecha a ficha daqui', async () => {
  const a = banco([{ id: 'f', email: 'fulano@x.com', planeja_user_id: 'u1', ativo: true, planeja_ate: 'x' }]);
  const r = await pedir(deps(a, planejaFalso({ ...P('engenharia', 'eng'), ativo: false })));
  assert.equal(r.status, 403); assert.equal(a.fichas[0].ativo, false); assert.equal(a.fichas[0].planeja_ate, null); assert.deepEqual(a.feito.links, []);
});
await TA('sem perfil no PLANEJA: não cria conta', async () => {
  const a = banco(); const r = await pedir(deps(a, planejaFalso(null)));
  assert.equal(r.status, 403); assert.deepEqual(a.feito.criadas, []);
});
await TA('token que o PLANEJA não aceita', async () => {
  const a = banco(); const r = await pedir(deps(a, planejaFalso(P('master', null), {}, 401)));
  assert.equal(r.status, 401); assert.deepEqual(a.feito.criadas, []);
});
await TA('sem token ou token torto não pergunta nada', async () => {
  const d = deps(banco(), async () => { throw new Error('não devia chamar'); });
  assert.equal((await pedir(d, {})).status, 400); assert.equal((await pedir(d, { token: "x'; drop" })).status, 400);
});
await TA('erro do banco daqui vira 500, sem conta nova', async () => {
  const a = banco(); a.from = () => { const q = { select: () => q, eq: () => q, maybeSingle: () => q, then: r => r({ data: null, error: { message: 'caiu' } }) }; return q; };
  const log = console.error; console.error = () => {};
  const r = await pedir(deps(a, planejaFalso(P('master', null)))); console.error = log;
  assert.equal(r.status, 500); assert.deepEqual(a.feito.criadas, []);
});
await TA('navegador: só os dois endereços recebem permissão', async () => {
  const d = deps(banco(), planejaFalso(P('master', null)));
  assert.equal((await pedir(d, null, 'https://engcontrol360-blush.vercel.app', 'OPTIONS')).cors, 'https://engcontrol360-blush.vercel.app');
  assert.equal((await pedir(d, null, 'https://outro.site', 'OPTIONS')).cors, null);
});
console.log(`\n${n} conferências OK`);
