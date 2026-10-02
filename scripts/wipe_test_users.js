const admin = require('firebase-admin');
admin.initializeApp({ credential: admin.credential.applicationDefault() });

// UID da conta admin@carbon.com — a única que sobrevive à limpeza.
const ADMIN_UID_TO_KEEP = 'x1gp0Mb3w3QZSqVR5wT1OG4IwTc2';

async function deleteAllUsersExceptAdmin() {
  let nextPageToken;
  let deletedCount = 0;
  do {
    const result = await admin.auth().listUsers(1000, nextPageToken);
    const uidsToDelete = result.users
      .map((u) => u.uid)
      .filter((uid) => uid !== ADMIN_UID_TO_KEEP);
    if (uidsToDelete.length > 0) {
      await admin.auth().deleteUsers(uidsToDelete);
      deletedCount += uidsToDelete.length;
    }
    nextPageToken = result.pageToken;
  } while (nextPageToken);
  console.log(`Contas removidas: ${deletedCount} (mantida só: ${ADMIN_UID_TO_KEEP})`);
  process.exit(0);
}

deleteAllUsersExceptAdmin();
