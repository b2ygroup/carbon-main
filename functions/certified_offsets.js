// functions/certified_offsets.js
//
// Compensação com crédito de carbono CERTIFICADO (ex.: Verra, Gold Standard).
// Fluxo: a empresa pede cotação -> a B2Y cota com base no fornecedor -> a empresa
// aceita -> pagamento confirmado pela B2Y -> a B2Y registra a aposentadoria
// (registro, números de série, links) e o certificado aparece para a empresa.
// Nada é cobrado antes do aceite. A B2Y Carbon não é certificadora: o crédito
// vem de projeto certificado por terceiro e é aposentado em registro externo.

const {onCall, HttpsError} = require("firebase-functions/v2/https");
const admin = require("firebase-admin");

if (!admin.apps.length) {
  admin.initializeApp();
}
const db = admin.firestore();
const FieldValue = admin.firestore.FieldValue;
const Timestamp = admin.firestore.Timestamp;

const OPTS = {region: "southamerica-east1", memory: "256MiB"};
const STANDARDS = ["", "Verra (VCS)", "Gold Standard", "Outro"];

function text(v, max) {
  return String(v === undefined || v === null ? "" : v).trim().slice(0, max);
}

function isHttps(url) {
  return /^https:\/\/[^\s]+$/.test(url);
}

async function requireAdmin(request) {
  if (!request.auth) throw new HttpsError("unauthenticated", "Login necessário.");
  const snap = await db.collection("users").doc(request.auth.uid).get();
  if (!snap.exists || snap.data().isAdmin !== true) {
    throw new HttpsError("permission-denied", "Apenas administradores.");
  }
  return request.auth.uid;
}

exports.requestCertifiedOffset = onCall(OPTS, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Faça login para continuar.");
  const uid = request.auth.uid;
  const d = request.data || {};
  const action = text(d.action, 20) || "create";

  if (action === "create") {
    const tonnes = Number(d.tonnes);
    if (!Number.isFinite(tonnes) || tonnes < 1 || tonnes > 1000000) {
      throw new HttpsError("invalid-argument", "Informe uma quantidade entre 1 e 1.000.000 tCO2e.");
    }
    const standard = text(d.preferredStandard, 40);
    if (!STANDARDS.includes(standard)) {
      throw new HttpsError("invalid-argument", "Padrão de certificação inválido.");
    }
    const userSnap = await db.collection("users").doc(uid).get();
    const u = userSnap.exists ? userSnap.data() : {};
    const phone = String(u.phone || "").replace(/\D/g, "");
    const addr = u.address || {};
    if (phone.length < 10 || !addr.street || !addr.city || !addr.state) {
      throw new HttpsError("failed-precondition",
          "Complete telefone e endereço no seu perfil antes de pedir uma cotação.");
    }
    const ref = db.collection("certified_offset_orders").doc();
    await ref.set({
      companyId: uid,
      tonnes: Math.round(tonnes * 1000) / 1000,
      preferredStandard: standard,
      purpose: text(d.purpose, 300),
      notes: text(d.notes, 1000),
      status: "requested",
      contact: {
        name: u.fullName || u.companyName || "",
        tradeName: u.tradeName || "",
        document: u.cnpj || u.cpf || "",
        email: u.email || request.auth.token.email || "",
        phone,
        contactName: u.contactName || "",
        contactRole: u.contactRole || "",
        city: addr.city || "",
        state: addr.state || "",
      },
      createdAt: FieldValue.serverTimestamp(),
      updatedAt: FieldValue.serverTimestamp(),
    });
    return {id: ref.id};
  }

  const orderId = text(d.orderId, 80);
  if (!orderId) throw new HttpsError("invalid-argument", "Pedido não informado.");
  const ref = db.collection("certified_offset_orders").doc(orderId);

  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists || snap.data().companyId !== uid) {
      throw new HttpsError("not-found", "Pedido não encontrado.");
    }
    const o = snap.data();
    if (action === "accept" || action === "decline") {
      if (o.status !== "quoted") {
        throw new HttpsError("failed-precondition", "Este pedido não tem cotação aberta.");
      }
      if (action === "accept") {
        const until = o.quote && o.quote.validUntil;
        if (until && until.toMillis() < Date.now()) {
          throw new HttpsError("failed-precondition", "A cotação venceu. Peça uma nova.");
        }
      }
      tx.update(ref, {
        status: action === "accept" ? "accepted" : "declined",
        respondedAt: FieldValue.serverTimestamp(),
        updatedAt: FieldValue.serverTimestamp(),
      });
      return {status: action === "accept" ? "accepted" : "declined"};
    }
    if (action === "cancel") {
      if (!["requested", "quoted", "accepted"].includes(o.status)) {
        throw new HttpsError("failed-precondition", "Este pedido não pode mais ser cancelado.");
      }
      tx.update(ref, {status: "cancelled", updatedAt: FieldValue.serverTimestamp()});
      return {status: "cancelled"};
    }
    throw new HttpsError("invalid-argument", "Ação inválida.");
  });
});

exports.adminManageCertifiedOffset = onCall(OPTS, async (request) => {
  const adminUid = await requireAdmin(request);
  const d = request.data || {};
  const orderId = text(d.orderId, 80);
  const action = text(d.action, 20);
  if (!orderId) throw new HttpsError("invalid-argument", "Pedido não informado.");
  const ref = db.collection("certified_offset_orders").doc(orderId);

  return db.runTransaction(async (tx) => {
    const snap = await tx.get(ref);
    if (!snap.exists) throw new HttpsError("not-found", "Pedido não encontrado.");
    const o = snap.data();
    const base = {updatedAt: FieldValue.serverTimestamp(), lastActionBy: adminUid};

    if (action === "quote") {
      if (!["requested", "quoted"].includes(o.status)) {
        throw new HttpsError("failed-precondition", "O pedido não está aguardando cotação.");
      }
      const price = Number(d.pricePerTonneBRL);
      if (!Number.isFinite(price) || price <= 0 || price > 100000) {
        throw new HttpsError("invalid-argument", "Preço por tonelada inválido.");
      }
      const project = text(d.project, 200);
      const standard = text(d.standard, 80);
      if (!project || !standard) {
        throw new HttpsError("invalid-argument", "Informe o projeto e o padrão de certificação.");
      }
      const validDays = Math.min(Math.max(Number(d.validDays) || 7, 1), 60);
      const total = Math.round(price * o.tonnes * 100) / 100;
      tx.update(ref, {
        ...base,
        status: "quoted",
        quote: {
          pricePerTonneBRL: price,
          totalBRL: total,
          project,
          standard,
          supplier: text(d.supplier, 120),
          vintage: text(d.vintage, 20),
          notes: text(d.notes, 500),
          validUntil: Timestamp.fromMillis(Date.now() + validDays * 86400000),
          quotedAt: FieldValue.serverTimestamp(),
        },
      });
      return {status: "quoted", totalBRL: total};
    }

    if (action === "mark_paid") {
      if (o.status !== "accepted") {
        throw new HttpsError("failed-precondition", "A cotação ainda não foi aceita.");
      }
      tx.update(ref, {
        ...base,
        status: "paid",
        paidAt: FieldValue.serverTimestamp(),
        paymentNote: text(d.paymentNote, 300),
      });
      return {status: "paid"};
    }

    if (action === "retire") {
      if (o.status !== "paid") {
        throw new HttpsError("failed-precondition", "O pagamento ainda não foi confirmado.");
      }
      const registry = text(d.registry, 120);
      const serials = text(d.serials, 2000);
      const retirementUrl = text(d.retirementUrl, 500);
      const certificateUrl = text(d.certificateUrl, 500);
      if (!registry || !serials) {
        throw new HttpsError("invalid-argument", "Informe o registro e os números de série aposentados.");
      }
      if (retirementUrl && !isHttps(retirementUrl)) {
        throw new HttpsError("invalid-argument", "O link do registro deve começar com https://");
      }
      if (certificateUrl && !isHttps(certificateUrl)) {
        throw new HttpsError("invalid-argument", "O link do certificado deve começar com https://");
      }
      const quantity = Number(d.quantity) > 0 ? Number(d.quantity) : o.tonnes;
      tx.update(ref, {
        ...base,
        status: "retired",
        retirement: {
          registry,
          serials,
          retirementUrl,
          certificateUrl,
          quantity,
          beneficiary: text(d.beneficiary, 200) || (o.contact && o.contact.name) || "",
          retiredAt: FieldValue.serverTimestamp(),
        },
      });
      return {status: "retired"};
    }

    if (action === "cancel") {
      if (o.status === "retired") {
        throw new HttpsError("failed-precondition", "Pedido já aposentado não pode ser cancelado.");
      }
      tx.update(ref, {...base, status: "cancelled", cancelReason: text(d.reason, 300)});
      return {status: "cancelled"};
    }

    throw new HttpsError("invalid-argument", "Ação inválida.");
  });
});
