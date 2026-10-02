
const admin = require('../scripts/node_modules/firebase-admin');

const serviceAccount = require('../scripts-service-account.json');

admin.initializeApp({ credential: admin.credential.cert(serviceAccount) });

async function run() {

  const email = 'b2ylion@gmail.com';

  const user = await admin.auth().getUserByEmail(email);

  await admin.auth().setCustomUserClaims(user.uid, { admin: true });

  console.log(`Admin concedido para ${email} (uid: ${user.uid})`);

}

run().catch((err) => {

  console.error('Erro:', err);

  process.exit(1);

});

