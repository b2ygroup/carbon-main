// Marca o e-mail de uma conta como confirmado (para a conta de demonstração do revisor).
// Uso (na pasta carbon-main):
//   node scripts/confirmar_email_conta.js email@exemplo.com
const admin = require("./node_modules/firebase-admin");
const serviceAccount = require("../scripts-service-account.json");

admin.initializeApp({credential: admin.credential.cert(serviceAccount)});

async function run() {
  const email = (process.argv[2] || "").trim().toLowerCase();
  if (!email) {
    console.log("Uso: node scripts/confirmar_email_conta.js email@exemplo.com");
    process.exit(1);
  }
  const user = await admin.auth().getUserByEmail(email);
  await admin.auth().updateUser(user.uid, {emailVerified: true});
  console.log(`OK: ${email} (uid ${user.uid}) agora está com o e-mail confirmado.`);
}

run().catch((e) => {
  console.error("Erro:", e.message || e);
  process.exit(1);
});
