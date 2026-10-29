// scripts/seed_full_vehicle_catalog.js
//
// Carrega o catálogo completo de veículos (marcas x modelos x combustíveis) em
// `vehicle_models` e corrige dados antigos:
//  1) grava ~9 mil modelos de scripts/catalog/vehicle_catalog_data.txt (ids b2y_*; reexecutar não duplica)
//  2) preenche `fuels` (combustíveis aceitos) nos modelos antigos que não têm
//  3) recalcula o `type` (fator de emissão) dos modelos criados pela FIPE, que entravam como
//     "diesel"/"gasoline" genéricos mesmo sendo caminhão, ônibus ou moto
//  4) atualiza o `type` dos veículos já cadastrados que usam esses modelos
//
// Uso:   node scripts/seed_full_vehicle_catalog.js           (simula, não grava)
//        node scripts/seed_full_vehicle_catalog.js --apply   (grava)
// O catálogo é curado pela B2Y (não é a tabela FIPE oficial); a busca FIPE continua no app.
const admin = require('../scripts/node_modules/firebase-admin');
const serviceAccount = require('../scripts-service-account.json');
const { buildDocs } = require('./catalog/build_catalog');
const vc = require('../functions/vehicle_catalog');

admin.initializeApp({ credential: admin.credential.cert(serviceAccount) });
const db = admin.firestore();
const APPLY = process.argv.includes('--apply');

async function commitAll(ops) {
  // ops: [{ref, data, merge}]
  let batch = db.batch();
  let n = 0;
  for (const op of ops) {
    batch.set(op.ref, op.data, { merge: true });
    n++;
    if (n % 400 === 0) {
      if (APPLY) await batch.commit();
      batch = db.batch();
    }
  }
  if (APPLY && n % 400 !== 0) await batch.commit();
  return n;
}

async function main() {
  console.log(APPLY ? '>>> MODO APLICAR' : '>>> SIMULAÇÃO (nada será gravado). Use --apply para gravar.');

  // 1) catálogo novo
  const { docs, errors } = buildDocs();
  if (errors.length) {
    console.error('Erros no arquivo de dados:\n' + errors.join('\n'));
    process.exit(1);
  }
  const ops1 = docs.map((d) => ({
    ref: db.collection('vehicle_models').doc(d.id),
    data: { ...d.data, createdAt: admin.firestore.FieldValue.serverTimestamp() },
  }));
  const n1 = await commitAll(ops1);
  console.log(`1) modelos do catálogo B2Y: ${n1}`);

  // 1b) lista de marcas por categoria + combustível (o app lê 1 documento em vez de milhares)
  const makesBy = new Map();
  for (const d of docs) {
    for (const f of d.data.fuels) {
      const key = `${d.data.category}__${f}`;
      if (!makesBy.has(key)) makesBy.set(key, new Set());
      makesBy.get(key).add(d.data.make);
    }
  }
  // junta as marcas dos modelos que já existiam (catálogo antigo e FIPE)
  const existing = await db.collection('vehicle_models').get();
  for (const doc of existing.docs) {
    const m = doc.data();
    if (m.source === 'b2y_catalog' || !m.make || !m.category) continue;
    const fuels = Array.isArray(m.fuels) ? m.fuels : (m.fuel ? vc.fuelsCapableOf(m.fuel, m.category) : []);
    for (const f of fuels) {
      const key = `${m.category}__${f}`;
      if (!makesBy.has(key)) makesBy.set(key, new Set());
      makesBy.get(key).add(m.make);
    }
  }
  // chave "<categoria>__all": todas as marcas da categoria (cadastro inicial, sem escolher combustível)
  for (const [key, set] of [...makesBy.entries()]) {
    const cat = key.split('__')[0];
    const allKey = `${cat}__all`;
    if (!makesBy.has(allKey)) makesBy.set(allKey, new Set());
    set.forEach((m) => makesBy.get(allKey).add(m));
  }
  const ops1b = [...makesBy.entries()].map(([key, set]) => ({
    ref: db.collection('vehicle_catalog_makes').doc(key),
    data: { makes: [...set].sort((a, b) => a.localeCompare(b, 'pt-BR')), updatedAt: admin.firestore.FieldValue.serverTimestamp() },
  }));
  const n1b = await commitAll(ops1b);
  console.log(`1b) listas de marcas por combustível: ${n1b}`);

  // 2 e 3) modelos antigos
  const snap = await db.collection('vehicle_models').get();
  const ops2 = [];
  const typeChanges = new Map(); // modelId -> novo type
  let fuelsFixed = 0;
  for (const doc of snap.docs) {
    const m = doc.data();
    if (m.source === 'b2y_catalog') continue;
    const patch = {};
    if (!Array.isArray(m.fuels) && m.fuel && m.category) {
      patch.fuels = vc.fuelsCapableOf(m.fuel, m.category);
      fuelsFixed++;
    }
    if (m.source === 'fipe_auto' && m.fuel && m.category) {
      const t = vc.resolveVehicleType({ category: m.category, fuel: m.fuel, segment: m.segment || '', model: m.model || '' });
      if (t && t !== m.type) {
        patch.type = t;
        typeChanges.set(doc.id, t);
      }
    }
    if (Object.keys(patch).length) ops2.push({ ref: doc.ref, data: patch });
  }
  const n2 = await commitAll(ops2);
  console.log(`2) modelos antigos atualizados: ${n2} (fuels preenchidos: ${fuelsFixed}; tipo recalculado: ${typeChanges.size})`);

  // 4) veículos já cadastrados com modelo FIPE cujo tipo mudou
  const ops4 = [];
  if (typeChanges.size) {
    const vSnap = await db.collection('vehicles').get();
    for (const v of vSnap.docs) {
      const d = v.data();
      const t = typeChanges.get(d.modelId);
      if (t && d.type !== t) {
        console.log(`   veículo ${v.id} (${d.licensePlate || '-'}): ${d.type || '(sem tipo)'} -> ${t}`);
        ops4.push({ ref: v.ref, data: { type: t } });
      }
    }
  }
  const n4 = await commitAll(ops4);
  console.log(`4) veículos com tipo corrigido: ${n4}`);
  console.log(APPLY ? '\nConcluído.' : '\nSimulação concluída. Rode com --apply para gravar.');
}

main().then(() => process.exit(0)).catch((e) => { console.error(e); process.exit(1); });
