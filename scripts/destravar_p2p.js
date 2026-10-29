// Mostra e encerra pedidos de compra P2P parados (ninguém confirmou o pagamento).
// O encerramento é o mesmo que a função agendada faz a cada 6 horas: o pedido vira
// "expired" e a oferta volta ao mercado. Nenhum saldo é alterado.
//
//   node scripts/destravar_p2p.js                    -> PRÉVIA (lista, não grava)
//   node scripts/destravar_p2p.js --horas=0 --aplicar -> encerra TODOS os pendentes agora
//   node scripts/destravar_p2p.js --aplicar          -> encerra os parados há mais de 72 h
const path = require('path');

const admin = require(path.join(__dirname, 'node_modules', 'firebase-admin'));
admin.initializeApp({credential: admin.credential.cert(require(path.join(__dirname, 'serviceAccountKey.json')))});
const db = admin.firestore();
const {createP2PHandlers} = require(path.join(__dirname, '..', 'functions', 'p2p'));

const APLICAR = process.argv.includes('--aplicar');
const horasArg = process.argv.find((a) => a.startsWith('--horas='));
const horas = horasArg ? Number(horasArg.split('=')[1]) : 72;

(async () => {
  const snap = await db.collection('pending_p2p_purchases').where('status', '==', 'pending_admin_approval').get();
  console.log(`Pedidos aguardando confirmação: ${snap.size}`);
  snap.docs.forEach((d) => {
    const p = d.data();
    const created = p.createdAt && p.createdAt.toMillis ? p.createdAt.toMillis() : null;
    const h = created ? ((Date.now() - created) / 3600000).toFixed(1) : '?';
    console.log(`  ${d.id}  ${p.coinsAmount} coins x R$ ${p.pricePerCoin}  comprador=${p.buyerName || p.buyerId}  vendedor=${p.sellerName || p.sellerId}  parado há ${h} h`);
  });
  if (!APLICAR) {
    console.log(`\nPrévia. Para encerrar os parados há mais de ${horas} h: node scripts/destravar_p2p.js --horas=${horas} --aplicar`);
    process.exit(0);
  }
  const h = createP2PHandlers({db, FieldValue: admin.firestore.FieldValue, logger: console});
  const r = await h.expireStalePurchases({maxAgeMs: horas * 3600000});
  console.log(`\nEncerrados: ${r.expired.length}${r.expired.length ? ' -> ' + r.expired.join(', ') : ''}`);
  process.exit(0);
})().catch((e) => { console.error('ERRO:', e.message); process.exit(1); });
