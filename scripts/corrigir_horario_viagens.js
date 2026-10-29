// Corrige as viagens gravadas com a hora 3 h atrasada (bug do app antigo, que
// mandava a hora local sem fuso) e remove SÓ o alerta "Horário do celular difere
// do servidor em ~180 min". Outros alertas (hodômetro, continuidade) ficam.
//
//   node scripts/corrigir_horario_viagens.js            -> PRÉVIA (não grava nada)
//   node scripts/corrigir_horario_viagens.js --aplicar  -> grava
//
// Segurança: só mexe em viagem cujo horário corrigido bate com o momento em que o
// servidor a registrou (createdAt, tolerância de 30 min); marca timeFixedAt para
// nunca corrigir duas vezes; guarda o horário antigo em endTimeAntes/startTimeAntes
// e registra um evento em fleet_audit.
const path = require('path');

const H = 3600000;
const CLOCK_RE = /Horário do celular difere do servidor em (\d+) min\.?/;

const ms = (v) => {
  if (!v) return null;
  if (typeof v.toMillis === 'function') return v.toMillis();
  if (v instanceof Date) return v.getTime();
  if (typeof v.seconds === 'number') return v.seconds * 1000;
  if (typeof v._seconds === 'number') return v._seconds * 1000;
  return null;
};

// Decide o que fazer com uma viagem. Puro (sem banco), para poder ser testado.
function planFix(t) {
  if (t.timeFixedAt) return {action: 'skip', why: 'já corrigida antes'};
  const m = CLOCK_RE.exec(String(t.flagReason || ''));
  if (!m) return {action: 'skip', why: 'sem alerta de relógio'};
  const min = Number(m[1]);
  if (min < 170 || min > 190) return {action: 'skip', why: `alerta de ${min} min não é o do fuso`};
  const end = ms(t.endTime);
  const start = ms(t.startTime);
  const created = ms(t.createdAt);
  if (end === null || created === null) return {action: 'skip', why: 'sem endTime/createdAt'};
  const fixedEnd = end + 3 * H;
  if (Math.abs(created - fixedEnd) > 30 * 60000) {
    return {action: 'skip', why: 'horário corrigido não bate com o registro do servidor'};
  }
  const rest = String(t.flagReason).split(' | ').filter((p) => !CLOCK_RE.test(p));
  return {
    action: 'fix',
    endTime: fixedEnd,
    startTime: start === null ? null : start + 3 * H,
    flagReason: rest.length ? rest.join(' | ') : null,
    flaggedForReview: rest.length > 0,
  };
}

module.exports = {planFix};

if (require.main === module) {
  const admin = require(path.join(__dirname, 'node_modules', 'firebase-admin'));
  admin.initializeApp({credential: admin.credential.cert(require(path.join(__dirname, 'serviceAccountKey.json')))});
  const db = admin.firestore();
  const TS = admin.firestore.Timestamp;
  const APLICAR = process.argv.includes('--aplicar');
  const fmt = (v) => (v === null ? '-' : new Date(v).toLocaleString('pt-BR', {timeZone: 'America/Sao_Paulo'}));

  (async () => {
    const snap = await db.collection('trips').get();
    let fix = 0;
    let skip = 0;
    for (const d of snap.docs) {
      const t = d.data();
      if (!CLOCK_RE.test(String(t.flagReason || ''))) continue;
      const p = planFix(t);
      if (p.action !== 'fix') {
        skip++;
        console.log(`PULA  ${d.id}  (${p.why})`);
        continue;
      }
      fix++;
      console.log(`${APLICAR ? 'CORRIGE' : 'CORRIGIRIA'}  ${d.id}  fim: ${fmt(ms(t.endTime))} -> ${fmt(p.endTime)}  alerta: ${p.flagReason || '(nenhum)'}`);
      if (!APLICAR) continue;
      const patch = {
        endTime: TS.fromMillis(p.endTime),
        endTimeAntes: t.endTime,
        flagReason: p.flagReason,
        flaggedForReview: p.flaggedForReview,
        timeFixedAt: admin.firestore.FieldValue.serverTimestamp(),
      };
      if (p.startTime !== null) {
        patch.startTime = TS.fromMillis(p.startTime);
        patch.startTimeAntes = t.startTime;
      }
      await d.ref.update(patch);
      await db.collection('fleet_audit').add({
        type: 'trip_time_fixed', companyId: t.companyId || null, tripId: d.id,
        note: 'Hora corrigida em +3 h (fuso do app antigo) e alerta de relógio removido.',
        at: admin.firestore.FieldValue.serverTimestamp(),
      });
    }
    console.log(`\n${APLICAR ? 'Corrigidas' : 'Seriam corrigidas'}: ${fix} | puladas: ${skip}`);
    if (!APLICAR && fix > 0) console.log('Para gravar de verdade: node scripts/corrigir_horario_viagens.js --aplicar');
    process.exit(0);
  })().catch((e) => { console.error('ERRO:', e.message); process.exit(1); });
}
