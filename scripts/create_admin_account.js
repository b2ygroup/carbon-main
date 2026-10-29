const admin = require('../scripts/node_modules/firebase-admin');
const serviceAccount = require('../scripts-service-account.json');
admin.initializeApp({ credential: admin.credential.cert(serviceAccount) });

async function run() {
  const email = 'admin@carbon.com';
  const password = process.env.ADMIN_NEW_PASSWORD;
  if (!password || password.length < 12) {
    throw new Error('Defina ADMIN_NEW_PASSWORD com no minimo 12 caracteres.');
  }

  let user;
  try {
    user = await admin.auth().getUserByEmail(email);
    console.log(`Usuário já existe (uid: ${user.uid}) — só vou conceder admin.`);
  } catch (e) {
    if (e.code === 'auth/user-not-found') {
      user = await admin.auth().createUser({
        email,
        password,
        displayName: 'Administrador B2Y Carbon',
      });
      console.log(`Usuário criado (uid: ${user.uid})`);
    } else {
      throw e;
    }
  }

  await admin.auth().setCustomUserClaims(user.uid, { admin: true });
  console.log(`Admin concedido para ${email}`);

  const db = admin.firestore();

  const userDocRef = db.collection('users').doc(user.uid);
  const existingDoc = await userDocRef.get();
  if (!existingDoc.exists) {
    await userDocRef.set({
      uid: user.uid,
      fullName: 'Administrador B2Y Carbon',
      email,
      accountType: 'PF',
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    console.log('Perfil criado no Firestore.');
  }

  const walletRef = db.collection('wallets').doc(user.uid);
  const existingWallet = await walletRef.get();
  if (!existingWallet.exists) {
    await walletRef.set({
      balance: 0.0,
      locked_balance: 0.0,
      userId: user.uid,
      createdAt: admin.firestore.FieldValue.serverTimestamp(),
    });
    console.log('Carteira inicializada.');
  }

  console.log('\n=== Pronto ===');
  console.log(`E-mail: ${email}`);
}

run().catch((err) => {
  console.error('Erro:', err);
  process.exit(1);
});
