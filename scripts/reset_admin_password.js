
const admin = require('firebase-admin');

const serviceAccount = require('./serviceAccountKey.json');

admin.initializeApp({ credential: admin.credential.cert(serviceAccount) });

// Troque o texto abaixo pela senha nova que você quiser usar.

const NOVA_SENHA = 'Lionrisingkill1';

const ADMIN_UID = 'x1gp0Mb3w3QZSqVR5wT1OG4IwTc2';

admin.auth().updateUser(ADMIN_UID, { password: NOVA_SENHA })

  .then(() => {

    console.log('Senha atualizada com sucesso.');

    process.exit(0);

  })

  .catch((err) => {

    console.error('Erro:', err);

    process.exit(1);

  });

