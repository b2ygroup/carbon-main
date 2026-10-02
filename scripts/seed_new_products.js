const admin = require('../scripts/node_modules/firebase-admin');
const serviceAccount = require('../scripts-service-account.json');

admin.initializeApp({ credential: admin.credential.cert(serviceAccount) });
const db = admin.firestore();

const PLACEHOLDER_IMAGE = 'https://placehold.co/400x300/1a3d33/00e6a8?text=B2Y+Carbon';

const newProducts = [
  {
    name: 'Prevenção de Queimada — 1 Hectare',
    description: 'Financia ação de prevenção de incêndio florestal (aceiro, brigada, monitoramento) em 1 hectare de área de risco.',
    priceCoins: 60,
    category: 'queimada',
  },
  {
    name: 'Recuperação Pós-Queimada — 1 Hectare',
    description: 'Financia recuperação de área já atingida por incêndio florestal, incluindo replantio de espécies nativas.',
    priceCoins: 90,
    category: 'queimada',
  },
  {
    name: 'Encaminhamento de 10kg pra Reciclagem',
    description: 'Financia a coleta e encaminhamento de 10kg de material reciclável (metal, sucata) para um ponto de reciclagem parceiro.',
    priceCoins: 15,
    category: 'reciclagem',
  },
  {
    name: 'Encaminhamento de 50kg pra Reciclagem',
    description: 'Financia a coleta e encaminhamento de 50kg de material reciclável (metal, sucata) para um ponto de reciclagem parceiro.',
    priceCoins: 65,
    category: 'reciclagem',
  },
];

async function seed() {
  const batch = db.batch();
  for (const product of newProducts) {
    const docRef = db.collection('products').doc();
    batch.set(docRef, {
      name: product.name,
      description: product.description,
      imageUrl: PLACEHOLDER_IMAGE,
      priceCoins: product.priceCoins,
      isActive: true,
      category: product.category,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    console.log(`Preparado: ${product.name} — ${product.priceCoins} coins [${product.category}]`);
  }
  await batch.commit();
  console.log('Produtos de Queimada e Reciclagem importados com sucesso!');
}

seed().catch((err) => {
  console.error('Erro na importação:', err);
  process.exit(1);
});