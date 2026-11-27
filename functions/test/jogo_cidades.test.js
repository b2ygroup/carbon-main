"use strict";

// Guardiões do Clima: ticket assinado, tetos, semana, turma e ranking.

jest.mock("firebase-functions/v2/https", () => ({onRequest: (o, h) => h}), {virtual: true});
jest.mock("firebase-functions/v2/scheduler", () => ({onSchedule: (o, h) => h}), {virtual: true});

const {FakeDB} = require("./fake_firestore");
const {
  createJogoHandlers, semanaKey, horaKey, MAX_PARTIDA, MAX_MISSAO, CAP_HORA, LIMITE_IP_MIN, limparNome,
} = require("../jogo_cidades");

function setup() {
  const clock = {t: Date.UTC(2026, 10, 8, 15, 0, 0)}; // domingo 12:00 em Brasília
  const now = () => clock.t;
  const db = new FakeDB({now});
  const createOnce = async (ref, data) => {
    const s = await ref.get();
    if (s.exists) throw Object.assign(new Error("ticket_usado"), {code: 6});
    await ref.set(data);
  };
  const h = createJogoHandlers({db, FieldValue: db.FieldValue, now, createOnce});
  return {clock, db, h};
}

function res() {
  const r = {code: 200, body: null, headers: {}};
  r.status = (c) => {
    r.code = c;
    return r;
  };
  r.json = (b) => {
    r.body = b;
    return r;
  };
  r.set = (k, v) => {
    r.headers[k] = v;
    return r;
  };
  return r;
}

let ipN = 0;
const req = (method, body, query) => ({method, body, query: query || {}, headers: {"x-forwarded-for": `10.0.0.${++ipN % 250}`}});

async function ticket(h, tipo) {
  const r = res();
  await h.iniciar(req("GET", null, {tipo}), r);
  return r.body.ticket;
}

async function jogar(h, clock, over) {
  const t = await ticket(h, over.tipo || "p");
  clock.t += (over.tipo === "m" ? 8 : 80) * 1000;
  const r = res();
  await h.pontuar(req("POST", {ticket: t, cidade: "cotia", pontos: 500, ...over.corpo}), r);
  return r;
}

describe("semana e hora (horário de Brasília)", () => {
  test("domingo 8/11/2026 é a semana 45", () => {
    expect(semanaKey(Date.UTC(2026, 10, 8, 15, 0, 0))).toBe("2026-W45");
  });
  test("segunda 9/11 começa a semana 46, mas segunda 00:30 UTC ainda é domingo no Brasil", () => {
    expect(semanaKey(Date.UTC(2026, 10, 9, 12, 0, 0))).toBe("2026-W46");
    expect(semanaKey(Date.UTC(2026, 10, 9, 0, 30, 0))).toBe("2026-W45");
  });
  test("virada de ano", () => {
    expect(semanaKey(Date.UTC(2026, 0, 1, 15))).toBe("2026-W01");
    expect(semanaKey(Date.UTC(2025, 11, 31, 15))).toBe("2026-W01");
  });
  test("hora local", () => {
    expect(horaKey(Date.UTC(2026, 10, 8, 15, 5, 0))).toBe("2026-11-08T12");
  });
});

describe("jogoIniciar e jogoPontuar", () => {
  test("partida válida soma na cidade, na semana e na hora", async () => {
    const {clock, db, h} = setup();
    const r = await jogar(h, clock, {});
    expect(r.code).toBe(200);
    expect(r.body.cidade.total).toBe(500);
    expect(r.body.semana).toEqual({chave: "2026-W45", pts: 500});
    expect(db.read("jogo_cidades/cotia").total).toBe(500);
    expect(db.read("jogo_cidades/cotia").partidas).toBe(1);
    expect(db.read("jogo_semanas/2026-W45/cidades/cotia").pts).toBe(500);
    const r2 = await jogar(h, clock, {corpo: {pontos: 300}});
    expect(r2.body.cidade.total).toBe(800);
  });

  test("ticket só vale uma vez", async () => {
    const {clock, h} = setup();
    const t = await ticket(h, "p");
    clock.t += 80000;
    const a = res();
    await h.pontuar(req("POST", {ticket: t, cidade: "cotia", pontos: 100}), a);
    const b = res();
    await h.pontuar(req("POST", {ticket: t, cidade: "cotia", pontos: 100}), b);
    expect(a.code).toBe(200);
    expect(b.code).toBe(409);
    expect(b.body.error).toBe("ticket_usado");
  });

  test("partida enviada antes de 70 s é recusada e o ticket continua utilizável depois", async () => {
    const {clock, h} = setup();
    const t = await ticket(h, "p");
    clock.t += 20000;
    const a = res();
    await h.pontuar(req("POST", {ticket: t, cidade: "cotia", pontos: 100}), a);
    expect(a.code).toBe(429);
    expect(a.body.error).toBe("cedo_demais");
    clock.t += 60000;
    const b = res();
    await h.pontuar(req("POST", {ticket: t, cidade: "cotia", pontos: 100}), b);
    expect(b.code).toBe(200);
  });

  test("ticket adulterado, de outro tipo ou expirado", async () => {
    const {clock, h} = setup();
    const t = await ticket(h, "p");
    clock.t += 80000;
    const partes = t.split(".");
    const forjado = [partes[0], partes[1], "m", partes[3]].join(".");
    const a = res();
    await h.pontuar(req("POST", {ticket: forjado, cidade: "cotia", pontos: 100}), a);
    expect(a.body.error).toBe("ticket_invalido");
    const b = res();
    await h.pontuar(req("POST", {ticket: "lixo", cidade: "cotia", pontos: 100}), b);
    expect(b.body.error).toBe("ticket_invalido");
    clock.t += 31 * 60 * 1000;
    const c = res();
    await h.pontuar(req("POST", {ticket: t, cidade: "cotia", pontos: 100}), c);
    expect(c.body.error).toBe("ticket_expirado");
  });

  test("tetos: partida, missão, negativo, decimal, cidade fora da lista, turma mal formada", async () => {
    const {clock, h} = setup();
    const casos = [
      [{pontos: MAX_PARTIDA + 1}, "pontos_acima_do_teto"],
      [{pontos: -5}, "pontos_invalidos"],
      [{pontos: 10.5}, "pontos_invalidos"],
      [{pontos: "999"}, null],
      [{cidade: "atlantida"}, "cidade_invalida"],
      [{turma: "ABC"}, "turma_invalida"],
      [{turma: "AEIOU1"}, "turma_invalida"],
    ];
    for (const [corpo, erro] of casos) {
      const t = await ticket(h, "p");
      clock.t += 80000;
      const r = res();
      await h.pontuar(req("POST", {ticket: t, cidade: "cotia", pontos: 100, ...corpo}), r);
      if (erro) expect(r.body.error).toBe(erro);
      else expect(r.code).toBe(200);
    }
    const t = await ticket(h, "m");
    clock.t += 8000;
    const r = res();
    await h.pontuar(req("POST", {ticket: t, cidade: "cotia", pontos: MAX_MISSAO + 1}), r);
    expect(r.body.error).toBe("pontos_acima_do_teto");
  });

  test("missão conta em missoes, não em partidas", async () => {
    const {clock, db, h} = setup();
    const r = await jogar(h, clock, {tipo: "m", corpo: {pontos: 120}});
    expect(r.code).toBe(200);
    expect(db.read("jogo_cidades/cotia").missoes).toBe(1);
    expect(db.read("jogo_cidades/cotia").partidas).toBe(0);
  });

  test("método e corpo inválidos", async () => {
    const {h} = setup();
    const a = res();
    await h.pontuar(req("GET", null), a);
    expect(a.code).toBe(405);
    const b = res();
    await h.pontuar(req("POST", "{nao-json"), b);
    expect(b.code).toBe(400);
    const c = res();
    await h.pontuar(req("POST", JSON.stringify({ticket: "x", cidade: "cotia", pontos: 1})), c);
    expect(c.body.error).toBe("ticket_invalido");
  });

  test("teto de pontos por cidade por hora", async () => {
    const {clock, db, h} = setup();
    db.seed(`jogo_cidades/cotia/horas/${horaKey(clock.t + 80000)}`, {pts: CAP_HORA - 100});
    const r = await jogar(h, clock, {corpo: {pontos: 500}});
    expect(r.code).toBe(429);
    expect(r.body.error).toBe("cidade_no_limite_da_hora");
    const ok = await jogar(h, clock, {corpo: {pontos: 50}});
    expect(ok.code).toBe(200);
  });

  test("limite por minuto por endereço de rede", async () => {
    const {h} = setup();
    const mesmo = () => ({method: "GET", query: {tipo: "p"}, headers: {"x-forwarded-for": "9.9.9.9"}});
    let ultimo = 0;
    for (let i = 0; i < LIMITE_IP_MIN + 5; i++) {
      const r = res();
      await h.iniciar(mesmo(), r);
      ultimo = r.code;
    }
    expect(ultimo).toBe(429);
  });
});

describe("turma", () => {
  test("cria na primeira partida, soma nas seguintes e conta a turma na cidade", async () => {
    const {clock, db, h} = setup();
    const a = await jogar(h, clock, {corpo: {turma: "k7m2qx", pontos: 400}});
    expect(a.body.turma).toEqual({codigo: "K7M2QX", total: 400, partidas: 1, missoes: 0});
    const b = await jogar(h, clock, {corpo: {turma: "K7M2QX", pontos: 100}});
    expect(b.body.turma.total).toBe(500);
    expect(db.read("jogo_cidades/cotia").turmas).toBe(1);
  });

  test("turma de outra cidade é ignorada, mas os pontos da cidade valem", async () => {
    const {clock, db, h} = setup();
    await jogar(h, clock, {corpo: {turma: "K7M2QX", pontos: 400}});
    const r = await jogar(h, clock, {corpo: {cidade: "barueri", turma: "K7M2QX", pontos: 200}});
    expect(r.code).toBe(200);
    expect(r.body.turmaIgnorada).toBe(true);
    expect(db.read("jogo_turmas/K7M2QX").total).toBe(400);
    expect(db.read("jogo_cidades/barueri").total).toBe(200);
  });
});

describe("jogoRanking", () => {
  test("ordena geral e semanal, posição da minha cidade e vencedora da semana passada", async () => {
    const {clock, db, h} = setup();
    await jogar(h, clock, {corpo: {cidade: "cotia", pontos: 300}});
    await jogar(h, clock, {corpo: {cidade: "barueri", pontos: 900}});
    await jogar(h, clock, {corpo: {cidade: "osasco", pontos: 600}});
    db.seed("jogo_semanas/2026-W44/cidades/osasco", {id: "osasco", pts: 5000});
    db.seed("jogo_semanas/2026-W44/cidades/cotia", {id: "cotia", pts: 100});
    clock.t += 30000;
    const r = res();
    await h.ranking(req("GET", null, {cidade: "cotia"}), r);
    expect(r.code).toBe(200);
    expect(r.body.geral.map((c) => c.id)).toEqual(["barueri", "osasco", "cotia"]);
    expect(r.body.geral[0]).toMatchObject({n: "Barueri", u: "SP", total: 900});
    expect(r.body.semanal.map((c) => c.id)).toEqual(["barueri", "osasco", "cotia"]);
    expect(r.body.cidade).toMatchObject({id: "cotia", total: 300, ptsSemana: 300, posGeral: 3, posSemana: 3});
    expect(r.body.anterior.vencedora).toMatchObject({id: "osasco", pts: 5000});
    expect(JSON.stringify(r.body)).not.toMatch(/ticket|segredo|10\.0\.0/);
  });

  test("rival: devolve os números da outra cidade para o duelo", async () => {
    const {clock, h} = setup();
    await jogar(h, clock, {corpo: {cidade: "cotia", pontos: 300}});
    await jogar(h, clock, {corpo: {cidade: "barueri", pontos: 900}});
    clock.t += 30000;
    const r = res();
    await h.ranking(req("GET", null, {cidade: "cotia", rival: "barueri"}), r);
    expect(r.body.rival).toMatchObject({id: "barueri", n: "Barueri", total: 900, ptsSemana: 900, posSemana: 1});
    const eu = res();
    await h.ranking(req("GET", null, {cidade: "cotia", rival: "cotia"}), eu);
    expect(eu.body.rival).toBeNull();
    const nada = res();
    await h.ranking(req("GET", null, {cidade: "cotia", rival: "atlantida"}), nada);
    expect(nada.body.rival).toBeNull();
  });

  test("turma consultada devolve só os totais", async () => {
    const {clock, h} = setup();
    await jogar(h, clock, {corpo: {turma: "K7M2QX", pontos: 450}});
    clock.t += 30000;
    const r = res();
    await h.ranking(req("GET", null, {turma: "k7m2qx"}), r);
    expect(r.body.turma).toEqual({codigo: "K7M2QX", cidade: "cotia", total: 450, partidas: 1, missoes: 0, escola: null});
    const vazio = res();
    await h.ranking(req("GET", null, {turma: "ZZZZZZ"}), vazio);
    expect(vazio.body.turma).toBeNull();
  });

  test("sem cidade nem turma devolve só as listas; cidade desconhecida é ignorada", async () => {
    const {h} = setup();
    const r = res();
    await h.ranking(req("GET", null, {cidade: "atlantida"}), r);
    expect(r.code).toBe(200);
    expect(r.body.cidade).toBeNull();
    expect(r.body.geral).toEqual([]);
  });
});

describe("limpeza", () => {
  test("apaga tickets vencidos e mantém os recentes", async () => {
    const {clock, db, h} = setup();
    db.seed("jogo_tickets/velho", {exp: clock.t - 1000});
    db.seed("jogo_tickets/novo", {exp: clock.t + 100000});
    const n = await h.limpar();
    expect(n).toBe(1);
    expect(db.read("jogo_tickets/velho")).toBeUndefined();
    expect(db.read("jogo_tickets/novo")).toBeDefined();
  });
});

describe("nome da escola", () => {
  test("aceita nomes reais, inclusive com número e abreviação", () => {
    expect(limparNome("EMEF Prof. José da Silva")).toBe("EMEF Prof. José da Silva");
    expect(limparNome("  Colégio   Computação 21 ")).toBe("Colégio Computação 21");
    expect(limparNome("Escola Estadual 12 de Outubro")).toBe("Escola Estadual 12 de Outubro");
    expect(limparNome("E.E. Dona Ana-Maria")).toBe("E.E. Dona Ana-Maria");
  });
  test("recusa curto, longo, símbolos, emoji e palavras impróprias (inclusive com números no lugar de letras)", () => {
    expect(limparNome("abc")).toBeNull();
    expect(limparNome("x".repeat(51))).toBeNull();
    expect(limparNome("Escola 😀 feliz")).toBeNull();
    expect(limparNome("<b>Escola</b>")).toBeNull();
    expect(limparNome("1234 5678")).toBeNull();
    expect(limparNome("Escola da P0rra")).toBeNull();
    expect(limparNome("Colegio Merda")).toBeNull();
    expect(limparNome("Escola Hitler")).toBeNull();
    expect(limparNome("Escola do Cu")).toBeNull();
    expect(limparNome(null)).toBeNull();
  });
});

describe("escolas", () => {
  const ESC = "KBCDF2";
  const T1 = "BCDFG2";
  const T2 = "BCDFG3";

  async function jogarEscola(h, clock, corpo) {
    return jogar(h, clock, {corpo: {pontos: 400, ...corpo}});
  }

  test("cria a escola na primeira partida com turma, soma depois e a turma guarda a escola", async () => {
    const {h, clock, db} = setup();
    let r = await jogarEscola(h, clock, {turma: T1, escola: ESC, escolaNome: "EMEF Prof. José da Silva"});
    expect(r.code).toBe(200);
    expect(r.body.escola).toMatchObject({codigo: ESC, nome: "EMEF Prof. José da Silva", total: 400});
    expect(r.body.escolaIgnorada).toBe(false);
    r = await jogarEscola(h, clock, {turma: T1, escola: ESC});
    expect(r.body.escola.total).toBe(800);
    r = await jogarEscola(h, clock, {turma: T2, escola: ESC});
    expect(r.body.escola.total).toBe(1200);
    const e = (await db.collection("jogo_cidades").doc("cotia").collection("escolas").doc(ESC).get()).data();
    expect(e).toMatchObject({nome: "EMEF Prof. José da Silva", total: 1200, partidas: 3, turmas: 2});
    const t = (await db.collection("jogo_turmas").doc(T1).get()).data();
    expect(t.escola).toBe(ESC);
  });

  test("escola sem nome válido é ignorada, mas a turma e a cidade pontuam", async () => {
    const {h, clock, db} = setup();
    const r = await jogarEscola(h, clock, {turma: T1, escola: ESC, escolaNome: "Escola da Porra"});
    expect(r.code).toBe(200);
    expect(r.body.escola).toBeNull();
    expect(r.body.escolaIgnorada).toBe(true);
    expect(r.body.turma.total).toBe(400);
    expect(r.body.cidade.total).toBe(400);
    const e = await db.collection("jogo_cidades").doc("cotia").collection("escolas").doc(ESC).get();
    expect(e.exists).toBe(false);
    const t = (await db.collection("jogo_turmas").doc(T1).get()).data();
    expect(t.escola).toBeUndefined();
  });

  test("turma que já tem escola não troca de escola; sem turma não há escola; código ruim dá 400", async () => {
    const {h, clock} = setup();
    await jogarEscola(h, clock, {turma: T1, escola: ESC, escolaNome: "Escola Alfa"});
    let r = await jogarEscola(h, clock, {turma: T1, escola: "MNPQRS", escolaNome: "Escola Beta"});
    expect(r.body.escola.codigo).toBe(ESC);
    r = await jogarEscola(h, clock, {escola: ESC, escolaNome: "Escola Alfa"});
    expect(r.code).toBe(200);
    expect(r.body.escola).toBeNull();
    r = await jogarEscola(h, clock, {turma: T1, escola: "abc"});
    expect(r.code).toBe(400);
    expect(r.body.error).toBe("escola_invalida");
  });

  test("ranking da cidade lista escolas da semana e geral; escondida some; turma mostra a posição da escola", async () => {
    const {h, clock, db} = setup();
    await jogarEscola(h, clock, {turma: T1, escola: ESC, escolaNome: "Escola Alfa", pontos: 900});
    await jogarEscola(h, clock, {turma: "MNPQR2", escola: "MNPQR3", escolaNome: "Escola Beta", pontos: 300});
    await jogarEscola(h, clock, {turma: "MNPQR4", escola: "MNPQR5", escolaNome: "Escola Gama", pontos: 600});
    clock.t += 30000;
    let r = res();
    await h.ranking(req("GET", null, {cidade: "cotia", turma: T1}), r);
    expect(r.body.escolas.semanal.map((x) => x.nome)).toEqual(["Escola Alfa", "Escola Gama", "Escola Beta"]);
    expect(r.body.escolas.geral.map((x) => x.total)).toEqual([900, 600, 300]);
    expect(r.body.turma.escola).toMatchObject({id: ESC, nome: "Escola Alfa", total: 900, posGeral: 1, posSemana: 1});
    // esconder pelo console: some das listas depois do cache
    await db.collection("jogo_cidades").doc("cotia").collection("escolas").doc("MNPQR5").set({oculta: true}, {merge: true});
    clock.t += 30000;
    r = res();
    await h.ranking(req("GET", null, {cidade: "cotia"}), r);
    expect(r.body.escolas.semanal.map((x) => x.nome)).toEqual(["Escola Alfa", "Escola Beta"]);
    expect(r.body.escolas.geral.map((x) => x.nome)).toEqual(["Escola Alfa", "Escola Beta"]);
  });

  test("sem cidade conhecida, escolas vem nulo", async () => {
    const {h} = setup();
    const r = res();
    await h.ranking(req("GET", null, {}), r);
    expect(r.body.escolas).toBeNull();
  });
});

describe("pedido de cidade fora da lista", () => {
  test("conta por código IBGE, valida o corpo e limita por endereço", async () => {
    const {h, db} = setup();
    const ip = {"x-forwarded-for": "9.9.9.9"};
    const pedir = (corpo) => {
      const r = res();
      return h.pedirCidade({method: "POST", body: corpo, query: {}, headers: ip}, r).then(() => r);
    };
    let r = await pedir({ibge: "3525904", nome: "Jundiaí", uf: "SP"});
    expect(r.code).toBe(200);
    r = await pedir({ibge: "3525904", nome: "Jundiaí", uf: "SP"});
    const d = (await db.collection("jogo_pedidos").doc("3525904").get()).data();
    expect(d).toMatchObject({ibge: "3525904", nome: "Jundiaí", uf: "SP", n: 2});
    expect((await pedir({ibge: "123", nome: "X", uf: "SP"})).code).toBe(400);
    expect((await pedir({ibge: "3525904", nome: "<script>", uf: "SP"})).code).toBe(400);
    expect((await pedir({ibge: "3525904", nome: "Jundiaí", uf: "S1"})).code).toBe(400);
    const g = res();
    await h.pedirCidade({method: "GET", body: null, query: {}, headers: ip}, g);
    expect(g.code).toBe(405);
    for (let i = 0; i < 8; i++) await pedir({ibge: "3525904", nome: "Jundiaí", uf: "SP"});
    expect((await pedir({ibge: "3525904", nome: "Jundiaí", uf: "SP"})).code).toBe(429);
  });
});

describe("jogadores no ranking (opt-in, apelido de lista fechada)", () => {
  const JID = "a1b2c3d4e5f60718293a4b5c";
  const jog = {jid: JID, ap: [0, 0], av: "1.2.0.3.0.1.0"};

  test("sem jid a partida vale e o ranking de jogadores fica vazio", async () => {
    const {clock, h} = setup();
    const r = await jogar(h, clock, {});
    expect(r.code).toBe(200);
    expect(r.body.jogador).toBeNull();
    const q = res();
    await h.ranking(req("GET", null, {}), q);
    expect(q.body.jogadores).toEqual({geral: [], semanal: []});
    expect(q.body.voce).toBeNull();
  });

  test("com jid soma total e semana, e o ranking mostra apelido sem expor o jid", async () => {
    const {clock, db, h} = setup();
    await jogar(h, clock, {corpo: {...jog, pontos: 400}});
    const r = await jogar(h, clock, {corpo: {...jog, pontos: 300}});
    expect(r.body.jogador).toEqual({total: 700, semana: 700});
    expect(db.read(`jogo_jogadores/${JID}`)).toMatchObject({cid: "cotia", total: 700, partidas: 2});
    const q = res();
    await h.ranking(req("GET", null, {jid: JID}), q);
    expect(q.body.jogadores.geral).toHaveLength(1);
    expect(q.body.jogadores.geral[0]).toMatchObject({ap: "Onça Veloz", av: "1.2.0.3.0.1.0", pts: 700});
    expect(q.body.jogadores.geral[0].cidade.id).toBe("cotia");
    expect(JSON.stringify(q.body)).not.toContain(JID);
    expect(q.body.voce).toEqual({posGeral: 1, posSemana: 1});
  });

  test("ordena do maior para o menor", async () => {
    const {clock, h} = setup();
    await jogar(h, clock, {corpo: {...jog, pontos: 100}});
    await jogar(h, clock, {corpo: {jid: "ffffffffffffffffffffffff", ap: [3, 4], av: "0.0.0.0.0.0.0", pontos: 900}});
    const q = res();
    await h.ranking(req("GET", null, {jid: JID}), q);
    expect(q.body.jogadores.semanal.map((x) => x.ap)).toEqual(["Tucano Gentil", "Onça Veloz"]);
    expect(q.body.voce.posSemana).toBe(2);
  });

  test("apelido fora da lista, avatar ruim ou jid ruim: a partida vale, o jogador é ignorado", async () => {
    const {clock, db, h} = setup();
    const ruins = [
      {...jog, ap: [99, 0]}, {...jog, ap: [0, -1]}, {...jog, ap: ["<b>", 0]}, {...jog, ap: [0]},
      {...jog, av: "x.y"}, {...jog, av: "1.2.3"}, {...jog, jid: "curto"}, {...jog, jid: "ZZZZZZZZZZZZZZZZZZZZZZZZ"},
    ];
    for (const j of ruins) {
      const r = await jogar(h, clock, {corpo: {...j, pontos: 50}});
      expect(r.code).toBe(200);
      expect(r.body.jogador).toBeNull();
    }
    expect(db.read(`jogo_jogadores/${JID}`)).toBeUndefined();
    expect(db.read("jogo_cidades/cotia").total).toBe(400);
  });

  test("texto livre no apelido não passa (só índices)", async () => {
    const {clock, db, h} = setup();
    const r = await jogar(h, clock, {corpo: {...jog, ap: ["Maria", "Silva"]}});
    expect(r.body.jogador).toBeNull();
    expect(db.read(`jogo_jogadores/${JID}`)).toBeUndefined();
  });

  test("missão também soma para o jogador", async () => {
    const {clock, h} = setup();
    const r = await jogar(h, clock, {tipo: "m", corpo: {...jog, pontos: 120}});
    expect(r.body.jogador.total).toBe(120);
  });

  test("apagar remove o jogador e a semana; a cidade continua com os pontos", async () => {
    const {clock, db, h} = setup();
    await jogar(h, clock, {corpo: {...jog, pontos: 400}});
    const a = res();
    await h.apagarJogador(req("POST", {jid: JID}), a);
    expect(a.code).toBe(200);
    expect(db.read(`jogo_jogadores/${JID}`)).toBeUndefined();
    expect(db.read(`jogo_semanas/2026-W45/jogadores/${JID}`)).toBeUndefined();
    expect(db.read("jogo_cidades/cotia").total).toBe(400);
    const q = res();
    await h.ranking(req("GET", null, {}), q);
    expect(q.body.jogadores.geral).toEqual([]);
    const m = res();
    await h.apagarJogador(req("GET", null), m);
    expect(m.code).toBe(405);
    const bad = res();
    await h.apagarJogador(req("POST", {jid: "x"}), bad);
    expect(bad.code).toBe(400);
  });
});
