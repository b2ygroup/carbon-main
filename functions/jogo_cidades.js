// functions/jogo_cidades.js
//
// Guardiões do Clima: pontuação coletiva por cidade e por turma.
//
// O que o servidor recebe: cidade (da lista fechada), pontos, código de turma (opcional).
// O que o servidor NÃO recebe nem guarda: nome, e-mail, foto, localização, identificador do
// aparelho. As fotos das missões nunca saem do aparelho da criança.
//
// Antifraude possível sem identificar ninguém:
//  - "ticket" assinado (HMAC) emitido quando a partida começa; só vale depois de um tempo mínimo
//    (a partida dura 75 s) e só uma vez;
//  - teto de pontos por partida e por missão;
//  - teto de pontos por cidade por hora;
//  - limite por minuto por endereço de rede, só em memória (não é gravado).
// Isso barra script ingênuo e erro, mas não impede quem insiste. O ranking é de brincadeira:
// não distribua prêmios de valor com base nele.
//
// Coleções (todas só do servidor; ver firestore.rules):
//   jogo_config/segredo               chave do HMAC (criada na primeira chamada)
//   jogo_tickets/{nonce}              ticket já usado (limpo por jogoLimpar)
//   jogo_cidades/{id}                 total, partidas, missoes, turmas, ultima
//   jogo_cidades/{id}/horas/{hora}    pontos da hora (teto)
//   jogo_semanas/{AAAA-Www}/cidades/{id}   pontos da semana
//   jogo_turmas/{codigo}              cidade, total, partidas, missoes, escola
//   jogo_cidades/{id}/escolas/{cod}   escola (nome dado pelo professor), total, partidas, missoes, turmas, oculta
//   jogo_semanas/{AAAA-Www}/cidades/{id}/escolas/{cod}   pontos da semana da escola
//   jogo_pedidos/{ibge}               pedidos de cidade fora da lista (só contador, sem dado pessoal)
//   jogo_jogadores/{jid}              jogador que ESCOLHEU entrar no ranking: apelido (2 índices de lista
//                                     fechada, nunca texto livre), avatar (códigos numéricos), cidade, total
//   jogo_semanas/{AAAA-Www}/jogadores/{jid}   pontos da semana do jogador
//
// Jogador no ranking: só entra quem pede, dentro do jogo (opt-in). O "jid" é um número aleatório
// gerado no aparelho e NUNCA aparece em nenhuma resposta; serve só para somar os pontos. Não há nome
// digitado: o apelido é "adjetivo + bicho" escolhido de listas fechadas daqui. jogoApagarJogador
// apaga tudo do jogador (direito de exclusão da LGPD).
//
// Escola = grupo de turmas. O professor cria o código da escola e o nome na página /jogo/escolas/.
// O nome é texto livre de um adulto: passa por filtro simples (letras, tamanho, lista de palavras
// impróprias) e pode ser escondido do ranking com oculta=true no console do Firebase.

"use strict";

const crypto = require("crypto");
const {onRequest} = require("firebase-functions/v2/https");
const {onSchedule} = require("firebase-functions/v2/scheduler");
const CIDADES = require("./jogo_cidades_data.json");

const REGION = "southamerica-east1";
const MAX_PARTIDA = 3500;
const MAX_MISSAO = 200;
const IDADE_MIN_S = {p: 70, m: 6};
const IDADE_MAX_MS = 30 * 60 * 1000;
const CAP_HORA = 500000;
const LIMITE_IP_MIN = 120;
const TOP = 30;
const CACHE_MS = 20 * 1000;
const RE_TURMA = /^[BCDFGHJKLMNPQRSTVWXZ2-9]{6}$/;
const RE_ESCOLA = RE_TURMA;
const RE_JID = /^[0-9a-f]{24}$/;
const RE_AV = /^[0-9](\.[0-9]){5,7}$/;
// Adjetivos sem gênero (servem para "a Onça" e "o Boto") e bichos brasileiros. Índices 0..15.
const APELIDO_ADJ = ["Veloz", "Valente", "Brilhante", "Gentil", "Feliz", "Forte", "Alegre", "Ágil",
  "Audaz", "Radiante", "Incrível", "Imbatível", "Sagaz", "Leal", "Verde", "Solar"];
const APELIDO_BICHO = ["Onça", "Arara", "Tamanduá", "Boto", "Tucano", "Lobo-guará", "Capivara", "Tartaruga",
  "Peixe-boi", "Mico-leão", "Jaguatirica", "Beija-flor", "Sabiá", "Golfinho", "Tatu", "Quati"];
const TOP_JOG = 20;
const RE_TICKET = /^(\d{10,14})\.([0-9a-f]{18})\.([pm])\.([0-9a-f]{32})$/;

const RUINS_CURTAS = ["puta", "pau", "cu", "cus", "pto", "fdp", "vsf", "tnc", "pqp", "xota", "teta", "nazi"];
const RUINS_LONGAS = ["caralho", "buceta", "bosta", "merda", "porra", "viado", "cuzao", "arrombad", "estupr", "pedofil", "hitler",
  "punheta", "piroca", "cacete", "vagabund", "safado", "retardad", "macaco", "nigger", "puteiro", "prostitut", "foder", "foda-se"];
const LEET = {"0": "o", "1": "i", "3": "e", "4": "a", "5": "s", "7": "t", "8": "b", "@": "a", "$": "s"};

// Devolve o nome da escola limpo ou null se não servir. Nome é texto de adulto (professor), mas
// aparece em ranking público, então passa por filtro simples. Não é moderação completa.
function limparNome(raw) {
  const n = String(raw == null ? "" : raw).normalize("NFC").replace(/\s+/g, " ").trim();
  if (n.length < 4 || n.length > 50) return null;
  if (!/^[A-Za-zÀ-ÖØ-öø-ÿ0-9 .'ºª-]+$/.test(n)) return null;
  if (n.replace(/[^A-Za-zÀ-ÖØ-öø-ÿ]/g, "").length < 3) return null;
  const base = n.normalize("NFD").replace(/[\u0300-\u036f]/g, "").toLowerCase().replace(/[0134578@$]/g, (ch) => LEET[ch] || ch);
  const tokens = base.split(/[^a-z]+/).filter(Boolean);
  const compacto = base.replace(/[^a-z]/g, "");
  if (tokens.some((t) => RUINS_CURTAS.includes(t))) return null;
  if (RUINS_LONGAS.some((w) => compacto.includes(w.replace(/[^a-z]/g, "")))) return null;
  return n;
}

const POR_ID = {};
CIDADES.forEach((c) => {
  POR_ID[c.id] = c;
});

const BRT_MS = 3 * 3600 * 1000;

// Semana ISO (segunda a domingo) no horário de Brasília.
function semanaKey(ms) {
  const d = new Date(ms - BRT_MS);
  const dt = new Date(Date.UTC(d.getUTCFullYear(), d.getUTCMonth(), d.getUTCDate()));
  const dow = (dt.getUTCDay() + 6) % 7;
  dt.setUTCDate(dt.getUTCDate() - dow + 3);
  const y = dt.getUTCFullYear();
  const jan4 = new Date(Date.UTC(y, 0, 4));
  const wk = 1 + Math.round(((dt - jan4) / 86400000 - 3 + ((jan4.getUTCDay() + 6) % 7)) / 7);
  return `${y}-W${String(wk).padStart(2, "0")}`;
}

function horaKey(ms) {
  return new Date(ms - BRT_MS).toISOString().slice(0, 13);
}

// Valida o jogador que veio no corpo. Devolve null se faltar ou estiver fora da lista (a pontuação
// da partida continua valendo; só o ranking de jogadores ignora).
function jogadorDe(b) {
  if (!b || !b.jid) return null;
  const jid = String(b.jid);
  const av = String(b.av || "");
  const ap = Array.isArray(b.ap) ? b.ap : [];
  if (!RE_JID.test(jid) || !RE_AV.test(av) || ap.length !== 2) return null;
  const [a, o] = ap;
  if (!Number.isInteger(a) || !Number.isInteger(o) || a < 0 || o < 0 || a >= APELIDO_ADJ.length || o >= APELIDO_BICHO.length) return null;
  return {jid, av, ap: [a, o]};
}

function apelidoTexto(ap) {
  return `${APELIDO_BICHO[ap[1]]} ${APELIDO_ADJ[ap[0]]}`;
}

function pub(id) {
  const c = POR_ID[id];
  return c ? {id, n: c.n, u: c.u} : {id, n: id, u: ""};
}

function lerBody(req) {
  let b = req.body;
  if (typeof b === "string") {
    try {
      b = JSON.parse(b);
    } catch (e) {
      return null;
    }
  }
  if (Buffer.isBuffer(b)) {
    try {
      b = JSON.parse(b.toString("utf8"));
    } catch (e) {
      return null;
    }
  }
  return b && typeof b === "object" && !Array.isArray(b) ? b : null;
}

function ipDe(req) {
  const xf = String((req.headers && req.headers["x-forwarded-for"]) || "");
  return (xf.split(",")[0] || req.ip || "?").trim();
}

function createJogoHandlers({db, FieldValue, now = () => Date.now(), logger, createOnce}) {
  let chave = null;
  const limite = new Map();
  let cacheTop = null;
  const pedidosIp = new Map();
  const cacheEsc = new Map();
  let cacheJog = null;
  const apagarIp = new Map();

  const criar = createOnce || (async (ref, data) => {
    await ref.create(data);
  });

  async function getChave() {
    if (chave) return chave;
    const ref = db.collection("jogo_config").doc("segredo");
    chave = await db.runTransaction(async (tx) => {
      const s = await tx.get(ref);
      if (s.exists && s.data().k) return s.data().k;
      const k = crypto.randomBytes(32).toString("hex");
      tx.set(ref, {k, criadoEm: now()});
      return k;
    });
    return chave;
  }

  function tag(k, ts, nonce, tipo) {
    return crypto.createHmac("sha256", k).update(`${ts}.${nonce}.${tipo}`).digest("hex").slice(0, 32);
  }

  async function emitir(tipo) {
    const k = await getChave();
    const ts = now();
    const nonce = crypto.randomBytes(9).toString("hex");
    return `${ts}.${nonce}.${tipo}.${tag(k, ts, nonce, tipo)}`;
  }

  async function conferir(ticket) {
    const m = RE_TICKET.exec(String(ticket || ""));
    if (!m) return {erro: "ticket_invalido"};
    const k = await getChave();
    const esperado = Buffer.from(tag(k, m[1], m[2], m[3]));
    const recebido = Buffer.from(m[4]);
    if (esperado.length !== recebido.length || !crypto.timingSafeEqual(esperado, recebido)) {
      return {erro: "ticket_invalido"};
    }
    const idade = now() - Number(m[1]);
    if (idade < IDADE_MIN_S[m[3]] * 1000) return {erro: "cedo_demais", status: 429};
    if (idade > IDADE_MAX_MS) return {erro: "ticket_expirado"};
    return {ts: Number(m[1]), nonce: m[2], tipo: m[3]};
  }

  function limitarIp(req) {
    const ip = ipDe(req);
    const t = now();
    const r = limite.get(ip);
    if (!r || t - r.t0 > 60000) {
      limite.set(ip, {t0: t, n: 1});
      if (limite.size > 5000) {
        for (const [k, v] of limite) if (t - v.t0 > 60000) limite.delete(k);
      }
      return true;
    }
    r.n += 1;
    return r.n <= LIMITE_IP_MIN;
  }

  const responder = (res, status, body) => res.status(status).json(body);

  async function iniciar(req, res) {
    if (req.method !== "GET" && req.method !== "POST") return responder(res, 405, {error: "metodo"});
    if (!limitarIp(req)) return responder(res, 429, {error: "muitas_chamadas"});
    const tipo = String((req.query && req.query.tipo) || "p") === "m" ? "m" : "p";
    try {
      const ticket = await emitir(tipo);
      res.set("Cache-Control", "no-store");
      return responder(res, 200, {ticket});
    } catch (e) {
      if (logger) logger.error("jogoIniciar", e);
      return responder(res, 500, {error: "interno"});
    }
  }

  async function pontuar(req, res) {
    if (req.method !== "POST") return responder(res, 405, {error: "metodo"});
    if (!limitarIp(req)) return responder(res, 429, {error: "muitas_chamadas"});
    const b = lerBody(req);
    if (!b) return responder(res, 400, {error: "corpo_invalido"});
    const cid = String(b.cidade || "");
    if (!POR_ID[cid]) return responder(res, 400, {error: "cidade_invalida"});
    const turma = b.turma ? String(b.turma).toUpperCase() : "";
    if (turma && !RE_TURMA.test(turma)) return responder(res, 400, {error: "turma_invalida"});
    const escCod = b.escola ? String(b.escola).toUpperCase() : "";
    if (escCod && !RE_ESCOLA.test(escCod)) return responder(res, 400, {error: "escola_invalida"});
    const escNome = escCod && b.escolaNome ? limparNome(b.escolaNome) : null;
    const pontos = Number(b.pontos);
    if (!Number.isInteger(pontos) || pontos < 0) return responder(res, 400, {error: "pontos_invalidos"});
    try {
      const tk = await conferir(b.ticket);
      if (tk.erro) return responder(res, tk.status || 400, {error: tk.erro});
      const teto = tk.tipo === "p" ? MAX_PARTIDA : MAX_MISSAO;
      if (pontos > teto) return responder(res, 400, {error: "pontos_acima_do_teto"});

      const ms = now();
      const horaRef = db.collection("jogo_cidades").doc(cid).collection("horas").doc(horaKey(ms));
      const hSnap = await horaRef.get();
      const naHora = hSnap.exists ? (hSnap.data().pts || 0) : 0;
      if (naHora + pontos > CAP_HORA) return responder(res, 429, {error: "cidade_no_limite_da_hora"});

      try {
        await criar(db.collection("jogo_tickets").doc(tk.nonce), {exp: ms + 2 * 3600 * 1000});
      } catch (e) {
        if (e && (e.code === 6 || e.code === "already-exists" || e.message === "ticket_usado")) {
          return responder(res, 409, {error: "ticket_usado"});
        }
        throw e;
      }

      const week = semanaKey(ms);
      const cityRef = db.collection("jogo_cidades").doc(cid);
      const semRef = db.collection("jogo_semanas").doc(week).collection("cidades").doc(cid);
      const ehP = tk.tipo === "p";
      let escolaOut = null;
      let escolaIgnorada = false;
      let turmaOk = false;
      let turmaOut = null;
      let novaTurma = false;
      if (turma) {
        const tRef = db.collection("jogo_turmas").doc(turma);
        const tSnap = await tRef.get();
        if (tSnap.exists && tSnap.data().cidade !== cid) {
          turmaOk = false;
        } else {
          turmaOk = true;
          novaTurma = !tSnap.exists;
          const t = tSnap.exists ? tSnap.data() : {};
          // escola: a turma guarda a escola na primeira vez que chega um código válido
          let escId = t.escola || escCod;
          let criarEscola = false;
          let escDoc = null;
          if (escId) {
            const eSnap = await db.collection("jogo_cidades").doc(cid).collection("escolas").doc(escId).get();
            if (eSnap.exists) escDoc = eSnap.data();
            else if (escId === escCod && escNome) criarEscola = true;
            else escId = "";
          }
          escolaIgnorada = !!escCod && !escId;
          const turmaGanhaEscola = !!escId && !t.escola;
          await tRef.set({
            cidade: cid,
            total: FieldValue.increment(pontos),
            partidas: FieldValue.increment(ehP ? 1 : 0),
            missoes: FieldValue.increment(ehP ? 0 : 1),
            ...(tSnap.exists ? {} : {criada: ms}),
            ...(turmaGanhaEscola ? {escola: escId} : {}),
          }, {merge: true});
          if (escId) {
            const eRef = db.collection("jogo_cidades").doc(cid).collection("escolas").doc(escId);
            await eRef.set({
              id: escId,
              total: FieldValue.increment(pontos),
              partidas: FieldValue.increment(ehP ? 1 : 0),
              missoes: FieldValue.increment(ehP ? 0 : 1),
              turmas: FieldValue.increment(turmaGanhaEscola ? 1 : 0),
              ...(criarEscola ? {nome: escNome, criada: ms} : {}),
            }, {merge: true});
            await db.collection("jogo_semanas").doc(week).collection("cidades").doc(cid)
                .collection("escolas").doc(escId).set({id: escId, pts: FieldValue.increment(pontos)}, {merge: true});
            escolaOut = {codigo: escId, nome: criarEscola ? escNome : (escDoc && escDoc.nome) || "", total: ((escDoc && escDoc.total) || 0) + pontos};
          }
          turmaOut = {
            codigo: turma,
            total: (t.total || 0) + pontos,
            partidas: (t.partidas || 0) + (ehP ? 1 : 0),
            missoes: (t.missoes || 0) + (ehP ? 0 : 1),
          };
        }
      }
      const cSnap = await cityRef.get();
      const c = cSnap.exists ? cSnap.data() : {};
      await cityRef.set({
        id: cid,
        total: FieldValue.increment(pontos),
        partidas: FieldValue.increment(ehP ? 1 : 0),
        missoes: FieldValue.increment(ehP ? 0 : 1),
        turmas: FieldValue.increment(novaTurma ? 1 : 0),
        ultima: ms,
      }, {merge: true});
      await semRef.set({id: cid, pts: FieldValue.increment(pontos)}, {merge: true});
      await horaRef.set({pts: FieldValue.increment(pontos)}, {merge: true});
      const sSnap = await semRef.get();
      let jogadorOut = null;
      const jg = jogadorDe(b);
      if (jg) {
        try {
          const jRef = db.collection("jogo_jogadores").doc(jg.jid);
          const jSnap = await jRef.get();
          const j = jSnap.exists ? jSnap.data() : {};
          await jRef.set({
            ap: jg.ap, av: jg.av, cid,
            total: FieldValue.increment(pontos),
            partidas: FieldValue.increment(ehP ? 1 : 0),
            missoes: FieldValue.increment(ehP ? 0 : 1),
            ultima: ms,
            ...(jSnap.exists ? {} : {criado: ms}),
          }, {merge: true});
          const jsRef = db.collection("jogo_semanas").doc(week).collection("jogadores").doc(jg.jid);
          await jsRef.set({ap: jg.ap, av: jg.av, cid, pts: FieldValue.increment(pontos)}, {merge: true});
          const jsSnap = await jsRef.get();
          jogadorOut = {total: (j.total || 0) + pontos, semana: jsSnap.exists ? jsSnap.data().pts : pontos};
        } catch (e) {
          if (logger) logger.error("jogoPontuar jogador", e);
        }
      }
      return responder(res, 200, {
        ok: true,
        cidade: {id: cid, total: (c.total || 0) + pontos},
        semana: {chave: week, pts: sSnap.exists ? sSnap.data().pts : pontos},
        turma: turmaOut,
        turmaIgnorada: !!turma && !turmaOk,
        escola: escolaOut,
        escolaIgnorada: escolaIgnorada,
        jogador: jogadorOut,
      });
    } catch (e) {
      if (logger) logger.error("jogoPontuar", e);
      return responder(res, 500, {error: "interno"});
    }
  }

  async function listas(ms) {
    if (cacheTop && ms - cacheTop.t < CACHE_MS) return cacheTop.v;
    const week = semanaKey(ms);
    const prev = semanaKey(ms - 7 * 86400000);
    const [g, s, p] = await Promise.all([
      db.collection("jogo_cidades").orderBy("total", "desc").limit(TOP).get(),
      db.collection("jogo_semanas").doc(week).collection("cidades").orderBy("pts", "desc").limit(TOP).get(),
      db.collection("jogo_semanas").doc(prev).collection("cidades").orderBy("pts", "desc").limit(1).get(),
    ]);
    const v = {
      week,
      prev,
      geral: g.docs.map((d) => ({...pub(d.id), total: d.data().total || 0, partidas: d.data().partidas || 0, missoes: d.data().missoes || 0})),
      semanal: s.docs.map((d) => ({...pub(d.id), pts: d.data().pts || 0})),
      anterior: p.docs.length ? {semana: prev, vencedora: {...pub(p.docs[0].id), pts: p.docs[0].data().pts || 0}} : null,
    };
    cacheTop = {t: ms, v};
    return v;
  }

  // Top de jogadores (só quem escolheu entrar). Nunca devolve o jid.
  async function jogadoresTop(ms) {
    if (cacheJog && ms - cacheJog.t < CACHE_MS) return cacheJog.v;
    const week = semanaKey(ms);
    const [g, s] = await Promise.all([
      db.collection("jogo_jogadores").orderBy("total", "desc").limit(TOP_JOG).get(),
      db.collection("jogo_semanas").doc(week).collection("jogadores").orderBy("pts", "desc").limit(TOP_JOG).get(),
    ]);
    const mapa = (d, campo) => {
      const x = d.data();
      if (!x.ap || !POR_ID[x.cid] || !RE_AV.test(String(x.av || ""))) return null;
      return {ap: apelidoTexto(x.ap), av: x.av, cidade: pub(x.cid), pts: x[campo] || 0, _id: d.id};
    };
    const v = {
      geral: g.docs.map((d) => mapa(d, "total")).filter(Boolean),
      semanal: s.docs.map((d) => mapa(d, "pts")).filter(Boolean),
    };
    cacheJog = {t: ms, v};
    return v;
  }

  async function escolasDaCidade(cid, week, ms) {
    const hit = cacheEsc.get(cid);
    if (hit && ms - hit.t < CACHE_MS && hit.week === week) return hit.v;
    const col = db.collection("jogo_cidades").doc(cid).collection("escolas");
    const [g, s] = await Promise.all([
      col.orderBy("total", "desc").limit(30).get(),
      db.collection("jogo_semanas").doc(week).collection("cidades").doc(cid).collection("escolas").orderBy("pts", "desc").limit(30).get(),
    ]);
    const nomes = new Map();
    g.docs.forEach((d) => nomes.set(d.id, d.data()));
    const faltam = s.docs.filter((d) => !nomes.has(d.id));
    const extra = await Promise.all(faltam.map((d) => col.doc(d.id).get()));
    extra.forEach((d) => {
      if (d.exists) nomes.set(d.id, d.data());
    });
    const visivel = (id) => {
      const e = nomes.get(id);
      return !!e && !e.oculta && !!e.nome;
    };
    const v = {
      geral: g.docs.filter((d) => visivel(d.id)).slice(0, 20).map((d) => ({
        id: d.id, nome: d.data().nome, total: d.data().total || 0, turmas: d.data().turmas || 0,
      })),
      semanal: s.docs.filter((d) => visivel(d.id)).slice(0, 20).map((d) => ({
        id: d.id, nome: nomes.get(d.id).nome, pts: d.data().pts || 0, turmas: nomes.get(d.id).turmas || 0,
      })),
    };
    if (cacheEsc.size > 300) cacheEsc.clear();
    cacheEsc.set(cid, {t: ms, week, v});
    return v;
  }

  async function ranking(req, res) {
    if (req.method !== "GET") return responder(res, 405, {error: "metodo"});
    if (!limitarIp(req)) return responder(res, 429, {error: "muitas_chamadas"});
    try {
      const ms = now();
      const L = await listas(ms);
      const cid = String((req.query && req.query.cidade) || "");
      const turma = String((req.query && req.query.turma) || "").toUpperCase();
      const detalhe = async (id) => {
        if (!POR_ID[id]) return null;
        const [cs, ss] = await Promise.all([
          db.collection("jogo_cidades").doc(id).get(),
          db.collection("jogo_semanas").doc(L.week).collection("cidades").doc(id).get(),
        ]);
        const c = cs.exists ? cs.data() : {};
        const iG = L.geral.findIndex((x) => x.id === id);
        const iS = L.semanal.findIndex((x) => x.id === id);
        return {
          ...pub(id),
          total: c.total || 0,
          partidas: c.partidas || 0,
          missoes: c.missoes || 0,
          turmas: c.turmas || 0,
          ptsSemana: ss.exists ? (ss.data().pts || 0) : 0,
          posGeral: iG >= 0 ? iG + 1 : null,
          posSemana: iS >= 0 ? iS + 1 : null,
        };
      };
      const cidade = await detalhe(cid);
      const rv = String((req.query && req.query.rival) || "");
      const rival = rv && rv !== cid ? await detalhe(rv) : null;
      const escolas = POR_ID[cid] ? await escolasDaCidade(cid, L.week, ms) : null;
      const J = await jogadoresTop(ms);
      const limpo = (l) => l.map((x) => ({ap: x.ap, av: x.av, cidade: x.cidade, pts: x.pts}));
      const jidQ = String((req.query && req.query.jid) || "");
      let voce = null;
      if (RE_JID.test(jidQ)) {
        const iG = J.geral.findIndex((x) => x._id === jidQ);
        const iS = J.semanal.findIndex((x) => x._id === jidQ);
        voce = {posGeral: iG >= 0 ? iG + 1 : null, posSemana: iS >= 0 ? iS + 1 : null};
      }
      let t = null;
      if (RE_TURMA.test(turma)) {
        const ts = await db.collection("jogo_turmas").doc(turma).get();
        if (ts.exists) {
          const d = ts.data();
          t = {codigo: turma, cidade: d.cidade, total: d.total || 0, partidas: d.partidas || 0, missoes: d.missoes || 0, escola: null};
          if (d.escola && POR_ID[d.cidade]) {
            const es = d.cidade === cid && escolas ? escolas : await escolasDaCidade(d.cidade, L.week, ms);
            const eDoc = await db.collection("jogo_cidades").doc(d.cidade).collection("escolas").doc(d.escola).get();
            if (eDoc.exists && !eDoc.data().oculta) {
              const iG = es.geral.findIndex((x) => x.id === d.escola);
              const iS = es.semanal.findIndex((x) => x.id === d.escola);
              t.escola = {
                id: d.escola, nome: eDoc.data().nome || "", total: eDoc.data().total || 0,
                posGeral: iG >= 0 ? iG + 1 : null, posSemana: iS >= 0 ? iS + 1 : null,
              };
            }
          }
        }
      }
      res.set("Cache-Control", "public, max-age=15");
      return responder(res, 200, {
        semana: L.week,
        geral: L.geral,
        semanal: L.semanal,
        anterior: L.anterior,
        cidade,
        rival,
        turma: t,
        escolas,
        jogadores: {geral: limpo(J.geral), semanal: limpo(J.semanal)},
        voce,
        geradoEm: ms,
      });
    } catch (e) {
      if (logger) logger.error("jogoRanking", e);
      return responder(res, 500, {error: "interno"});
    }
  }

  // Pedido de cidade fora da lista: só um contador por código IBGE. Serve para saber onde há demanda.
  async function pedirCidade(req, res) {
    if (req.method !== "POST") return responder(res, 405, {error: "metodo"});
    if (!limitarIp(req)) return responder(res, 429, {error: "muitas_chamadas"});
    const b = lerBody(req);
    if (!b) return responder(res, 400, {error: "corpo_invalido"});
    const ibge = String(b.ibge || "");
    const uf = String(b.uf || "").toUpperCase();
    const nome = String(b.nome || "").replace(/\s+/g, " ").trim();
    if (!/^\d{7}$/.test(ibge) || !/^[A-Z]{2}$/.test(uf) || !/^[A-Za-zÀ-ÖØ-öø-ÿ .'-]{2,40}$/.test(nome)) {
      return responder(res, 400, {error: "pedido_invalido"});
    }
    const t = now();
    const ip = ipDe(req);
    const r = pedidosIp.get(ip);
    if (!r || t - r.t0 > 3600000) pedidosIp.set(ip, {t0: t, n: 1});
    else if (++r.n > 10) return responder(res, 429, {error: "muitos_pedidos"});
    if (pedidosIp.size > 5000) {
      for (const [k, v] of pedidosIp) if (t - v.t0 > 3600000) pedidosIp.delete(k);
    }
    try {
      await db.collection("jogo_pedidos").doc(ibge).set({ibge, nome, uf, n: FieldValue.increment(1), ultima: t}, {merge: true});
      return responder(res, 200, {ok: true});
    } catch (e) {
      if (logger) logger.error("jogoPedirCidade", e);
      return responder(res, 500, {error: "interno"});
    }
  }

  // Direito de exclusão: apaga o jogador do ranking (geral e últimas semanas). A soma da cidade e da
  // turma não muda, porque não guarda quem jogou.
  async function apagarJogador(req, res) {
    if (req.method !== "POST") return responder(res, 405, {error: "metodo"});
    if (!limitarIp(req)) return responder(res, 429, {error: "muitas_chamadas"});
    const b = lerBody(req);
    const jid = b && String(b.jid || "");
    if (!jid || !RE_JID.test(jid)) return responder(res, 400, {error: "jogador_invalido"});
    const t = now();
    const ip = ipDe(req);
    const r = apagarIp.get(ip);
    if (!r || t - r.t0 > 3600000) apagarIp.set(ip, {t0: t, n: 1});
    else if (++r.n > 20) return responder(res, 429, {error: "muitos_pedidos"});
    if (apagarIp.size > 5000) {
      for (const [k, v] of apagarIp) if (t - v.t0 > 3600000) apagarIp.delete(k);
    }
    try {
      await db.collection("jogo_jogadores").doc(jid).delete();
      for (let i = 0; i < 6; i++) {
        await db.collection("jogo_semanas").doc(semanaKey(t - i * 7 * 86400000)).collection("jogadores").doc(jid).delete();
      }
      cacheJog = null;
      return responder(res, 200, {ok: true});
    } catch (e) {
      if (logger) logger.error("jogoApagarJogador", e);
      return responder(res, 500, {error: "interno"});
    }
  }

  async function limpar() {
    let apagados = 0;
    for (let i = 0; i < 20; i++) {
      const snap = await db.collection("jogo_tickets").where("exp", "<", now()).limit(400).get();
      if (snap.empty) break;
      await Promise.all(snap.docs.map((d) => d.ref.delete()));
      apagados += snap.docs.length;
      if (snap.docs.length < 400) break;
    }
    if (logger) logger.info("jogoLimpar", {apagados});
    return apagados;
  }

  return {iniciar, pontuar, ranking, pedirCidade, apagarJogador, limpar};
}

function createJogoFunctions({db, FieldValue, logger}) {
  const h = createJogoHandlers({db, FieldValue, logger});
  const opts = {region: REGION, memory: "256MiB", timeoutSeconds: 30, maxInstances: 20, cors: true, invoker: "public"};
  return {
    jogoIniciar: onRequest(opts, h.iniciar),
    jogoPontuar: onRequest(opts, h.pontuar),
    jogoRanking: onRequest(opts, h.ranking),
    jogoPedirCidade: onRequest(opts, h.pedirCidade),
    jogoApagarJogador: onRequest(opts, h.apagarJogador),
    jogoLimpar: onSchedule({region: REGION, schedule: "every 24 hours", timeZone: "America/Sao_Paulo"}, h.limpar),
  };
}

module.exports = {
  createJogoFunctions,
  createJogoHandlers,
  semanaKey,
  horaKey,
  RE_TURMA,
  RE_ESCOLA,
  limparNome,
  APELIDO_ADJ,
  APELIDO_BICHO,
  apelidoTexto,
  RE_AV,
  MAX_PARTIDA,
  MAX_MISSAO,
  CAP_HORA,
  LIMITE_IP_MIN,
};
