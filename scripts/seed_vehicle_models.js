const admin = require('../scripts/node_modules/firebase-admin');
const fs = require('fs');
const path = require('path');

const serviceAccount = require('../scripts-service-account.json');

admin.initializeApp({
  credential: admin.credential.cert(serviceAccount),
});

const db = admin.firestore();

const categoryMap = {
  car: 'Carro',
  motorcycle: 'Moto',
  bus: 'Onibus',
  truck: 'Caminhao',
  boat: 'Barco',
  airplane: 'Aviao',
};

function deriveFuel(entry) {
  const type = entry.type || '';

  if (type.includes('Electric')) return 'electric';
  if (type.includes('Hybrid')) return 'hybrid';
  if (type.startsWith('airplane')) return 'kerosene';

  if (entry.consumption_diesel_kmpl !== undefined) return 'diesel';
  if (
    entry.consumption_gasoline_kmpl !== undefined &&
    entry.consumption_ethanol_kmpl !== undefined
  ) {
    return 'flex';
  }
  if (entry.consumption_gasoline_kmpl !== undefined) return 'gasoline';
  if (entry.consumption_ethanol_kmpl !== undefined) return 'alcohol';

  if (type === 'boatYachtDiesel') return 'diesel';
  if (type === 'boatRecreational') return 'gasoline';

  return 'gasoline';
}

async function seed() {
  const jsonPath = path.join(__dirname, '..', 'assets', 'vehicle_models_database.json');
  const raw = fs.readFileSync(jsonPath, 'utf8');
  const data = JSON.parse(raw);

  const entries = Object.entries(data);
  console.log(`Encontrados ${entries.length} veículos no JSON local.`);

  const batch = db.batch();

  for (const [id, entry] of entries) {
    const category = categoryMap[entry.category] || entry.category;
    const fuel = deriveFuel(entry);

    const docData = {
      make: entry.make,
      model: entry.model,
      version: entry.version || '',
      year: entry.year,
      type: entry.type,
      category: category,
      fuel: fuel,
    };

    if (entry.consumption_gasoline_kmpl !== undefined) {
      docData.consumption_gasoline_kmpl = entry.consumption_gasoline_kmpl;
    }
    if (entry.consumption_ethanol_kmpl !== undefined) {
      docData.consumption_ethanol_kmpl = entry.consumption_ethanol_kmpl;
    }
    if (entry.consumption_diesel_kmpl !== undefined) {
      docData.consumption_diesel_kmpl = entry.consumption_diesel_kmpl;
    }
    if (entry.consumption_kwh_per_km !== undefined) {
      docData.consumption_kwh_per_km = entry.consumption_kwh_per_km;
    }

    const docRef = db.collection('vehicle_models').doc(id);
    batch.set(docRef, docData, { merge: true });

    console.log(`Preparado: ${entry.make} ${entry.model} -> categoria="${category}", fuel="${fuel}"`);
  }

  await batch.commit();
  console.log('Importação concluída com sucesso!');
}

seed().catch((err) => {
  console.error('Erro na importação:', err);
  process.exit(1);
});