// scripts/find_porsche.js
// Descobre qual(is) conta(s) têm um Porsche cadastrado como veículo.
const admin = require("firebase-admin");

admin.initializeApp({projectId: "b2y-carbon-app"});
const db = admin.firestore();

const ADMIN_UID = "x1gp0Mb3w3QZSqVR5wT1OG4IwTc2";

async function main() {
  const modelsSnap = await db.collection("vehicle_models").get();
  const porscheModels = {};
  modelsSnap.forEach((doc) => {
    const d = doc.data();
    if (String(d.make || "").toLowerCase().includes("porsche")) {
      porscheModels[doc.id] = `${d.make} ${d.model} (${d.year})`;
    }
  });
  console.log(`Modelos Porsche no catálogo: ${Object.keys(porscheModels).length}`);

  const vehiclesSnap = await db.collection("vehicles").get();
  const found = [];
  vehiclesSnap.forEach((doc) => {
    const v = doc.data();
    if (porscheModels[v.modelId]) {
      found.push({
        vehicleId: doc.id,
        placa: v.licensePlate || doc.id,
        modelo: porscheModels[v.modelId],
        userId: v.userId,
        companyId: v.companyId || null,
      });
    }
  });
  console.log(`Veículos Porsche cadastrados: ${found.length}\n`);

  for (const item of found) {
    let email = "(não encontrado)";
    let nome = "(sem nome)";
    let tipo = "";
    let segmentos = "";
    try {
      const authUser = await admin.auth().getUser(item.userId);
      email = authUser.email || "(sem e-mail)";
    } catch (e) {
      email = "(conta não existe mais no Authentication)";
    }
    const userDoc = await db.collection("users").doc(item.userId).get();
    if (userDoc.exists) {
      const u = userDoc.data();
      nome = u.name || u.displayName || u.fullName || u.companyName || nome;
      tipo = u.accountType || "";
      segmentos = Array.isArray(u.segments) ? u.segments.join(", ") : "(nenhum ainda)";
    }
    console.log("----------------------------------------");
    console.log(`Placa:      ${item.placa}`);
    console.log(`Modelo:     ${item.modelo}`);
    console.log(`E-mail:     ${email}`);
    console.log(`Nome:       ${nome}`);
    console.log(`Tipo conta: ${tipo}`);
    console.log(`Segmentos:  ${segmentos}`);
    console.log(`UID:        ${item.userId}${item.userId === ADMIN_UID ? "   <-- É A SUA CONTA ADMIN" : ""}`);
    if (item.companyId) {
      console.log(`Empresa:    ${item.companyId} (veículo de frota)`);
    }
  }
  console.log("----------------------------------------");
}

main().catch((e) => {
  console.error("Erro:", e.message);
  process.exit(1);
});
