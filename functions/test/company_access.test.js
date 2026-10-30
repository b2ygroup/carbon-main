"use strict";

// Acesso por equipe com perfis (RBAC) criados pela própria empresa: convite, cargo,
// permissões granulares, administradores, proteção contra escalada de privilégio,
// expiração, isolamento entre empresas e registro de QUEM fez cada ação.

const crypto = require("crypto");
const {FakeDB, DOC_ID} = require("./fake_firestore");
const {createInventoryHandlers} = require("../inventory_audit");
const {createTeamHandlers} = require("../company_access");

class TS {
  constructor(ms) {
    this.ms = ms;
  }
  toMillis() {
    return this.ms;
  }
  toDate() {
    return new Date(this.ms);
  }
  static fromDate(d) {
    return new TS(d.getTime());
  }
}

const YEAR = new Date().getFullYear() - 1;
const DAY = 86400000;
const code = async (p) => {
  try {
    await p;
    return "ok";
  } catch (e) {
    return e.code;
  }
};
const rq = (uid, data, email) => ({auth: uid ? {uid, token: email ? {email} : {}} : null, data: data || {}});

function setup(opts = {}) {
  const clock = {t: Date.UTC(2026, 9, 29, 12, 0, 0)};
  const now = () => clock.t;
  const db = new FakeDB({now, makeTimestamp: (ms) => new TS(ms)});
  const deps = {db, FieldValue: db.FieldValue, Timestamp: TS, FieldPath: {documentId: () => DOC_ID}, now};
  const inv = createInventoryHandlers({...deps, bucket: () => ({})});
  const team = createTeamHandlers({...deps, ...opts});
  db.seed("users/C1", {accountType: "PJ", fullName: "Indústria Alfa", tradeName: "Alfa", email: "contato@alfa.com"});
  db.seed("users/C2", {accountType: "PJ", fullName: "Indústria Beta"});
  const people = {
    ANA: "Ana Analista", VIT: "Vitor Leitor", VER: "Vera Verificadora", ADM: "Diego Admin",
    GES: "Gabi Gestora", COM: "Carla Comitê",
  };
  Object.entries(people).forEach(([uid, fullName]) => db.seed(`users/${uid}`, {fullName}));
  return {db, clock, inv, team};
}

const decl = (over = {}) => ({
  year: YEAR, scope: 2, category: "s2_localizacao", method: "calculado", verification: "declared",
  activityQty: 100000, activityUnit: "kWh", factor: 0.0385, factorSource: "MCTI", tco2e: 3.85, ...over,
});

// O titular convida e a pessoa aceita com o próprio login.
async function enter(team, uid, email, role, extra = {}, companyId = "C1") {
  const invite = await team.inviteCompanyMember(rq(companyId, {email, role, ...extra}));
  await team.acceptCompanyInvite(rq(uid, {code: invite.code}, email));
  return invite;
}

const as = (uid, data = {}) => rq(uid, {companyId: "C1", ...data});

describe("convite", () => {
  test("o código aparece uma vez e só o hash fica guardado", async () => {
    const {db, team} = setup();
    const r = await team.inviteCompanyMember(rq("C1", {email: "Ana@Alfa.com", role: "analyst", title: "Analista de ESG"}));
    expect(r.code).toMatch(/^[A-Z2-9]{5}-[A-Z2-9]{5}$/);
    const stored = db.read(`company_invites/${r.inviteId}`);
    expect(stored).toMatchObject({email: "ana@alfa.com", title: "Analista de ESG", role: "analyst"});
    expect(JSON.stringify(stored)).not.toContain(r.code.replace("-", ""));
    expect(stored.codeHash).toBe(crypto.createHash("sha256").update(r.code.replace("-", "")).digest("hex"));
  });

  test("valida e-mail, perfil e prazo; perfil de prazo obrigatório recebe 30 dias por padrão", async () => {
    const {team} = setup();
    expect(await code(team.inviteCompanyMember(rq("C1", {email: "x", role: "analyst"})))).toBe("invalid-argument");
    expect(await code(team.inviteCompanyMember(rq("C1", {email: "a@b.com", role: "dono"})))).toBe("invalid-argument");
    expect(await code(team.inviteCompanyMember(rq("C1", {email: "a@b.com", role: "owner"})))).toBe("invalid-argument");
    expect(await code(team.inviteCompanyMember(rq("C1", {email: "a@b.com", role: "viewer", accessDays: 0})))).toBe("invalid-argument");
    expect(await code(team.inviteCompanyMember(rq(null, {email: "a@b.com", role: "viewer"})))).toBe("unauthenticated");
    expect(await code(team.inviteCompanyMember(rq("C1", {email: "contato@alfa.com", role: "viewer"})))).toBe("invalid-argument");
    const v = await team.inviteCompanyMember(rq("C1", {email: "ver@org.com", role: "verifier"}));
    const inv = (await team.listCompanyTeam(rq("C1"))).invites.find((i) => i.id === v.inviteId);
    expect(inv.accessDays).toBe(30);
  });

  test("não aceita convite duplicado nem passa do limite de pessoas", async () => {
    const {team} = setup({maxTeam: 5});
    await team.inviteCompanyMember(rq("C1", {email: "a@b.com", role: "viewer"}));
    expect(await code(team.inviteCompanyMember(rq("C1", {email: "a@b.com", role: "viewer"})))).toBe("already-exists");
    for (let i = 0; i < 4; i++) await team.inviteCompanyMember(rq("C1", {email: `p${i}@b.com`, role: "viewer"}));
    expect(await code(team.inviteCompanyMember(rq("C1", {email: "extra@b.com", role: "viewer"})))).toBe("resource-exhausted");
  });

  test("só o e-mail convidado aceita, uma vez, antes de vencer", async () => {
    const {clock, team} = setup();
    const r = await team.inviteCompanyMember(rq("C1", {email: "ana@alfa.com", role: "analyst"}));
    expect(await code(team.acceptCompanyInvite(rq("ANA", {code: r.code}, "outra@pessoa.com")))).toBe("permission-denied");
    expect(await code(team.acceptCompanyInvite(rq("ANA", {code: "AAAAA-BBBBB"}, "ana@alfa.com")))).toBe("not-found");
    expect(await code(team.acceptCompanyInvite(rq("ANA", {code: "123"}, "ana@alfa.com")))).toBe("invalid-argument");
    expect(await code(team.acceptCompanyInvite(rq("ANA", {code: r.code}, "")))).toBe("failed-precondition");
    await expect(team.acceptCompanyInvite(rq("ANA", {code: r.code.toLowerCase()}, "ANA@alfa.com")))
        .resolves.toEqual({companyId: "C1", role: "analyst"});
    expect(await code(team.acceptCompanyInvite(rq("VIT", {code: r.code}, "ana@alfa.com")))).toBe("not-found");

    const r2 = await team.inviteCompanyMember(rq("C1", {email: "vit@alfa.com", role: "viewer"}));
    clock.t += 8 * DAY;
    expect(await code(team.acceptCompanyInvite(rq("VIT", {code: r2.code}, "vit@alfa.com")))).toBe("failed-precondition");
  });

  test("convite revogado não funciona mais", async () => {
    const {team} = setup();
    const r = await team.inviteCompanyMember(rq("C1", {email: "ana@alfa.com", role: "analyst"}));
    await team.revokeCompanyInvite(rq("C1", {inviteId: r.inviteId}));
    expect(await code(team.acceptCompanyInvite(rq("ANA", {code: r.code}, "ana@alfa.com")))).toBe("not-found");
    expect(await code(team.revokeCompanyInvite(rq("C2", {inviteId: r.inviteId})))).toBe("not-found");
  });
});

describe("modelos prontos no inventário", () => {
  async function equipe() {
    const ctx = setup();
    await enter(ctx.team, "ANA", "ana@alfa.com", "analyst", {title: "Analista de Sustentabilidade"});
    await enter(ctx.team, "VIT", "vit@alfa.com", "viewer");
    await enter(ctx.team, "VER", "ver@org.com", "verifier", {accessDays: 10});
    await enter(ctx.team, "COM", "com@alfa.com", "approver", {title: "Diretora Financeira"});
    return ctx;
  }

  test("analista lança e a trilha mostra quem fez, o cargo e o perfil", async () => {
    const {db, inv} = await equipe();
    const r = await inv.saveEmissionDeclaration(as("ANA", decl()));
    expect(db.read(`emission_declarations/${r.id}`)).toMatchObject({companyId: "C1", createdBy: "ANA", updatedBy: "ANA"});
    const t = await inv.getAuditTrail(as("VIT"));
    const ev = t.events.find((e) => e.type === "declaration_created");
    expect(ev).toMatchObject({
      actorUid: "ANA", actorRole: "analyst", actorName: "Ana Analista",
      actorTitle: "Analista de Sustentabilidade", actorRoleLabel: "Analista",
    });
    expect(t.integrity.ok).toBe(true);
    expect(JSON.parse(db.read(`audit_events/C1_${String(ev.seq).padStart(8, "0")}`).dataJson).actor).toEqual({uid: "ANA", role: "analyst"});
  });

  test("a ação do titular aparece como conta da empresa", async () => {
    const {inv} = await equipe();
    await inv.saveEmissionDeclaration(rq("C1", decl()));
    const t = await inv.getAuditTrail(rq("C1"));
    expect(t.events.find((e) => e.type === "declaration_created"))
        .toMatchObject({actorRole: "owner", actorName: "Conta da empresa", actorRoleLabel: "Titular da conta"});
  });

  test("leitor e verificador veem tudo e não alteram nada", async () => {
    const {inv} = await equipe();
    const {id} = await inv.saveEmissionDeclaration(as("ANA", decl()));
    for (const uid of ["VIT", "VER"]) {
      await expect(inv.getInventoryDossier(as(uid, {year: YEAR}))).resolves.toHaveProperty("packageHash");
      await expect(inv.getAuditTrail(as(uid))).resolves.toHaveProperty("events");
      expect(await code(inv.saveEmissionDeclaration(as(uid, decl())))).toBe("permission-denied");
      expect(await code(inv.deleteEmissionDeclaration(as(uid, {id})))).toBe("permission-denied");
      expect(await code(inv.importEmissionDeclarations(as(uid, {year: YEAR, csvText: "categoria\ns3_residuos"})))).toBe("permission-denied");
      expect(await code(inv.runInventoryValidation(as(uid, {year: YEAR})))).toBe("permission-denied");
      expect(await code(inv.removeAuditDocument(as(uid, {documentId: "x"})))).toBe("permission-denied");
      expect(await code(inv.submitInventoryForVerification(as(uid, {year: YEAR})))).toBe("permission-denied");
    }
  });

  test("analista prepara mas não envia; aprovador valida e envia mas não lança", async () => {
    const {inv} = await equipe();
    await inv.saveEmissionDeclaration(as("ANA", decl()));
    await expect(inv.runInventoryValidation(as("ANA", {year: YEAR}))).resolves.toBeDefined();
    expect(await code(inv.submitInventoryForVerification(as("ANA", {year: YEAR})))).toBe("permission-denied");

    expect(await code(inv.saveEmissionDeclaration(as("COM", decl())))).toBe("permission-denied");
    await expect(inv.runInventoryValidation(as("COM", {year: YEAR}))).resolves.toBeDefined();
    // a permissão de enviar vale; o resultado depende da pré-validação (erros de evidência)
    expect(["ok", "failed-precondition"]).toContain(await code(inv.submitInventoryForVerification(as("COM", {year: YEAR}))));
  });

  test("acesso do verificador acaba na data", async () => {
    const {clock, inv} = await equipe();
    await expect(inv.getAuditTrail(as("VER"))).resolves.toBeDefined();
    clock.t += 11 * DAY;
    expect(await code(inv.getAuditTrail(as("VER")))).toBe("permission-denied");
    await expect(inv.getAuditTrail(as("ANA"))).resolves.toBeDefined();
  });

  test("quem não é da equipe não entra, nem informando o companyId", async () => {
    const {inv} = await equipe();
    expect(await code(inv.getAuditTrail(rq("STRANGER", {companyId: "C1"})))).toBe("permission-denied");
    expect(await code(inv.saveEmissionDeclaration(rq("STRANGER", {companyId: "C1", ...decl()})))).toBe("permission-denied");
  });

  test("equipe de uma empresa não acessa outra e dados não vazam", async () => {
    const {inv} = await equipe();
    expect(await code(inv.getAuditTrail(rq("ANA", {companyId: "C2"})))).toBe("permission-denied");
    await inv.saveEmissionDeclaration(as("ANA", decl()));
    const d = await inv.getInventoryDossier(rq("C2", {year: YEAR}));
    expect(d.manifest.totals.total).toBe(0);
  });

  test("vínculo antigo, sem o campo de permissões, cai no modelo pelo perfil", async () => {
    const {db, inv} = setup();
    db.seed("company_members/C1_OLD", {companyId: "C1", uid: "OLD", role: "analyst", status: "active", expiresAtMs: null});
    await expect(inv.saveEmissionDeclaration(as("OLD", decl()))).resolves.toBeDefined();
    expect(await code(inv.submitInventoryForVerification(as("OLD", {year: YEAR})))).toBe("permission-denied");
  });
});

describe("perfis criados pela empresa", () => {
  const comite = {name: "Comitê ESG", description: "Valida e aprova", permissions: ["validate", "submit"]};

  test("cria perfil: sempre inclui consultar, ignora duplicidade de nome e barra permissão desconhecida", async () => {
    const {team} = setup();
    const {roleId} = await team.createCompanyRole(rq("C1", comite));
    expect(roleId).toMatch(/^c_[a-z0-9]{8}$/);
    const list = await team.listCompanyTeam(rq("C1"));
    expect(list.roles.find((r) => r.id === roleId)).toMatchObject({name: "Comitê ESG", permissions: ["read", "validate", "submit"], builtin: false});
    expect(list.roles.map((r) => r.id)).toEqual(expect.arrayContaining(["admin", "approver", "analyst", "viewer", "verifier"]));
    expect(list.roles.some((r) => r.id === "owner")).toBe(false);
    expect(list.permissionCatalog.map((p) => p.id)).toContain("roles");
    expect(await code(team.createCompanyRole(rq("C1", {...comite, name: "comitê esg"})))).toBe("already-exists");
    expect(await code(team.createCompanyRole(rq("C1", {...comite, name: "Analista"})))).toBe("already-exists");
    expect(await code(team.createCompanyRole(rq("C1", {name: "X", permissions: ["read"]})))).toBe("invalid-argument");
    expect(await code(team.createCompanyRole(rq("C1", {name: "Hackers", permissions: ["root"]})))).toBe("invalid-argument");
  });

  test("limite de perfis próprios", async () => {
    const {team} = setup();
    for (let i = 0; i < 20; i++) await team.createCompanyRole(rq("C1", {name: `Perfil ${i}`, permissions: ["read"]}));
    expect(await code(team.createCompanyRole(rq("C1", {name: "Perfil 21", permissions: ["read"]})))).toBe("resource-exhausted");
  });

  test("a pessoa com o perfil próprio ganha exatamente as permissões dele", async () => {
    const {inv, team} = setup();
    const {roleId} = await team.createCompanyRole(rq("C1", comite));
    await enter(team, "COM", "com@alfa.com", roleId, {title: "Diretora de Sustentabilidade"});
    expect(await code(inv.saveEmissionDeclaration(as("COM", decl())))).toBe("permission-denied");
    await expect(inv.runInventoryValidation(as("COM", {year: YEAR}))).resolves.toBeDefined();
    expect(["ok", "failed-precondition"]).toContain(await code(inv.submitInventoryForVerification(as("COM", {year: YEAR}))));
    const t = await inv.getAuditTrail(as("COM"));
    const ev = t.events.find((e) => e.type === "validation_run");
    expect(ev).toMatchObject({actorRoleLabel: "Comitê ESG", actorTitle: "Diretora de Sustentabilidade"});
  });

  test("editar o perfil vale na hora para quem já o tem", async () => {
    const {inv, team} = setup();
    const {roleId} = await team.createCompanyRole(rq("C1", comite));
    await enter(team, "COM", "com@alfa.com", roleId);
    const r = await team.updateCompanyRole(rq("C1", {roleId, name: "Comitê ESG", permissions: ["validate"]}));
    expect(r.affected).toBe(1);
    expect(await code(inv.submitInventoryForVerification(as("COM", {year: YEAR})))).toBe("permission-denied");
    await expect(inv.runInventoryValidation(as("COM", {year: YEAR}))).resolves.toBeDefined();
    await team.updateCompanyRole(rq("C1", {roleId, name: "Comitê ESG", permissions: ["write"]}));
    await expect(inv.saveEmissionDeclaration(as("COM", decl()))).resolves.toBeDefined();
  });

  test("só apaga perfil sem uso; convite com perfil apagado não é aceito; a trilha mostra 'Perfil removido'", async () => {
    const {inv, team} = setup();
    const {roleId} = await team.createCompanyRole(rq("C1", comite));
    await enter(team, "COM", "com@alfa.com", roleId);
    await inv.runInventoryValidation(as("COM", {year: YEAR}));
    expect(await code(team.deleteCompanyRole(rq("C1", {roleId})))).toBe("failed-precondition");
    const pend = await team.inviteCompanyMember(rq("C1", {email: "novo@alfa.com", role: roleId}));
    await team.removeCompanyMember(rq("C1", {uid: "COM"}));
    expect(await code(team.deleteCompanyRole(rq("C1", {roleId})))).toBe("failed-precondition"); // convite pendente
    await team.revokeCompanyInvite(rq("C1", {inviteId: pend.inviteId}));
    await expect(team.deleteCompanyRole(rq("C1", {roleId}))).resolves.toEqual({ok: true});
    expect(await code(team.inviteCompanyMember(rq("C1", {email: "outro@alfa.com", role: roleId})))).toBe("invalid-argument");
    const t = await inv.getAuditTrail(rq("C1"));
    expect(t.events.find((e) => e.type === "validation_run").actorRoleLabel).toBe("Perfil removido");
    expect(t.events.map((e) => e.type)).toEqual(expect.arrayContaining(["role_created", "role_deleted"]));
    expect(t.integrity.ok).toBe(true);
  });

  test("perfil de prazo obrigatório: exige prazo e não passa a valer para quem está sem prazo", async () => {
    const {team} = setup();
    const {roleId} = await team.createCompanyRole(rq("C1", {name: "Auditoria externa", permissions: ["read"], expiryRequired: true}));
    const i = await team.inviteCompanyMember(rq("C1", {email: "aud@x.com", role: roleId}));
    expect((await team.listCompanyTeam(rq("C1"))).invites.find((x) => x.id === i.inviteId).accessDays).toBe(30);

    const {roleId: livre} = await team.createCompanyRole(rq("C1", {name: "Gestão livre", permissions: ["read"]}));
    await enter(team, "VIT", "vit@alfa.com", livre);
    expect(await code(team.updateCompanyRole(rq("C1", {roleId: livre, name: "Gestão livre", permissions: ["read"], expiryRequired: true}))))
        .toBe("failed-precondition");
  });

  test("a trilha dos perfis guarda o que mudou, sem nome nem e-mail", async () => {
    const {db, team} = setup();
    const {roleId} = await team.createCompanyRole(rq("C1", comite));
    await enter(team, "COM", "com@alfa.com", roleId);
    const events = [...db.docs.entries()].filter(([k]) => k.startsWith("audit_events/")).map(([, v]) => v);
    const created = events.find((e) => e.type === "role_created");
    expect(JSON.parse(created.dataJson)).toMatchObject({roleId, name: "Comitê ESG", permissions: ["read", "validate", "submit"]});
    const all = JSON.stringify(events);
    expect(all).not.toContain("com@alfa.com");
    expect(all).not.toContain("Carla Comitê");
  });
});

describe("administradores e escalada de privilégio", () => {
  test("administrador da empresa gere pessoas e perfis, sem ser o titular", async () => {
    const {inv, team} = setup();
    await enter(team, "ADM", "adm@alfa.com", "admin", {title: "CIO"});
    const r = await team.inviteCompanyMember(as("ADM", {email: "ana@alfa.com", role: "analyst"}));
    await team.acceptCompanyInvite(rq("ANA", {code: r.code}, "ana@alfa.com"));
    await expect(inv.saveEmissionDeclaration(as("ANA", decl()))).resolves.toBeDefined();
    await expect(team.createCompanyRole(as("ADM", {name: "Jurídico", permissions: ["read"]}))).resolves.toBeDefined();
    await team.removeCompanyMember(as("ADM", {uid: "ANA"}));
    expect(await code(inv.getAuditTrail(as("ANA")))).toBe("permission-denied");
    const t = await inv.getAuditTrail(rq("C1"));
    expect(t.events.find((e) => e.type === "member_invited")).toMatchObject({actorUid: "ADM", actorRole: "admin", actorTitle: "CIO"});
  });

  test("quem gere pessoas só concede o que tem", async () => {
    const {team} = setup();
    const {roleId} = await team.createCompanyRole(rq("C1", {name: "RH", permissions: ["team"]}));
    await enter(team, "GES", "ges@alfa.com", roleId);
    // RH só tem consultar + gerir pessoas
    await expect(team.inviteCompanyMember(as("GES", {email: "l@alfa.com", role: "viewer"}))).resolves.toBeDefined();
    expect(await code(team.inviteCompanyMember(as("GES", {email: "a@alfa.com", role: "analyst"})))).toBe("permission-denied");
    expect(await code(team.inviteCompanyMember(as("GES", {email: "d@alfa.com", role: "admin"})))).toBe("permission-denied");
    expect(await code(team.createCompanyRole(as("GES", {name: "Novo", permissions: ["read"]})))).toBe("permission-denied");
  });

  test("quem gere perfis não cria perfil mais forte que o próprio", async () => {
    const {team} = setup();
    const {roleId} = await team.createCompanyRole(rq("C1", {name: "Gestor de perfis", permissions: ["roles", "validate"]}));
    await enter(team, "GES", "ges@alfa.com", roleId);
    await expect(team.createCompanyRole(as("GES", {name: "Revisor", permissions: ["validate"]}))).resolves.toBeDefined();
    expect(await code(team.createCompanyRole(as("GES", {name: "Poderoso", permissions: ["submit"]})))).toBe("permission-denied");
    expect(await code(team.updateCompanyRole(as("GES", {roleId, name: "Gestor de perfis", permissions: ["roles", "validate", "write"]}))))
        .toBe("permission-denied");
  });

  test("ninguém altera o próprio acesso nem o de quem tem mais poder", async () => {
    const {team} = setup();
    const {roleId} = await team.createCompanyRole(rq("C1", {name: "RH", permissions: ["team"]}));
    await enter(team, "GES", "ges@alfa.com", roleId);
    await enter(team, "ADM", "adm@alfa.com", "admin");
    expect(await code(team.updateCompanyMember(as("GES", {uid: "GES", role: "viewer"})))).toBe("permission-denied");
    expect(await code(team.removeCompanyMember(as("GES", {uid: "GES"})))).toBe("permission-denied");
    expect(await code(team.updateCompanyMember(as("GES", {uid: "ADM", role: "viewer"})))).toBe("permission-denied");
    expect(await code(team.removeCompanyMember(as("GES", {uid: "ADM"})))).toBe("permission-denied");
    // o titular sempre consegue
    await expect(team.removeCompanyMember(rq("C1", {uid: "ADM"}))).resolves.toEqual({ok: true});
  });

  test("analista não mexe na equipe; sem companyId age na própria conta", async () => {
    const {db, team} = setup();
    await enter(team, "ANA", "ana@alfa.com", "analyst");
    expect(await code(team.inviteCompanyMember(as("ANA", {email: "novo@alfa.com", role: "viewer"})))).toBe("permission-denied");
    expect(await code(team.listCompanyTeam(as("ANA")))).toBe("permission-denied");
    await team.inviteCompanyMember(rq("ANA", {email: "novo@alfa.com", role: "viewer"}));
    const invites = [...db.docs.values()].filter((d) => d.email === "novo@alfa.com");
    expect(invites.every((i) => i.companyId === "ANA")).toBe(true);
    expect(await code(team.removeCompanyMember(rq("C2", {uid: "ANA"})))).toBe("not-found");
  });
});

describe("gestão da equipe", () => {
  test("remover corta o acesso na hora; mudar o perfil vale na hora; o histórico continua com nome e cargo", async () => {
    const {inv, team} = setup();
    await enter(team, "ANA", "ana@alfa.com", "analyst", {title: "Analista Sênior"});
    await inv.saveEmissionDeclaration(as("ANA", decl()));
    await team.updateCompanyMember(rq("C1", {uid: "ANA", role: "viewer"}));
    expect(await code(inv.saveEmissionDeclaration(as("ANA", decl())))).toBe("permission-denied");
    await expect(inv.getAuditTrail(as("ANA"))).resolves.toBeDefined();
    await team.removeCompanyMember(rq("C1", {uid: "ANA"}));
    expect(await code(inv.getAuditTrail(as("ANA")))).toBe("permission-denied");
    expect(await code(team.removeCompanyMember(rq("C1", {uid: "ANA"})))).toBe("not-found");
    const t = await inv.getAuditTrail(rq("C1"));
    expect(t.events.map((e) => e.type)).toEqual(expect.arrayContaining(["member_invited", "member_joined", "member_role_changed", "member_removed"]));
    expect(t.integrity.ok).toBe(true);
    expect(t.events.find((e) => e.type === "declaration_created"))
        .toMatchObject({actorUid: "ANA", actorName: "Ana Analista", actorTitle: "Analista Sênior"});
  });

  test("ao remover, o vínculo perde e-mail e nome e a pessoa pode voltar com novo convite", async () => {
    const {db, team} = setup();
    await enter(team, "ANA", "ana@alfa.com", "analyst");
    await team.removeCompanyMember(rq("C1", {uid: "ANA"}));
    expect(db.read("company_members/C1_ANA")).toMatchObject({status: "removed", email: "", name: ""});
    expect((await team.listCompanyTeam(rq("C1"))).members).toHaveLength(0);
    await enter(team, "ANA", "ana@alfa.com", "viewer");
    expect((await team.listCompanyTeam(rq("C1"))).members[0]).toMatchObject({uid: "ANA", role: "viewer"});
  });

  test("se a conta da pessoa foi apagada, a trilha mostra 'Pessoa removida' e segue íntegra", async () => {
    const {db, inv, team} = setup();
    await enter(team, "ANA", "ana@alfa.com", "analyst");
    await inv.saveEmissionDeclaration(as("ANA", decl()));
    db.docs.delete("users/ANA");
    const t = await inv.getAuditTrail(rq("C1"));
    expect(t.events.find((e) => e.type === "declaration_created").actorName).toBe("Pessoa removida");
    expect(t.integrity.ok).toBe(true);
  });

  test("troca de cargo sem mudar o perfil mantém prazo e permissões", async () => {
    const {team} = setup();
    await enter(team, "VER", "ver@org.com", "verifier", {accessDays: 10});
    const before = (await team.listCompanyTeam(rq("C1"))).members[0].expiresAtMs;
    await team.updateCompanyMember(rq("C1", {uid: "VER", title: "Auditor líder"}));
    const m = (await team.listCompanyTeam(rq("C1"))).members[0];
    expect(m).toMatchObject({title: "Auditor líder", role: "verifier"});
    expect(m.expiresAtMs).toBe(before);
  });

  test("perfil de prazo obrigatório pede prazo ao ser atribuído", async () => {
    const {team} = setup();
    await enter(team, "ANA", "ana@alfa.com", "analyst");
    await team.updateCompanyMember(rq("C1", {uid: "ANA", role: "verifier", accessDays: 5}));
    const m = (await team.listCompanyTeam(rq("C1"))).members[0];
    expect(m.role).toBe("verifier");
    expect(m.expiresAtMs).not.toBeNull();
  });

  test("lista traz o titular, a equipe com perfil e cargo e os convites pendentes, sem hash de código", async () => {
    const {team} = setup();
    await enter(team, "VER", "ver@org.com", "verifier", {accessDays: 3, title: "Auditor"});
    await team.inviteCompanyMember(rq("C1", {email: "pend@alfa.com", role: "viewer"}));
    const r = await team.listCompanyTeam(rq("C1"));
    expect(r.owner).toMatchObject({uid: "C1", name: "Indústria Alfa"});
    expect(r.members).toHaveLength(1);
    expect(r.members[0]).toMatchObject({uid: "VER", role: "verifier", roleLabel: "Verificador externo", title: "Auditor", email: "ver@org.com", expired: false});
    expect(r.invites).toHaveLength(1);
    expect(r.invites[0].roleLabel).toBe("Leitor");
    expect(JSON.stringify(r)).not.toContain("codeHash");
  });

  test("minhas empresas: a própria e as da equipe, com perfil, cargo e permissões, sem acessos vencidos", async () => {
    const {clock, team} = setup();
    await enter(team, "ANA", "ana@alfa.com", "analyst", {title: "Analista"});
    await enter(team, "ANA", "ana@alfa.com", "viewer", {accessDays: 2}, "C2");
    let r = await team.getMyCompanyAccess(rq("ANA"));
    expect(r.own).toMatchObject({companyId: "ANA", role: "owner"});
    expect(r.memberships.map((m) => [m.companyName, m.role, m.roleLabel])).toEqual([
      ["Alfa", "analyst", "Analista"], ["Indústria Beta", "viewer", "Leitor"],
    ]);
    expect(r.memberships[0]).toMatchObject({title: "Analista", permissions: ["read", "write", "documents", "validate"]});
    clock.t += 3 * DAY;
    r = await team.getMyCompanyAccess(rq("ANA"));
    expect(r.memberships.map((m) => m.companyId)).toEqual(["C1"]);
    expect(await code(team.getMyCompanyAccess(rq(null)))).toBe("unauthenticated");
  });
});
