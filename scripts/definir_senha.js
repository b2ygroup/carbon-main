#!/usr/bin/env node
// scripts/definir_senha.js
//
// Diagnostica e (se existir) redefine a senha de um login do B2Y Carbon.
//
// Uso:
//   node scripts/definir_senha.js EMAIL                 -> mostra a situação do login (não altera nada)
//   node scripts/definir_senha.js EMAIL --gerar         -> gera uma senha temporária nova e define
//   node scripts/definir_senha.js EMAIL --senha=XXXXXX  -> define a senha informada (mín. 6)
//
// Requer, uma vez:  gcloud auth application-default login   (conta lionsolutioncorp@gmail.com)
// Nunca altera a senha de conta administradora.

"use strict";

const path = require("path");
const crypto = require("crypto");
const admin = require(path.join(__dirname, "..", "functions", "node_modules", "firebase-admin"));

const PROJETO = "b2y-carbon-app";
const CHARS = "abcdefghjkmnpqrstuvwxyzABCDEFGHJKLMNPQRSTUVWXYZ23456789";

function gerarSenha(n = 10) {
  let s = "";
  for (let i = 0; i < n; i++) s += CHARS[crypto.randomInt(CHARS.length)];
  return s;
}

async function main() {
  const args = process.argv.slice(2);
  const email = (args.find((a) => !a.startsWith("--")) || "").trim().toLowerCase();
  if (!email.includes("@")) {
    console.error("Informe o e-mail. Ex.: node scripts/definir_senha.js contato.rhtammy@gmail.com --gerar");
    process.exit(1);
  }
  const gerar = args.includes("--gerar");
  const senhaArg = (args.find((a) => a.startsWith("--senha=")) || "").slice("--senha=".length);

  admin.initializeApp({projectId: PROJETO});
  const auth = admin.auth();
  const db = admin.firestore();

  let user;
  try {
    user = await auth.getUserByEmail(email);
  } catch (e) {
    if (e.code === "auth/user-not-found") {
      console.log(`\n[NÃO EXISTE] ${email} não tem login no projeto ${PROJETO}.`);
      console.log("Por isso 'credenciais inválidas': a conta nunca foi criada aqui (ou foi criada no projeto antigo).");
      console.log("Crie a conta pelo app (Criar conta) ou, para motorista, pelo gestor em Motoristas > Adicionar Motorista.");
      process.exit(0);
    }
    throw e;
  }

  const perfil = await db.collection("users").doc(user.uid).get();
  const claims = user.customClaims || {};
  console.log("\n--- Situação do login ---");
  console.log(`E-mail:            ${user.email}`);
  console.log(`UID:               ${user.uid}`);
  console.log(`Desativado:        ${user.disabled ? "SIM (isso bloqueia o login)" : "não"}`);
  console.log(`Formas de entrada: ${user.providerData.map((p) => p.providerId).join(", ") || "nenhuma"}`);
  console.log(`Último login:      ${user.metadata.lastSignInTime || "nunca"}`);
  console.log(`Perfil no sistema: ${perfil.exists ? `sim (${perfil.data().accountType || "?"}, ${perfil.data().fullName || "sem nome"})` : "NÃO TEM perfil em users/"}`);
  if (user.providerData.length && !user.providerData.some((p) => p.providerId === "password")) {
    console.log("Atenção: este login entra só por Google/Apple, não tem senha. Definir senha cria a opção e-mail+senha.");
  }

  if (claims.admin) {
    console.log("\nConta administradora: não altero a senha por este script.");
    process.exit(0);
  }

  const senha = senhaArg || (gerar ? gerarSenha() : "");
  if (!senha) {
    console.log("\n(Só consulta. Para definir uma senha nova: acrescente --gerar)");
    process.exit(0);
  }
  if (senha.length < 6) {
    console.error("A senha precisa ter pelo menos 6 caracteres.");
    process.exit(1);
  }

  await auth.updateUser(user.uid, {password: senha, disabled: false});
  console.log("\n[OK] Senha definida e login reativado.");
  console.log(`E-mail: ${user.email}`);
  console.log(`Senha:  ${senha}`);
}

main().catch((e) => {
  console.error("\nFalhou:", e.message || e);
  if (/credential|Could not load the default credentials|ADC/i.test(String(e.message))) {
    console.error("Rode antes:  gcloud auth application-default login   (conta lionsolutioncorp@gmail.com)");
  }
  process.exit(1);
});
