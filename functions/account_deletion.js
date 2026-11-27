// functions/account_deletion.js
//
// Exclusão de conta pelo próprio usuário (exigência da Google Play, da App Store e da LGPD).
//  - Só o dono da conta pede, e precisa ter feito login nos últimos 5 minutos (o app pede a senha de novo).
//  - Apaga os dados pessoais e o conteúdo do usuário: perfil, viagens, projetos de carbono, áreas, veículos,
//    arquivos enviados e o login.
//  - O que a lei manda guardar (compras, PIX, aposentadoria de créditos, ordens de compensação) NÃO é apagado:
//    perde o vínculo com a pessoa (id vira "deleted") e os campos de identificação saem.
//  - Bloqueia enquanto houver saldo na carteira, motoristas ativos ou equipe ativa na empresa:
//    apagar nessas condições faria o usuário perder valor ou deixaria terceiros sem acesso.
//  - Pode ser repetida: se cair no meio, o usuário tenta de novo e termina o que faltou.

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const crypto = require("crypto");

const OPTS = {region: "southamerica-east1", memory: "512MiB", timeoutSeconds: 300};
const BUCKET = "b2y-carbon-app.firebasestorage.app";
const REAUTH_WINDOW_MS = 5 * 60 * 1000;
const CONFIRM_WORD = "EXCLUIR";
const BATCH = 200;
const MAX_ROUNDS = 100;

// Coleção -> campo que aponta para o usuário. Tudo isto é apagado (com subcoleções).
const DELETE_BY = [
  ["trips", "userId"],
  ["trips", "companyId"],
  ["idle_sessions", "userId"],
  ["idle_sessions", "companyId"],
  ["verification_logs", "userId"],
  ["recycling_registrations", "userId"],
  ["forest_areas", "userId"],
  ["forest_areas", "companyId"],
  ["carbon_projects", "ownerId"],
  ["vehicles", "userId"],
  ["vehicles", "companyId"],
  ["deforestation_records", "companyId"],
  ["emission_declarations", "companyId"],
  ["audit_documents", "companyId"],
  ["audit_events", "companyId"],
  ["inventory_cycles", "companyId"],
  ["incentive_requests", "companyId"],
  ["fleet_audit", "companyId"],
  ["company_members", "uid"],
  ["company_members", "companyId"],
];

// Documentos com id igual ao uid. Apagados (com subcoleções).
const DELETE_DOCS = ["users", "wallets", "active_trips", "audit_chains"];

// Registros que precisam ser guardados: ficam, sem a pessoa. Coleção -> campos de vínculo.
const ANONYMIZE_BY = [
  ["purchases", "userId"],
  ["pix_purchase_requests", "userId"],
  ["carbon_offsets", "userId"],
  ["carbon_offsets", "companyId"],
  ["certified_offset_orders", "companyId"],
  ["corporate_bulk_purchases", "companyId"],
  ["pending_p2p_purchases", "buyerId"],
  ["pending_p2p_purchases", "sellerId"],
  ["retirement_certificates", "userId"],
  ["retirement_certificates", "companyId"],
];

// Campos de identificação que saem dos registros guardados.
const PII_KEYS = [
  "email", "userEmail", "buyerEmail", "contactEmail", "fullName", "userName", "name", "displayName",
  "buyerName", "sellerName", "contactName", "phone", "phoneNumber", "contactPhone", "cpf", "cnpj",
  "document", "address", "photoUrl", "photoURL", "companyName", "razaoSocial", "legalName",
];

// Pastas do Storage por usuário (ou empresa).
const STORAGE_PREFIXES = [
  "trip_verification_images", "carbon_project_docs", "profile_photos", "emission_evidence",
  "recycling_documents", "forest_area_documents", "forest_area_update_photos", "audit_docs",
];

function createAccountDeletionHandlers(deps) {
  const {db, FieldValue} = deps;
  const nowMs = deps.now || (() => Date.now());
  const authOf = deps.auth || (() => require("firebase-admin").auth());
  const bucketOf = deps.bucket || (() => require("firebase-admin").storage().bucket(BUCKET));
  const logger = deps.logger || console;

  async function firstMatch(collection, field, value) {
    const snap = await db.collection(collection).where(field, "==", value).limit(1).get();
    return snap.empty ? null : snap.docs[0];
  }

  async function checkBlockers(uid) {
    const wallet = await db.collection("wallets").doc(uid).get();
    if (wallet.exists) {
      const w = wallet.data() || {};
      if (Number(w.balance || 0) > 0 || Number(w.locked_balance || 0) > 0) {
        throw new HttpsError("failed-precondition",
            "Você ainda tem saldo na carteira. Use ou venda as moedas antes de excluir a conta, " +
            "ou fale com o suporte para encerrar com o saldo.");
      }
    }
    const drivers = await db.collection("users").where("companyId", "==", uid).limit(5).get();
    if (drivers.docs.some((d) => d.id !== uid && (d.data() || {}).driverActive !== false)) {
      throw new HttpsError("failed-precondition",
          "Sua empresa ainda tem motoristas ativos. Remova os motoristas antes de excluir a conta.");
    }
    const team = await db.collection("company_members").where("companyId", "==", uid).limit(10).get();
    if (team.docs.some((d) => {
      const m = d.data() || {};
      return m.uid !== uid && m.status === "active";
    })) {
      throw new HttpsError("failed-precondition",
          "Sua empresa ainda tem pessoas na equipe com acesso. Remova o acesso delas antes de excluir a conta.");
    }
    const open = await firstMatch("pending_p2p_purchases", "sellerId", uid) ||
      await firstMatch("pending_p2p_purchases", "buyerId", uid);
    if (open && ["pending", "awaiting_payment", "paid", "open"].includes((open.data() || {}).status)) {
      throw new HttpsError("failed-precondition",
          "Há uma compra ou venda entre usuários em andamento. Conclua ou cancele antes de excluir a conta.");
    }
  }

  async function removeDoc(ref) {
    if (typeof db.recursiveDelete === "function") return db.recursiveDelete(ref);
    return ref.delete();
  }

  // Apaga todos os documentos de collection com field == uid. Devolve quantos.
  async function wipe(collection, field, uid) {
    let total = 0;
    for (let i = 0; i < MAX_ROUNDS; i++) {
      const snap = await db.collection(collection).where(field, "==", uid).limit(BATCH).get();
      if (snap.empty) break;
      for (const d of snap.docs) {
        await removeDoc(d.ref);
        total++;
      }
      if (snap.docs.length < BATCH) break;
    }
    return total;
  }

  // Tira a pessoa do registro e mantém o resto. Depois do patch o campo deixa de casar com o uid.
  async function anonymize(collection, field, uid) {
    let total = 0;
    for (let i = 0; i < MAX_ROUNDS; i++) {
      const snap = await db.collection(collection).where(field, "==", uid).limit(BATCH).get();
      if (snap.empty) break;
      for (const d of snap.docs) {
        const data = d.data() || {};
        const patch = {[field]: "deleted", accountDeleted: true, accountDeletedAtMs: nowMs()};
        PII_KEYS.forEach((k) => {
          if (Object.prototype.hasOwnProperty.call(data, k)) patch[k] = FieldValue.delete();
        });
        await d.ref.set(patch, {merge: true});
        total++;
      }
      if (snap.docs.length < BATCH) break;
    }
    return total;
  }

  async function wipeStorage(uid) {
    const bucket = bucketOf();
    for (const folder of STORAGE_PREFIXES) {
      await bucket.deleteFiles({prefix: `${folder}/${uid}/`, force: true});
    }
  }

  async function deleteMyAccount(request) {
    const uid = request.auth && request.auth.uid;
    if (!uid) throw new HttpsError("unauthenticated", "Faça login para continuar.");
    const token = request.auth.token || {};
    if (token.admin === true) {
      throw new HttpsError("failed-precondition",
          "Contas administrativas não podem ser excluídas pelo app. Fale com o suporte.");
    }
    const data = request.data || {};
    if (String(data.confirm || "").trim().toUpperCase() !== CONFIRM_WORD) {
      throw new HttpsError("invalid-argument", `Digite ${CONFIRM_WORD} para confirmar.`);
    }
    const authTimeMs = Number(token.auth_time || 0) * 1000;
    if (!authTimeMs || nowMs() - authTimeMs > REAUTH_WINDOW_MS) {
      throw new HttpsError("failed-precondition",
          "Por segurança, confirme sua senha de novo e tente outra vez.", {reason: "reauth-required"});
    }

    await checkBlockers(uid);

    const counts = {deleted: 0, anonymized: 0};
    try {
      for (const [col, field] of ANONYMIZE_BY) counts.anonymized += await anonymize(col, field, uid);
      for (const [col, field] of DELETE_BY) counts.deleted += await wipe(col, field, uid);
      await wipeStorage(uid);
      for (const col of DELETE_DOCS) {
        const ref = db.collection(col).doc(uid);
        const snap = await ref.get();
        if (snap.exists) {
          await removeDoc(ref);
          counts.deleted++;
        }
      }
      try {
        await authOf().deleteUser(uid);
      } catch (e) {
        if (!e || e.code !== "auth/user-not-found") throw e;
      }
    } catch (e) {
      if (e instanceof HttpsError) throw e;
      logger.error(`deleteMyAccount: falha parcial (${crypto.createHash("sha256").update(uid).digest("hex").slice(0, 12)}): ${e && e.message}`);
      throw new HttpsError("internal", "Não conseguimos terminar a exclusão agora. Tente de novo em instantes; o que já foi apagado continua apagado.");
    }

    // Prova de que o pedido foi atendido, sem dado pessoal: só um carimbo do identificador.
    try {
      await db.collection("account_deletions").add({
        ref: crypto.createHash("sha256").update(uid).digest("hex").slice(0, 16),
        atMs: nowMs(),
        deleted: counts.deleted,
        anonymized: counts.anonymized,
      });
    } catch (e) {
      logger.warn(`deleteMyAccount: carimbo não gravado: ${e && e.message}`);
    }
    return {ok: true, deleted: counts.deleted, anonymized: counts.anonymized};
  }

  return {deleteMyAccount};
}

function createAccountDeletionFunctions(deps) {
  const h = createAccountDeletionHandlers(deps);
  return {deleteMyAccount: onCall(OPTS, (req) => h.deleteMyAccount(req))};
}

module.exports = {
  createAccountDeletionHandlers, createAccountDeletionFunctions,
  DELETE_BY, DELETE_DOCS, ANONYMIZE_BY, PII_KEYS, STORAGE_PREFIXES, CONFIRM_WORD,
};
