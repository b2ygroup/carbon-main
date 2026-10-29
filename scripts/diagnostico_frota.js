// Diagnóstico SOMENTE LEITURA da frota de uma empresa: mostra, com os dados reais
// do Firestore, o que o servidor calcula para o cockpit e por que uma viagem
// (ex.: o elétrico EVC0B27) aparece ou não nos indicadores.
// Uso: node scripts/diagnostico_frota.js [placa] [email-da-empresa]
const path = require('path');
const admin = require(path.join(__dirname, 'node_modules', 'firebase-admin'));
admin.initializeApp({credential: admin.credential.cert(require(path.join(__dirname, 'serviceAccountKey.json')))});
const db = admin.firestore();
const core = require(path.join(__dirname, '..', 'functions', 'fleet_core.js'));

const PLACA = (process.argv[2] || 'EVC0B27').replace(/[^A-Za-z0-9]/g, '').toUpperCase();
const EMAIL = process.argv[3] || null;
const ms = (v) => core.toMs(v);
const when = (v) => (ms(v) ? new Date(ms(v)).toLocaleString('pt-BR', {timeZone: 'America/Sao_Paulo'}) : null);

(async () => {
  console.log('=== 1) Viagens da placa', PLACA);
  const tripsSnap = await db.collection('trips').where('licensePlate', '==', PLACA).get();
  if (tripsSnap.empty) console.log('NENHUMA viagem gravada com essa placa (a viagem não chegou a ser registrada no servidor).');
  const companies = new Set();
  tripsSnap.forEach((d) => {
    const t = d.data();
    if (t.companyId) companies.add(t.companyId);
    console.log(d.id, JSON.stringify({
      userId: t.userId, companyId: t.companyId || '(SEM companyId)', approvalStatus: t.approvalStatus || '(vazio = aprovada)',
      km: t.distanceKm, co2EmittedKg: t.co2EmittedKg, co2SavedKg: t.co2SavedKg, creditsEarned: t.creditsEarned,
      creditRecipientId: t.creditRecipientId, creditsGranted: t.creditsGranted, vehicleType: t.vehicleType,
      pilotMode: t.pilotMode, flagged: t.flaggedForReview, flagReason: t.flagReason, endTime: when(t.endTime),
      reviewedBy: t.reviewedBy, isEmission: t.isEmission,
    }));
  });

  console.log('\n=== 2) Veículo(s) com essa placa');
  const veh = await db.collection('vehicles').where('licensePlate', 'in', [PLACA, PLACA.slice(0, 3) + '-' + PLACA.slice(3)]).get();
  veh.forEach((d) => console.log(d.id, JSON.stringify(d.data())));
  if (veh.empty) console.log('Nenhum veículo cadastrado com essa placa.');

  let companyIds = [...companies];
  if (EMAIL) {
    const u = await admin.auth().getUserByEmail(EMAIL);
    companyIds = [u.uid];
  }
  for (const cid of companyIds) {
    const cu = await db.collection('users').doc(cid).get();
    console.log('\n=== 3) Empresa', cid, JSON.stringify({accountType: cu.data()?.accountType, nome: cu.data()?.fullName, email: cu.data()?.email}));
    const [trips, drivers, vehicles, byU, byC, wallet] = await Promise.all([
      db.collection('trips').where('companyId', '==', cid).get(),
      db.collection('users').where('companyId', '==', cid).get(),
      db.collection('vehicles').where('companyId', '==', cid).get(),
      db.collection('carbon_offsets').where('userId', '==', cid).get(),
      db.collection('carbon_offsets').where('companyId', '==', cid).get(),
      db.collection('wallets').doc(cid).get(),
    ]);
    const all = trips.docs.map((d) => ({id: d.id, ...d.data()}));
    const byStatus = {};
    for (const t of all) byStatus[core.approvalOf(t)] = (byStatus[core.approvalOf(t)] || 0) + 1;
    console.log('viagens com companyId =', all.length, JSON.stringify(byStatus), '| motoristas:', drivers.size, '| veículos:', vehicles.size, '| carteira da empresa (B2Y Coins):', wallet.data()?.balance);
    const offsets = [...new Map([...byU.docs, ...byC.docs].map((d) => [d.id, {id: d.id, ...d.data()}])).values()];
    const cock = core.buildCockpit({
      trips: all, pendingTrips: all.filter((t) => core.approvalOf(t) === 'pending'), active: [],
      vehicles: vehicles.docs.map((d) => ({id: d.id, ...d.data()})), drivers: drivers.docs.map((d) => ({id: d.id, ...d.data()})),
      offsets, now: Date.now(), range: 'month',
    });
    console.log('COCKPIT (cálculo com os dados reais):', JSON.stringify({periodoMes: cock.periods.month, saldo: cock.balance, beneficios: cock.benefits, pendentes: cock.pending}, null, 1));
    // Lista de viagens por período, como o servidor monta, e formato da data gravada.
    const b = core.periodBounds(Date.now());
    const tipo = {};
    for (const t of all) {
      const e = t.endTime;
      const k = e === undefined ? 'sem endTime' : e === null ? 'null' : typeof e.toMillis === 'function' ? 'Timestamp' : typeof e;
      tipo[k] = (tipo[k] || 0) + 1;
    }
    const conta = (desde, st) => all.filter((t) => {
      const e = core.toMs(t.endTime) ?? core.toMs(t.createdAt);
      return e !== null && e >= desde && (!st || core.approvalOf(t) === st);
    }).length;
    console.log('Formato do endTime gravado:', JSON.stringify(tipo));
    console.log('LISTA DE VIAGENS (aprovadas) -> Hoje:', conta(b.day, 'approved'), '| 7 dias:', conta(b.week, 'approved'), '| Mês:', conta(b.month, 'approved'), '| Tudo:', conta(0, 'approved'),
      '| todas as situações em Tudo:', conta(0));
    const ev = cock.byVehicle.find((v) => v.plate === PLACA);
    console.log('Linha do veículo', PLACA, '->', JSON.stringify(ev || '(não aparece nos veículos aprovados do mês)'));
  }
  if (!companyIds.length) console.log('\nNenhuma viagem tem companyId: ela NÃO é da empresa (o motorista não está vinculado a ela).');

  console.log('\n=== 4) Motoristas vinculados às viagens dessa placa');
  const uids = [...new Set(tripsSnap.docs.map((d) => d.data().userId))];
  for (const uid of uids) {
    const u = await db.collection('users').doc(uid).get();
    console.log(uid, JSON.stringify({accountType: u.data()?.accountType, companyId: u.data()?.companyId || '(SEM companyId)', driverType: u.data()?.driverType, driverActive: u.data()?.driverActive, email: u.data()?.email}));
  }
  process.exit(0);
})().catch((e) => { console.error('ERRO:', e.message); process.exit(1); });
