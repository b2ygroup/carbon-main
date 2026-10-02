const admin = require('../scripts/node_modules/firebase-admin');
const serviceAccount = require('../scripts-service-account.json');

admin.initializeApp({ credential: admin.credential.cert(serviceAccount) });
const db = admin.firestore();

const categoryByName = {
  'Plantio de 1 Muda Nativa': 'plantio',
  'Kit Sementes Nativas': 'plantio',
  'Compensação de 10kg de CO2': 'compensacao_co2',
  'Compensação de 50kg de CO2': 'compensacao_co2',
  'Adoção de 1m² de Área Preservada': 'preservacao',
  'Certificado Digital de Compensação': 'outro',
};

async function run() {
  const snapshot = await db.collection('products').get();
  const batch = db.batch();
  let count = 0;

  for (const doc of snapshot.docs) {
    const name = doc.data().name;
    const category = categoryByName[name];
    if (category) {
      batch.update(doc.ref, { category });
      console.log(`${name} -> ${category}`);
      count++;
    } else {
      console.log(`(sem categoria conhecida, pulei): ${name}`);
    }
  }

  await batch.commit();
  console.log(`Concluído: ${count} produtos atualizados.`);
}

run().catch((err) => {
  console.error('Erro:', err);
  process.exit(1);
});