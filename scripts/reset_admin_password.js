const admin = require('firebase-admin');
const serviceAccount = require('./serviceAccountKey.json');

admin.initializeApp({ credential: admin.credential.cert(serviceAccount) });

const EMAIL = process.env.ADMIN_EMAIL || 'admin@carbon.com';
const NOVA_SENHA = process.env.ADMIN_NEW_PASSWORD;

if (!NOVA_SENHA || NOVA_SENHA.length < 12) {
  console.error('Defina ADMIN_NEW_PASSWORD com no minimo 12 caracteres.');
  process.exit(1);
}

admin
  .auth()
  .getUserByEmail(EMAIL)
  .then((user) => admin.auth().updateUser(user.uid, { password: NOVA_SENHA, disabled: false }))
  .then((user) => {
    console.log(`Senha atualizada para ${EMAIL} (uid: ${user.uid}).`);
    process.exit(0);
  })
  .catch((err) => {
    console.error('Erro:', err.code || err.message);
    process.exit(1);
  });
