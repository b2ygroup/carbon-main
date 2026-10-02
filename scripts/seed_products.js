const admin = require('../scripts/node_modules/firebase-admin');

const serviceAccount = require('../scripts-service-account.json');

admin.initializeApp({
  credential: admin.credential.cert(serviceAccount),
});

const db = admin.firestore();

const PLACEHOLDER_IMAGE = 'https://placehold.co/400x300/1a3d33/00e6a8?text=B2Y+Carbon';

const products = [
  {
    name: 'Plantio de 1 Muda Nativa',
    description: 'Financia o plantio de uma muda de espécie nativa em área de recomposição florestal.',
    priceCoins: 50,
  },
  {
    name: 'Compensação de 10kg de CO2',
    description: 'Compensa 10kg de CO2 emitido através de projetos de captura de carbono.',
    priceCoins: 30,
  },
  {
    name: 'Compensação de 50kg de CO2',
    description: 'Compensa 50kg de CO2 emitido através de projetos de captura de carbono.',
    priceCoins: 140,
  },
  {
    name: 'Adoção de 1m² de Área Preservada',
    description: 'Contribui para a manutenção de 1 metro quadrado de área de preservação ambiental.',
    priceCoins: 80,
  },
  {
    name: 'Kit Sementes Nativas',
    description: 'Kit com sementes de espécies nativas para plantio próprio.',
    priceCoins: 20,
  },
  {
    name: 'Certificado Digital de Compensação',
    description: 'Certificado digital comprovando sua contribuição para compensação de carbono na plataforma.',
    priceCoins: 10,
  },
];

async function seed() {
  const batch = db.batch();

  for (const product of products) {
    const docRef = db.collection('products').doc();
    batch.set(docRef, {
      name: product.name,
      description: product.description,
      imageUrl: PLACEHOLDER_IMAGE,
      priceCoins: product.priceCoins,
      isActive: true,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    console.log(`Preparado: ${product.name} — ${product.priceCoins} coins`);
  }

  await batch.commit();
  console.log('Produtos importados com sucesso!');
}

seed().catch((err) => {
  console.error('Erro na importação:', err);
  process.exit(1);
});