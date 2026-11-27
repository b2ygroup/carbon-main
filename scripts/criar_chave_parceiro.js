// Cria uma chave de API para um banco/parceiro. A chave aparece UMA vez só: copie e entregue ao parceiro.
// Uso (na pasta carbon-main):
//   node scripts/criar_chave_parceiro.js <partnerId> <sandbox|production> "<Nome do parceiro>"
// Exemplo:
//   node scripts/criar_chave_parceiro.js banco-amazonia-teste sandbox "Banco da Amazônia (testes)"
const admin = require("../scripts/node_modules/firebase-admin");
const serviceAccount = require("../scripts-service-account.json");

admin.initializeApp({credential: admin.credential.cert(serviceAccount)});
const db = admin.firestore();
const {createPartnerCore} = require("../functions/partner_api");

async function run() {
  const [partnerId, env, name] = process.argv.slice(2);
  if (!partnerId || !env) {
    console.log("Uso: node scripts/criar_chave_parceiro.js <partnerId> <sandbox|production> \"<Nome>\"");
    process.exit(1);
  }
  const core = createPartnerCore({db, FieldValue: admin.firestore.FieldValue});
  const k = await core.createKey({partnerId, name: name || partnerId, env});
  console.log("\nChave criada (guarde agora, ela não aparece de novo):\n");
  console.log(k.key);
  console.log(`\nkeyId: ${k.keyId}  parceiro: ${partnerId}  ambiente: ${env}`);
}

run().catch((e) => {
  console.error("Erro:", e.message || e);
  process.exit(1);
});
