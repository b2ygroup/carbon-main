// scripts/backfill_fleet.js
//
// Migração única para a gestão de frota:
//  1) veículos de motoristas da empresa sem companyId  -> grava companyId
//  2) veículos de contas PJ sem companyId               -> companyId = userId
//  3) veículos sem make/model/type                      -> copia de vehicle_models
//  4) motoristas da empresa sem driverType/segments     -> driverType 'own', driverActive true, segments ['vehicle']
//  5) carbon_offsets sem companyId de motorista da empresa -> grava companyId
//
// Uso (a partir da pasta do projeto):
//   node scripts/backfill_fleet.js            # só mostra o que mudaria (dry-run)
//   node scripts/backfill_fleet.js --apply    # grava de verdade
//
// NÃO mexe em senhas nem em contas de admin.
const admin = require('../scripts/node_modules/firebase-admin');
const serviceAccount = require('../scripts-service-account.json');
admin.initializeApp({ credential: admin.credential.cert(serviceAccount) });
const db = admin.firestore();

const APPLY = process.argv.includes('--apply');
const stats = { vehiclesCompany: 0, vehiclesModel: 0, drivers: 0, offsets: 0, skipped: 0 };

async function flush(batch, n) {
  if (n > 0 && APPLY) await batch.commit();
}

async function main() {
  console.log(APPLY ? '>>> MODO APLICAR' : '>>> DRY-RUN (nada será gravado). Use --apply para gravar.');

  // Carrega usuários: quem é PJ e quem pertence a qual empresa.
  const users = new Map();
  const usersSnap = await db.collection('users').get();
  usersSnap.forEach((d) => users.set(d.id, d.data()));
  const companyOf = (uid) => {
    const u = users.get(uid);
    if (!u) return null;
    if (u.accountType === 'PJ') return uid;
    return u.companyId && u.companyId !== uid ? u.companyId : null;
  };

  // Catálogo de modelos.
  const models = new Map();
  (await db.collection('vehicle_models').get()).forEach((d) => models.set(d.id, d.data()));

  // 1-3) veículos
  const vSnap = await db.collection('vehicles').get();
  let batch = db.batch();
  let n = 0;
  for (const doc of vSnap.docs) {
    const v = doc.data();
    const patch = {};
    const cid = companyOf(v.userId);
    if (cid && v.companyId !== cid) {
      patch.companyId = cid;
      stats.vehiclesCompany++;
    }
    const m = models.get(String(v.modelId || ''));
    if (m) {
      let touched = false;
      if (!v.make && m.make) { patch.make = m.make; touched = true; }
      if (!v.model && m.model) { patch.model = m.model; touched = true; }
      if (!v.type && m.type) { patch.type = m.type; touched = true; }
      if (!v.version && m.version) { patch.version = m.version; touched = true; }
      if (touched) stats.vehiclesModel++;
    }
    if (Object.keys(patch).length === 0) { stats.skipped++; continue; }
    console.log(`veículo ${doc.id} (${v.licensePlate || '-'}):`, JSON.stringify(patch));
    if (APPLY) batch.update(doc.ref, patch);
    n++;
    if (n % 400 === 0) { await flush(batch, n); batch = db.batch(); }
  }
  await flush(batch, 1);

  // 4) motoristas
  batch = db.batch();
  n = 0;
  for (const [uid, u] of users) {
    if (u.accountType === 'PJ' || !u.companyId || u.companyId === uid || u.isAdmin === true) continue;
    const patch = {};
    if (!u.driverType) patch.driverType = 'own';
    if (typeof u.driverActive !== 'boolean') patch.driverActive = true;
    if (!Array.isArray(u.segments) || u.segments.length === 0) {
      patch.segments = ['vehicle'];
      patch.segmentsSource = 'company_driver';
    }
    if (Object.keys(patch).length === 0) continue;
    stats.drivers++;
    console.log(`motorista ${uid} (${u.fullName || u.email || '-'}):`, JSON.stringify(patch));
    if (APPLY) batch.set(db.collection('users').doc(uid), patch, { merge: true });
    n++;
    if (n % 400 === 0) { await flush(batch, n); batch = db.batch(); }
  }
  await flush(batch, 1);

  // 5) compensações
  const oSnap = await db.collection('carbon_offsets').get();
  batch = db.batch();
  n = 0;
  for (const doc of oSnap.docs) {
    const o = doc.data();
    if (o.companyId) continue;
    const cid = companyOf(o.userId);
    if (!cid || cid === o.userId) continue; // conta PJ compensando para si já é lida por userId
    stats.offsets++;
    console.log(`compensação ${doc.id}: companyId=${cid}`);
    if (APPLY) batch.update(doc.ref, { companyId: cid });
    n++;
    if (n % 400 === 0) { await flush(batch, n); batch = db.batch(); }
  }
  await flush(batch, 1);

  console.log('\nResumo:', JSON.stringify(stats));
  console.log(APPLY ? 'Gravado.' : 'Dry-run concluído. Rode com --apply para gravar.');
}

main().then(() => process.exit(0)).catch((e) => { console.error(e); process.exit(1); });
