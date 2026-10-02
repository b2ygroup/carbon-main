const admin = require('../scripts/node_modules/firebase-admin');
const serviceAccount = require('../scripts-service-account.json');
admin.initializeApp({ credential: admin.credential.cert(serviceAccount) });

async function run() {
  const email = 'admin@carbon.com';
  const user = await admin.auth().getUserByEmail(email);
  await admin.firestore().collection('users').doc(user.uid).update({ isAdmin: true });
  console.log(`Campo isAdmin=true escrito no Firestore para ${email} (uid: ${user.uid})`);
}

run().catch((err) => {
  console.error('Erro:', err);
  process.exit(1);
});
