// functions/company_access.js
//
// Acesso por equipe a uma conta de empresa, com perfis (RBAC) definidos pela
// própria empresa. Empresa grande não tem "dono": tem diretoria, comitê de ESG,
// financeiro, auditoria interna e externa. Por isso o modelo separa três coisas:
//
//   cargo    texto livre ("Diretora de Sustentabilidade"): identifica, não dá permissão
//   perfil   conjunto de permissões, criado e nomeado pela empresa (ou um modelo pronto)
//   titular  a conta que contratou: sempre tem tudo e não pode ser removida
//
// Permissões: read, write, documents, validate, submit, team, roles.
// Modelos prontos: admin, approver, analyst, viewer, verifier. A empresa cria os seus.
//
// Regras de segurança do modelo:
//  - ninguém concede permissão que não tem (sem escalada de privilégio);
//  - ninguém altera o próprio acesso nem o de quem tem mais poder;
//  - perfil com prazo obrigatório (auditor externo) sempre expira;
//  - remover corta o acesso na hora; o histórico da pessoa fica na trilha.
//
// Convite: informa e-mail, cargo e perfil; recebe um código de uso único (mostrado
// uma vez; só o hash fica guardado). A pessoa entra com a própria conta, cujo
// e-mail precisa ser o do convite. Toda mudança de acesso vira evento na trilha.

"use strict";

const crypto = require("crypto");
const {onCall, HttpsError} = require("firebase-functions/v2/https");
const {createAuditLog} = require("./audit_log");

const PERMISSIONS = ["read", "write", "documents", "validate", "submit", "team", "roles"];
const PERMISSION_INFO = {
  read: {label: "Consultar", hint: "Ver inventário, documentos, dossiê e trilha de auditoria."},
  write: {label: "Lançar dados", hint: "Criar, editar, apagar e importar fontes de emissão."},
  documents: {label: "Documentos", hint: "Anexar e remover notas, faturas, MTR e laudos."},
  validate: {label: "Pré-validar", hint: "Rodar a pré-validação do inventário."},
  submit: {label: "Aprovar e enviar", hint: "Enviar o inventário para verificação independente."},
  team: {label: "Gerir pessoas", hint: "Convidar, trocar perfil, definir prazo e remover pessoas."},
  roles: {label: "Gerir perfis", hint: "Criar e editar perfis de acesso da empresa."},
};

const BUILTIN = {
  owner: {label: "Titular da conta", permissions: PERMISSIONS, expiryRequired: false, assignable: false},
  admin: {label: "Administrador", permissions: PERMISSIONS, expiryRequired: false, assignable: true,
    hint: "Tudo, inclusive pessoas e perfis. Para diretoria e TI."},
  approver: {label: "Aprovador", permissions: ["read", "validate", "submit"], expiryRequired: false, assignable: true,
    hint: "Revisa, valida e envia para verificação. Para diretoria e comitê de ESG."},
  analyst: {label: "Analista", permissions: ["read", "write", "documents", "validate"], expiryRequired: false, assignable: true,
    hint: "Lança, importa, anexa documentos e valida. Não envia."},
  viewer: {label: "Leitor", permissions: ["read"], expiryRequired: false, assignable: true,
    hint: "Só consulta. Para financeiro, jurídico e auditoria interna."},
  verifier: {label: "Verificador externo", permissions: ["read"], expiryRequired: true, assignable: true,
    hint: "Só consulta, por prazo definido. Para auditor ou verificador de fora."},
};

const MAX_CUSTOM_ROLES = 20;
const INVITE_TTL_DAYS = 7;
const DAY_MS = 86400000;
const CODE_ALPHABET = "ABCDEFGHJKLMNPQRSTUVWXYZ23456789";
const ID_ALPHABET = "abcdefghijkmnpqrstuvwxyz23456789";
const EMAIL_RE = /^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/;
const CUSTOM_ID_RE = /^c_[a-z0-9]{8}$/;

function cleanText(v, max) {
  return String(v === undefined || v === null ? "" : v).trim().slice(0, max);
}

function normalizeCode(raw) {
  return String(raw || "").toUpperCase().replace(/[^A-Z0-9]/g, "");
}

function hashCode(raw) {
  return crypto.createHash("sha256").update(normalizeCode(raw)).digest("hex");
}

function randomString(alphabet, n) {
  let s = "";
  for (let i = 0; i < n; i++) s += alphabet[crypto.randomInt(alphabet.length)];
  return s;
}

function makeCode() {
  const s = randomString(CODE_ALPHABET, 10);
  return `${s.slice(0, 5)}-${s.slice(5)}`;
}

function memberId(companyId, uid) {
  return `${companyId}_${uid}`;
}

function roleDocId(companyId, roleId) {
  return `${companyId}_${roleId}`;
}

function expiryFrom(nowMs, days) {
  return days === null ? null : nowMs + days * DAY_MS;
}

function isSubset(small, big) {
  return small.every((p) => big.includes(p));
}

function normalizePermissions(list) {
  const set = new Set(Array.isArray(list) ? list.filter((p) => PERMISSIONS.includes(p)) : []);
  set.add("read"); // todo perfil consulta; sem isso a pessoa não veria nada
  return PERMISSIONS.filter((p) => set.has(p));
}

function builtinRole(id) {
  const b = BUILTIN[id];
  return b ? {id, name: b.label, description: b.hint || "", permissions: [...b.permissions],
    expiryRequired: b.expiryRequired, builtin: true} : null;
}

function customRoleFrom(doc) {
  const r = doc.data();
  return {id: r.roleId, name: r.name, description: r.description || "", permissions: normalizePermissions(r.permissions),
    expiryRequired: r.expiryRequired === true, builtin: false};
}

// Permissões da pessoa: o que foi gravado no vínculo; vínculos antigos caem no modelo pelo id.
function permissionsOfMember(m) {
  if (Array.isArray(m.permissions)) return normalizePermissions(m.permissions);
  const b = BUILTIN[m.role];
  return b ? [...b.permissions] : ["read"];
}

// Resolve QUEM está agindo e em nome de qual empresa. O titular usa o próprio uid;
// quem é da equipe informa data.companyId e precisa ter a permissão pedida.
// need pode ser um texto ou uma lista (basta uma).
function createAccess(deps) {
  const {db} = deps;
  const now = deps.now || (() => Date.now());

  async function resolve(request, need) {
    if (!request || !request.auth || !request.auth.uid) {
      throw new HttpsError("unauthenticated", "Faça login para continuar.");
    }
    const uid = request.auth.uid;
    const requested = cleanText((request.data || {}).companyId, 128);
    if (!requested || requested === uid) {
      return {companyId: uid, role: "owner", actor: {uid, role: "owner"}, permissions: [...PERMISSIONS], isOwner: true};
    }
    const snap = await db.collection("company_members").doc(memberId(requested, uid)).get();
    if (!snap.exists || snap.data().status !== "active") {
      throw new HttpsError("permission-denied", "Você não tem acesso a esta empresa.");
    }
    const m = snap.data();
    if (m.expiresAtMs !== null && m.expiresAtMs !== undefined && m.expiresAtMs <= now()) {
      throw new HttpsError("permission-denied", "Seu acesso a esta empresa expirou.");
    }
    const permissions = permissionsOfMember(m);
    const needs = Array.isArray(need) ? need : [need];
    if (!needs.some((n) => permissions.includes(n))) {
      throw new HttpsError("permission-denied", "Seu perfil não permite esta ação.");
    }
    return {companyId: requested, role: m.role, actor: {uid, role: m.role}, permissions, isOwner: false};
  }

  return {resolve};
}

// Nomes de perfil e cargos para exibir a trilha. Lê só o que existe e nunca falha por falta de dado.
function createDirectory(deps) {
  const {db} = deps;

  async function roleLabels(companyId, roleIds) {
    const out = {};
    await Promise.all([...new Set(roleIds.filter(Boolean))].map(async (id) => {
      if (BUILTIN[id]) {
        out[id] = BUILTIN[id].label;
        return;
      }
      const snap = CUSTOM_ID_RE.test(id) ? await db.collection("company_roles").doc(roleDocId(companyId, id)).get() : null;
      out[id] = snap && snap.exists ? cleanText(snap.data().name, 60) : "Perfil removido";
    }));
    return out;
  }

  async function titles(companyId, uids) {
    const out = {};
    await Promise.all([...new Set(uids.filter(Boolean))].map(async (uid) => {
      const snap = await db.collection("company_members").doc(memberId(companyId, uid)).get();
      out[uid] = snap.exists ? cleanText(snap.data().title, 80) : "";
    }));
    return out;
  }

  return {roleLabels, titles};
}

function createTeamHandlers(deps) {
  const {db, FieldValue} = deps;
  const now = deps.now || (() => Date.now());
  const maxTeam = deps.maxTeam || 200;
  const access = createAccess({db, now});
  const audit = createAuditLog(deps);
  const directory = createDirectory({db});

  function parseDays(raw, roleDef) {
    if (raw === undefined || raw === null || raw === "") return roleDef.expiryRequired ? 30 : null;
    const n = Number(raw);
    if (!Number.isInteger(n) || n < 1 || n > 365) {
      throw new HttpsError("invalid-argument", "O prazo de acesso deve ser de 1 a 365 dias.");
    }
    return n;
  }

  async function getRole(companyId, roleId, {assignable = true} = {}) {
    const id = cleanText(roleId, 20);
    const b = builtinRole(id);
    if (b) {
      if (assignable && !BUILTIN[id].assignable) throw new HttpsError("invalid-argument", "Este perfil não pode ser atribuído.");
      return b;
    }
    if (!CUSTOM_ID_RE.test(id)) throw new HttpsError("invalid-argument", "Perfil inválido.");
    const snap = await db.collection("company_roles").doc(roleDocId(companyId, id)).get();
    if (!snap.exists) throw new HttpsError("invalid-argument", "Esse perfil não existe mais.");
    return customRoleFrom(snap);
  }

  function mustCover(actorPerms, perms) {
    if (!isSubset(perms, actorPerms)) {
      throw new HttpsError("permission-denied", "Você não pode conceder permissões que você mesmo não tem.");
    }
  }

  async function logEvent(companyId, actor, event) {
    await db.runTransaction(async (tx) => {
      const chainSnap = await tx.get(db.collection("audit_chains").doc(companyId));
      audit.appendEvents(tx, companyId, actor, audit.chainStateOf(chainSnap), [{year: null, ...event}]);
    });
  }

  async function countTeam(companyId) {
    const [members, invites] = await Promise.all([
      db.collection("company_members").where("companyId", "==", companyId).get(),
      db.collection("company_invites").where("companyId", "==", companyId).where("status", "==", "pending").get(),
    ]);
    const t = now();
    const liveInvites = invites.docs.filter((d) => d.data().expiresAtMs > t).length;
    return members.docs.filter((d) => d.data().status === "active").length + liveInvites;
  }

  // ----- pessoas -----------------------------------------------------------

  async function inviteCompanyMember(request) {
    const {companyId, actor, permissions: actorPerms} = await access.resolve(request, "team");
    const d = request.data || {};
    const email = cleanText(d.email, 200).toLowerCase();
    if (!EMAIL_RE.test(email)) throw new HttpsError("invalid-argument", "Informe um e-mail válido.");
    const roleDef = await getRole(companyId, d.role);
    mustCover(actorPerms, roleDef.permissions);
    const title = cleanText(d.title, 80);
    const accessDays = parseDays(d.accessDays, roleDef);
    if (roleDef.expiryRequired && accessDays === null) {
      throw new HttpsError("invalid-argument", "Este perfil precisa de prazo de acesso.");
    }
    const ownerSnap = await db.collection("users").doc(companyId).get();
    if (ownerSnap.exists && String(ownerSnap.data().email || "").toLowerCase() === email) {
      throw new HttpsError("invalid-argument", "Esse e-mail é o do titular da conta.");
    }
    if ((await countTeam(companyId)) >= maxTeam) {
      throw new HttpsError("resource-exhausted", `O limite é de ${maxTeam} pessoas na equipe, contando convites.`);
    }
    const pending = await db.collection("company_invites")
        .where("companyId", "==", companyId).where("email", "==", email).where("status", "==", "pending").get();
    const t = now();
    if (pending.docs.some((x) => x.data().expiresAtMs > t)) {
      throw new HttpsError("already-exists", "Já existe um convite pendente para este e-mail. Revogue-o para criar outro.");
    }

    const code = makeCode();
    const ref = db.collection("company_invites").doc();
    await ref.set({
      companyId, email, role: roleDef.id, title, accessDays, codeHash: hashCode(code), status: "pending",
      expiresAtMs: t + INVITE_TTL_DAYS * DAY_MS, createdBy: actor.uid, createdAt: FieldValue.serverTimestamp(),
    });
    await logEvent(companyId, actor, {
      type: "member_invited", refId: ref.id, summary: `Convite enviado (perfil ${roleDef.name})`,
      data: {inviteId: ref.id, role: roleDef.id, accessDays},
    });
    return {inviteId: ref.id, code, inviteExpiresAtMs: t + INVITE_TTL_DAYS * DAY_MS};
  }

  async function acceptCompanyInvite(request) {
    if (!request.auth || !request.auth.uid) throw new HttpsError("unauthenticated", "Faça login para continuar.");
    const uid = request.auth.uid;
    const code = normalizeCode((request.data || {}).code);
    if (code.length !== 10) throw new HttpsError("invalid-argument", "Código inválido.");
    const email = String((request.auth.token || {}).email || "").toLowerCase();
    if (!email) throw new HttpsError("failed-precondition", "Entre com uma conta que tenha e-mail para aceitar o convite.");

    const found = await db.collection("company_invites").where("codeHash", "==", hashCode(code)).limit(1).get();
    if (found.empty) throw new HttpsError("not-found", "Código inválido ou já usado.");
    const inviteRef = found.docs[0].ref;
    const userSnap = await db.collection("users").doc(uid).get();
    const name = cleanText(userSnap.exists ? userSnap.data().fullName : "", 120);

    return db.runTransaction(async (tx) => {
      const snap = await tx.get(inviteRef);
      const inv = snap.exists ? snap.data() : null;
      if (!inv || inv.status !== "pending") throw new HttpsError("not-found", "Código inválido ou já usado.");
      const t = now();
      if (inv.expiresAtMs <= t) throw new HttpsError("failed-precondition", "O convite expirou. Peça um novo a quem administra a conta.");
      if (inv.email !== email) {
        throw new HttpsError("permission-denied", "Este convite é para outro e-mail. Entre com a conta do e-mail convidado.");
      }
      if (inv.companyId === uid) throw new HttpsError("failed-precondition", "Você já é o titular desta conta.");

      // O perfil vale como está AGORA (pode ter sido editado ou apagado depois do convite).
      let roleDef = builtinRole(inv.role);
      if (!roleDef) {
        const roleSnap = await tx.get(db.collection("company_roles").doc(roleDocId(inv.companyId, inv.role)));
        if (!roleSnap.exists) throw new HttpsError("failed-precondition", "O perfil deste convite não existe mais. Peça um novo convite.");
        roleDef = customRoleFrom(roleSnap);
      }
      const chainSnap = await tx.get(db.collection("audit_chains").doc(inv.companyId));
      const days = inv.accessDays === undefined ? null : inv.accessDays;
      tx.update(inviteRef, {status: "accepted", acceptedBy: uid, acceptedAt: FieldValue.serverTimestamp()});
      tx.set(db.collection("company_members").doc(memberId(inv.companyId, uid)), {
        companyId: inv.companyId, uid, email, name, role: roleDef.id, title: inv.title || "",
        permissions: roleDef.permissions, status: "active", expiresAtMs: expiryFrom(t, days),
        invitedBy: inv.createdBy, joinedAt: FieldValue.serverTimestamp(),
      });
      audit.appendEvents(tx, inv.companyId, {uid, role: roleDef.id}, audit.chainStateOf(chainSnap), [{
        type: "member_joined", year: null, refId: uid, summary: `Pessoa entrou na equipe (perfil ${roleDef.name})`,
        data: {role: roleDef.id, accessDays: days},
      }]);
      return {companyId: inv.companyId, role: roleDef.id};
    });
  }

  async function listCompanyTeam(request) {
    const {companyId} = await access.resolve(request, ["team", "roles"]);
    const t = now();
    const [members, invites, customs, ownerSnap] = await Promise.all([
      db.collection("company_members").where("companyId", "==", companyId).get(),
      db.collection("company_invites").where("companyId", "==", companyId).where("status", "==", "pending").get(),
      db.collection("company_roles").where("companyId", "==", companyId).get(),
      db.collection("users").doc(companyId).get(),
    ]);
    const active = members.docs.map((d) => d.data()).filter((m) => m.status === "active");
    const liveInvites = invites.docs.map((d) => ({id: d.id, ...d.data()})).filter((i) => i.expiresAtMs > t);
    const customRoles = customs.docs.map(customRoleFrom);
    const names = {};
    customRoles.forEach((r) => {
      names[r.id] = r.name;
    });
    const nameOf = (id) => (BUILTIN[id] ? BUILTIN[id].label : (names[id] || "Perfil removido"));
    const usage = (id) => active.filter((m) => m.role === id).length + liveInvites.filter((i) => i.role === id).length;
    const owner = ownerSnap.exists ? ownerSnap.data() : {};

    return {
      owner: {uid: companyId, name: cleanText(owner.fullName || owner.tradeName, 120), email: cleanText(owner.email, 200)},
      members: active.map((m) => ({
        uid: m.uid, email: m.email, name: m.name || "", title: m.title || "", role: m.role, roleLabel: nameOf(m.role),
        permissions: permissionsOfMember(m),
        expiresAtMs: m.expiresAtMs === undefined ? null : m.expiresAtMs,
        expired: m.expiresAtMs !== null && m.expiresAtMs !== undefined && m.expiresAtMs <= t,
      })).sort((a, b) => a.email.localeCompare(b.email)),
      invites: liveInvites.map((i) => ({
        id: i.id, email: i.email, role: i.role, roleLabel: nameOf(i.role), title: i.title || "",
        accessDays: i.accessDays === undefined ? null : i.accessDays, expiresAtMs: i.expiresAtMs,
      })).sort((a, b) => a.email.localeCompare(b.email)),
      roles: [
        ...Object.keys(BUILTIN).filter((id) => BUILTIN[id].assignable).map((id) => ({...builtinRole(id), memberCount: usage(id)})),
        ...customRoles.map((r) => ({...r, memberCount: usage(r.id)})).sort((a, b) => a.name.localeCompare(b.name)),
      ],
      permissionCatalog: PERMISSIONS.map((id) => ({id, ...PERMISSION_INFO[id]})),
    };
  }

  async function updateCompanyMember(request) {
    const {companyId, actor, permissions: actorPerms} = await access.resolve(request, "team");
    const d = request.data || {};
    const uid = cleanText(d.uid, 128);
    if (uid === actor.uid) throw new HttpsError("permission-denied", "Você não pode alterar o próprio acesso.");
    const ref = db.collection("company_members").doc(memberId(companyId, uid));
    const before = await ref.get();
    if (!before.exists || before.data().status !== "active") throw new HttpsError("not-found", "Pessoa não encontrada na equipe.");
    const current = before.data();
    mustCover(actorPerms, permissionsOfMember(current)); // não mexe em quem tem mais poder
    const roleChanged = d.role !== undefined && cleanText(d.role, 20) !== current.role;
    const roleDef = await getRole(companyId, d.role !== undefined ? d.role : current.role);
    mustCover(actorPerms, roleDef.permissions);
    let expiresAtMs = current.expiresAtMs === undefined ? null : current.expiresAtMs;
    if (d.accessDays !== undefined || roleChanged) {
      const days = parseDays(d.accessDays, roleDef);
      expiresAtMs = expiryFrom(now(), days);
    }
    if (roleDef.expiryRequired && expiresAtMs === null) {
      throw new HttpsError("invalid-argument", "Este perfil precisa de prazo de acesso.");
    }
    const patch = {role: roleDef.id, permissions: roleDef.permissions, expiresAtMs};
    if (d.title !== undefined) patch.title = cleanText(d.title, 80);

    await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists || snap.data().status !== "active") throw new HttpsError("not-found", "Pessoa não encontrada na equipe.");
      const chainSnap = await tx.get(db.collection("audit_chains").doc(companyId));
      tx.update(ref, patch);
      audit.appendEvents(tx, companyId, actor, audit.chainStateOf(chainSnap), [{
        type: "member_role_changed", year: null, refId: uid,
        summary: roleChanged ? `Perfil alterado para ${roleDef.name}` : "Acesso da pessoa atualizado",
        data: {memberUid: uid, role: roleDef.id, accessDays: expiresAtMs === null ? null : Math.max(1, Math.round((expiresAtMs - now()) / DAY_MS))},
      }]);
    });
    return {ok: true};
  }

  async function removeCompanyMember(request) {
    const {companyId, actor, permissions: actorPerms} = await access.resolve(request, "team");
    const uid = cleanText((request.data || {}).uid, 128);
    if (uid === actor.uid) throw new HttpsError("permission-denied", "Você não pode remover o próprio acesso.");
    const ref = db.collection("company_members").doc(memberId(companyId, uid));
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists || snap.data().status !== "active") throw new HttpsError("not-found", "Pessoa não encontrada na equipe.");
      mustCover(actorPerms, permissionsOfMember(snap.data()));
      const chainSnap = await tx.get(db.collection("audit_chains").doc(companyId));
      // Mantém o vínculo (perfil e cargo) para a trilha continuar legível; some e-mail e nome.
      tx.update(ref, {status: "removed", removedAt: FieldValue.serverTimestamp(), removedBy: actor.uid, email: "", name: ""});
      audit.appendEvents(tx, companyId, actor, audit.chainStateOf(chainSnap), [{
        type: "member_removed", year: null, refId: uid, summary: "Pessoa removida da equipe",
        data: {memberUid: uid, role: snap.data().role},
      }]);
    });
    return {ok: true};
  }

  async function revokeCompanyInvite(request) {
    const {companyId, actor} = await access.resolve(request, "team");
    const id = cleanText((request.data || {}).inviteId, 128);
    const ref = db.collection("company_invites").doc(id || "_");
    await db.runTransaction(async (tx) => {
      const snap = await tx.get(ref);
      if (!snap.exists || snap.data().companyId !== companyId || snap.data().status !== "pending") {
        throw new HttpsError("not-found", "Convite não encontrado.");
      }
      const chainSnap = await tx.get(db.collection("audit_chains").doc(companyId));
      tx.update(ref, {status: "revoked", revokedAt: FieldValue.serverTimestamp()});
      audit.appendEvents(tx, companyId, actor, audit.chainStateOf(chainSnap), [{
        type: "invite_revoked", year: null, refId: id, summary: "Convite revogado", data: {inviteId: id},
      }]);
    });
    return {ok: true};
  }

  // ----- perfis (RBAC da empresa) -------------------------------------------

  function parseRoleInput(d) {
    const name = cleanText(d.name, 40);
    if (name.length < 2) throw new HttpsError("invalid-argument", "Dê um nome ao perfil (2 a 40 letras).");
    const asked = Array.isArray(d.permissions) ? d.permissions : [];
    if (asked.some((p) => !PERMISSIONS.includes(p))) throw new HttpsError("invalid-argument", "Permissão desconhecida.");
    return {
      name,
      description: cleanText(d.description, 200),
      permissions: normalizePermissions(asked),
      expiryRequired: d.expiryRequired === true,
    };
  }

  async function assertNameFree(companyId, name, exceptRoleId) {
    const lower = name.toLowerCase();
    if (Object.values(BUILTIN).some((b) => b.label.toLowerCase() === lower)) {
      throw new HttpsError("already-exists", "Já existe um modelo com esse nome. Escolha outro.");
    }
    const all = await db.collection("company_roles").where("companyId", "==", companyId).get();
    if (all.docs.some((x) => x.data().roleId !== exceptRoleId && String(x.data().name).toLowerCase() === lower)) {
      throw new HttpsError("already-exists", "Já existe um perfil com esse nome.");
    }
    return all.docs.length;
  }

  async function createCompanyRole(request) {
    const {companyId, actor, permissions: actorPerms} = await access.resolve(request, "roles");
    const input = parseRoleInput(request.data || {});
    mustCover(actorPerms, input.permissions);
    const total = await assertNameFree(companyId, input.name, "");
    if (total >= MAX_CUSTOM_ROLES) {
      throw new HttpsError("resource-exhausted", `O limite é de ${MAX_CUSTOM_ROLES} perfis próprios.`);
    }
    const roleId = `c_${randomString(ID_ALPHABET, 8)}`;
    await db.collection("company_roles").doc(roleDocId(companyId, roleId)).set({
      companyId, roleId, ...input, createdBy: actor.uid, createdAt: FieldValue.serverTimestamp(),
    });
    await logEvent(companyId, actor, {
      type: "role_created", refId: roleId, summary: `Perfil criado: ${input.name}`,
      data: {roleId, name: input.name, permissions: input.permissions, expiryRequired: input.expiryRequired},
    });
    return {roleId};
  }

  async function updateCompanyRole(request) {
    const {companyId, actor, permissions: actorPerms} = await access.resolve(request, "roles");
    const d = request.data || {};
    const roleId = cleanText(d.roleId, 20);
    if (!CUSTOM_ID_RE.test(roleId)) throw new HttpsError("invalid-argument", "Só perfis criados pela empresa podem ser editados.");
    const ref = db.collection("company_roles").doc(roleDocId(companyId, roleId));
    const snap = await ref.get();
    if (!snap.exists) throw new HttpsError("not-found", "Perfil não encontrado.");
    const input = parseRoleInput(d);
    const old = customRoleFrom(snap);
    mustCover(actorPerms, [...old.permissions, ...input.permissions]);
    await assertNameFree(companyId, input.name, roleId);

    const holders = (await db.collection("company_members")
        .where("companyId", "==", companyId).where("role", "==", roleId).get()).docs.filter((x) => x.data().status === "active");
    if (input.expiryRequired && holders.some((x) => x.data().expiresAtMs === null || x.data().expiresAtMs === undefined)) {
      throw new HttpsError("failed-precondition", "Há pessoas com este perfil sem prazo de acesso. Defina o prazo delas antes.");
    }

    await db.runTransaction(async (tx) => {
      const chainSnap = await tx.get(db.collection("audit_chains").doc(companyId));
      tx.update(ref, {...input, updatedBy: actor.uid, updatedAt: FieldValue.serverTimestamp()});
      holders.forEach((h) => tx.update(h.ref, {permissions: input.permissions}));
      audit.appendEvents(tx, companyId, actor, audit.chainStateOf(chainSnap), [{
        type: "role_updated", year: null, refId: roleId, summary: `Perfil alterado: ${input.name}`,
        data: {roleId, name: input.name, permissions: input.permissions, expiryRequired: input.expiryRequired, affected: holders.length},
      }]);
    });
    return {ok: true, affected: holders.length};
  }

  async function deleteCompanyRole(request) {
    const {companyId, actor, permissions: actorPerms} = await access.resolve(request, "roles");
    const roleId = cleanText((request.data || {}).roleId, 20);
    if (!CUSTOM_ID_RE.test(roleId)) throw new HttpsError("invalid-argument", "Só perfis criados pela empresa podem ser apagados.");
    const ref = db.collection("company_roles").doc(roleDocId(companyId, roleId));
    const snap = await ref.get();
    if (!snap.exists) throw new HttpsError("not-found", "Perfil não encontrado.");
    mustCover(actorPerms, customRoleFrom(snap).permissions);
    const [members, invites] = await Promise.all([
      db.collection("company_members").where("companyId", "==", companyId).where("role", "==", roleId).get(),
      db.collection("company_invites").where("companyId", "==", companyId).where("role", "==", roleId).where("status", "==", "pending").get(),
    ]);
    const inUse = members.docs.filter((x) => x.data().status === "active").length +
      invites.docs.filter((x) => x.data().expiresAtMs > now()).length;
    if (inUse > 0) {
      throw new HttpsError("failed-precondition", `Troque o perfil de ${inUse} pessoa(s) ou convite(s) antes de apagar.`);
    }
    await db.runTransaction(async (tx) => {
      const chainSnap = await tx.get(db.collection("audit_chains").doc(companyId));
      tx.delete(ref);
      audit.appendEvents(tx, companyId, actor, audit.chainStateOf(chainSnap), [{
        type: "role_deleted", year: null, refId: roleId, summary: `Perfil apagado: ${snap.data().name}`,
        data: {roleId, name: snap.data().name},
      }]);
    });
    return {ok: true};
  }

  // Empresas em que a pessoa pode trabalhar: a própria conta e as da equipe.
  async function getMyCompanyAccess(request) {
    if (!request.auth || !request.auth.uid) throw new HttpsError("unauthenticated", "Faça login para continuar.");
    const uid = request.auth.uid;
    const t = now();
    const mine = await db.collection("company_members").where("uid", "==", uid).get();
    const memberships = [];
    for (const doc of mine.docs) {
      const m = doc.data();
      if (m.status !== "active") continue;
      if (m.expiresAtMs !== null && m.expiresAtMs !== undefined && m.expiresAtMs <= t) continue;
      const co = await db.collection("users").doc(m.companyId).get();
      const c = co.exists ? co.data() : {};
      const labels = await directory.roleLabels(m.companyId, [m.role]);
      memberships.push({
        companyId: m.companyId, role: m.role, roleLabel: labels[m.role], title: m.title || "",
        permissions: permissionsOfMember(m),
        companyName: c.tradeName || c.fullName || c.companyName || "Empresa",
        expiresAtMs: m.expiresAtMs === undefined ? null : m.expiresAtMs,
      });
    }
    memberships.sort((a, b) => a.companyName.localeCompare(b.companyName));
    return {
      own: {companyId: uid, role: "owner", roleLabel: BUILTIN.owner.label, permissions: [...PERMISSIONS]},
      memberships,
    };
  }

  return {
    inviteCompanyMember, acceptCompanyInvite, listCompanyTeam, updateCompanyMember,
    removeCompanyMember, revokeCompanyInvite, getMyCompanyAccess,
    createCompanyRole, updateCompanyRole, deleteCompanyRole,
  };
}

function createAccessFunctions(deps) {
  const h = createTeamHandlers(deps);
  const opts = {region: "southamerica-east1", memory: "256MiB"};
  const out = {};
  Object.keys(h).forEach((name) => {
    out[name] = onCall(opts, (req) => h[name](req));
  });
  return out;
}

module.exports = {
  createAccess, createDirectory, createTeamHandlers, createAccessFunctions,
  PERMISSIONS, PERMISSION_INFO, BUILTIN, hashCode, normalizeCode,
};
