// scripts/fix_vehicle_categories.js
const admin = require('../scripts/node_modules/firebase-admin');
const serviceAccount = require('../scripts-service-account.json');
admin.initializeApp({ credential: admin.credential.cert(serviceAccount) });
const db = admin.firestore();

async function run() {
  const vehiclesSnap = await db.collection('vehicles').get();
  console.log(`Encontrados ${vehiclesSnap.size} veículos.\n`);

  const missing = [];
  for (const doc of vehiclesSnap.docs) {
    const data = doc.data();
    console.log(`- ${doc.id}: placa=${data.licensePlate || '?'} category=${data.category || 'AUSENTE'} modelId=${data.modelId || '-'}`);
    if (!data.category && data.modelId) {
      missing.push({ ref: doc.ref, modelId: data.modelId, plate: data.licensePlate });
    }
  }

  if (missing.length === 0) {
    console.log('\nNenhum veículo com category ausente e modelId presente. Nada a corrigir.');
    return;
  }

  console.log(`\n${missing.length} veículo(s) sem category — buscando categoria certa no modelo vinculado...`);
  const batch = db.batch();
  let fixedCount = 0;
  for (const item of missing) {
    const modelDoc = await db.collection('vehicle_models').doc(item.modelId).get();
    if (modelDoc.exists && modelDoc.data().category) {
      batch.update(item.ref, { category: modelDoc.data().category });
      console.log(`  Corrigindo ${item.plate}: category = ${modelDoc.data().category}`);
      fixedCount++;
    } else {
      console.log(`  Pulando ${item.plate}: modelo ${item.modelId} não encontrado ou sem category.`);
    }
  }
  if (fixedCount > 0) {
    await batch.commit();
    console.log(`\n${fixedCount} veículo(s) corrigido(s) com sucesso.`);
  }
}

run().catch((err) => {
  console.error('Erro:', err);
  process.exit(1);
});
