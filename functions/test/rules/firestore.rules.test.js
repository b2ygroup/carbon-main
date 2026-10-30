// Testes das regras do Firestore (frota, motoristas, reciclagem, mata).
//
// NÃO foram executados no ambiente de desenvolvimento do assistente (sem emulador).
// Para rodar na sua máquina:
//   cd functions && npm i -D @firebase/rules-unit-testing
//   firebase emulators:exec --only firestore --project demo-b2y \
//     "npx jest --runInBand --testPathIgnorePatterns=/node_modules/ --testPathPattern=test/rules"
// (o jest do projeto ignora test/rules por padrão; o comando acima sobrescreve isso)
const fs = require("fs");
const path = require("path");
const {initializeTestEnvironment, assertSucceeds, assertFails} = require("@firebase/rules-unit-testing");

let env;

beforeAll(async () => {
  env = await initializeTestEnvironment({
    projectId: "demo-b2y",
    firestore: {rules: fs.readFileSync(path.join(__dirname, "../../../firestore.rules"), "utf8")},
  });
});
afterAll(() => env.cleanup());
beforeEach(async () => {
  await env.clearFirestore();
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await db.doc("users/C1").set({accountType: "PJ", companyId: "C1"});
    await db.doc("users/D1").set({accountType: "PF", companyId: "C1", driverActive: true, driverType: "own"});
    await db.doc("users/X1").set({accountType: "PF", companyId: "C2"});
    await db.doc("users/P1").set({accountType: "PF"});
    await db.doc("vehicles/vC").set({userId: "C1", companyId: "C1", licensePlate: "AAA1A11"});
    await db.doc("vehicles/vD").set({userId: "D1", companyId: "C1", licensePlate: "BBB2B22"});
    await db.doc("trips/t1").set({userId: "D1", companyId: "C1"});
    await db.doc("active_trips/D1").set({companyId: "C1"});
    await db.doc("carbon_offsets/o1").set({userId: "D1", companyId: "C1"});
    await db.doc("recycling_registrations/r1").set({userId: "P1", status: "pending_review"});
    await db.doc("forest_areas/f1").set({userId: "P1"});
  });
});

const as = (uid) => env.authenticatedContext(uid).firestore();

describe("users", () => {
  test("empresa lê os motoristas; motorista não lê outro motorista; outra empresa não lê", async () => {
    await assertSucceeds(as("C1").doc("users/D1").get());
    await assertFails(as("C2").doc("users/D1").get());
    await assertFails(as("P1").doc("users/D1").get());
  });
  test("empresa cria motorista com companyId dela, mas não de outra empresa", async () => {
    await assertSucceeds(as("C1").doc("users/NEW").set({accountType: "PF", companyId: "C1", driverType: "third_party"}));
    await assertFails(as("C1").doc("users/NEW2").set({accountType: "PF", companyId: "C2"}));
  });
  test("motorista não reativa a si mesmo nem troca de empresa nem vira admin", async () => {
    await assertFails(as("D1").doc("users/D1").update({driverActive: false}));
    await assertFails(as("D1").doc("users/D1").update({companyId: "C2"}));
    await assertFails(as("D1").doc("users/D1").update({driverType: "third_party"}));
    await assertFails(as("D1").doc("users/D1").update({isAdmin: true}));
    await assertSucceeds(as("D1").doc("users/D1").update({fullName: "João"}));
  });
  test("pessoa sem empresa não consegue se vincular a uma empresa", async () => {
    await assertFails(as("P1").doc("users/P1").update({companyId: "C1"}));
  });
});

describe("frota", () => {
  test("empresa lê veículos e viagens dos motoristas; motorista lê veículo da empresa; estranho não", async () => {
    await assertSucceeds(as("C1").doc("vehicles/vD").get());
    await assertSucceeds(as("D1").doc("vehicles/vC").get());
    await assertFails(as("X1").doc("vehicles/vC").get());
    await assertSucceeds(as("C1").doc("trips/t1").get());
    await assertFails(as("X1").doc("trips/t1").get());
  });
  test("viagens e viagem ao vivo só o servidor escreve", async () => {
    await assertFails(as("D1").doc("trips/t2").set({userId: "D1"}));
    await assertFails(as("D1").doc("active_trips/D1").set({companyId: "C1"}));
    await assertSucceeds(as("C1").doc("active_trips/D1").get());
    await assertFails(as("X1").doc("active_trips/D1").get());
  });
  test("compensações da empresa visíveis para a empresa", async () => {
    await assertSucceeds(as("C1").doc("carbon_offsets/o1").get());
    await assertFails(as("X1").doc("carbon_offsets/o1").get());
  });
  test("auditoria da frota não é legível por motorista", async () => {
    await assertFails(as("D1").doc("fleet_audit/a1").get());
  });
});

describe("reciclagem e mata", () => {
  test("usuário cria registro pendente para si, mas não aprovado nem para outro", async () => {
    await assertSucceeds(as("P1").collection("recycling_registrations").add({userId: "P1", status: "pending_review"}));
    await assertFails(as("P1").collection("recycling_registrations").add({userId: "P1", status: "approved"}));
    await assertFails(as("P1").collection("recycling_registrations").add({userId: "X1", status: "pending_review"}));
  });
  test("usuário não altera o status do próprio registro", async () => {
    await assertFails(as("P1").doc("recycling_registrations/r1").update({status: "approved"}));
  });
  test("área de mata não aceita escrita direta do app", async () => {
    await assertFails(as("P1").doc("forest_areas/f1").update({documentStatus: "approved"}));
    await assertSucceeds(as("P1").doc("forest_areas/f1").get());
  });
});

describe("equipe da empresa (inventário)", () => {
  const FUTURE = Date.now() + 30 * 86400000;
  const PAST = Date.now() - 86400000;
  beforeEach(async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      const db = ctx.firestore();
      await db.doc("emission_declarations/e1").set({companyId: "C1", year: 2025});
      await db.doc("audit_events/C1_00000001").set({companyId: "C1", seq: 1});
      await db.doc("audit_chains/C1").set({companyId: "C1", headSeq: 1});
      await db.doc("company_members/C1_ANA").set({companyId: "C1", uid: "ANA", role: "analyst", status: "active", expiresAtMs: null});
      await db.doc("company_members/C1_VER").set({companyId: "C1", uid: "VER", role: "verifier", status: "active", expiresAtMs: FUTURE});
      await db.doc("company_members/C1_OLD").set({companyId: "C1", uid: "OLD", role: "verifier", status: "active", expiresAtMs: PAST});
      await db.doc("company_members/C1_GONE").set({companyId: "C1", uid: "GONE", role: "viewer", status: "removed", expiresAtMs: null});
      await db.doc("company_invites/i1").set({companyId: "C1", email: "x@y.com", codeHash: "abc", status: "pending"});
    });
  });

  test("membro ativo lê o inventário da empresa; outra empresa não", async () => {
    await assertSucceeds(as("ANA").doc("emission_declarations/e1").get());
    await assertSucceeds(as("ANA").doc("audit_events/C1_00000001").get());
    await assertSucceeds(as("ANA").doc("audit_chains/C1").get());
    await assertSucceeds(as("VER").doc("emission_declarations/e1").get());
    await assertFails(as("C2").doc("emission_declarations/e1").get());
  });
  test("acesso vencido ou removido não lê", async () => {
    await assertFails(as("OLD").doc("emission_declarations/e1").get());
    await assertFails(as("GONE").doc("emission_declarations/e1").get());
  });
  test("ninguém grava direto, nem membro", async () => {
    await assertFails(as("ANA").doc("emission_declarations/e2").set({companyId: "C1", year: 2025}));
    await assertFails(as("ANA").doc("company_members/C1_ANA").update({role: "owner"}));
    await assertFails(as("C1").doc("company_members/C1_NEW").set({companyId: "C1", uid: "NEW", role: "analyst", status: "active"}));
  });
  test("pessoa lê o próprio vínculo e o dono lê a equipe; convites nunca", async () => {
    await assertSucceeds(as("ANA").doc("company_members/C1_ANA").get());
    await assertFails(as("ANA").doc("company_members/C1_VER").get());
    await assertSucceeds(as("C1").doc("company_members/C1_VER").get());
    await assertFails(as("C1").doc("company_invites/i1").get());
    await assertFails(as("ANA").doc("company_invites/i1").get());
  });
  test("perfis da empresa: só o servidor lê e grava", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("company_roles/C1_c_abcd2345").set({companyId: "C1", roleId: "c_abcd2345", permissions: ["read"]});
    });
    await assertFails(as("C1").doc("company_roles/C1_c_abcd2345").get());
    await assertFails(as("ANA").doc("company_roles/C1_c_abcd2345").get());
    await assertFails(as("C1").doc("company_roles/C1_c_novo0001").set({companyId: "C1", roleId: "c_novo0001", permissions: ["read", "team"]}));
  });
  test("vínculo removido não lê o inventário", async () => {
    await env.withSecurityRulesDisabled(async (ctx) => {
      await ctx.firestore().doc("company_members/C1_BYE").set({companyId: "C1", uid: "BYE", role: "viewer", status: "removed", expiresAtMs: null});
    });
    await assertFails(as("BYE").doc("emission_declarations/e1").get());
  });
});
