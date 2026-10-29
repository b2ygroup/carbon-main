const admin = require('firebase-admin');
const serviceAccount = require('./serviceAccountKey.json');
admin.initializeApp({ credential: admin.credential.cert(serviceAccount) });

const NOVA_SENHA = process.env.ADMIN_NEW_PASSWORD;

async function run() {
  console.log('Projeto:', serviceAccount.project_id);
  const alvo = await admin.auth().getUser('x1gp0Mb3w3QZSqVR5wT1OG4IwTc2').catch(() => null);
  console.log('UID do reset_admin_password.js ->', alvo ? alvo.email : 'NAO EXISTE');
  let token;
  do {
    const page = await admin.auth().listUsers(1000, token);
    page.users.forEach((u) => {
      const claims = u.customClaims || {};
      if (claims.admin || /admin|b2ylion/i.test(u.email || '')) {
        console.log('-', u.email, '| uid:', u.uid, '| admin:', !!claims.admin, '| desativado:', u.disabled, '| providers:', u.providerData.map((p) => p.providerId).join(','));
      }
    });
    token = page.pageToken;
  } while (token);
  if (!NOVA_SENHA || NOVA_SENHA.length < 12) {
    console.log('Sem ADMIN_NEW_PASSWORD valida (12+ caracteres): apenas listagem.');
    process.exit(0);
  }
  for (const email of ['admin@carbon.com', 'b2ylion@gmail.com']) {
    try {
      const u = await admin.auth().getUserByEmail(email);
      await admin.auth().updateUser(u.uid, { password: NOVA_SENHA, disabled: false, emailVerified: true });
      await admin.auth().setCustomUserClaims(u.uid, { admin: true });
      await admin.firestore().collection('users').doc(u.uid).set({ isAdmin: true, admin: true, role: 'admin' }, { merge: true });
      console.log('OK:', email, 'senha redefinida, ativo e admin.');
    } catch (e) {
      console.log('Falhou', email, '->', e.code || e.message);
    }
  }
  process.exit(0);
}
run().catch((e) => { console.error('Erro:', e); process.exit(1); });
