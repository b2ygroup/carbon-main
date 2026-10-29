#!/usr/bin/env node
// scripts/consultar_placa.js
//
// Mostra onde uma placa está cadastrada: veículo, dono, empresa, motorista
// atribuído, viagens em andamento e os logins ligados a ela.
// Senha não existe para leitura (o Firebase só guarda o hash); para
// obter acesso use scripts/definir_senha.js.
//
// Uso:  node scripts/consultar_placa.js JHA5665
// Requer: gcloud auth application-default login

"use strict";

const path = require("path");
const admin = require(path.join(__dirname, "..", "functions", "node_modules", "firebase-admin"));

const PROJETO = "b2y-carbon-app";

const norm = (p) => String(p || "").replace(/[^A-Za-z0-9]/g, "").toUpperCase();

async function pessoa(db, auth, uid) {
  if (!uid) return null;
  const snap = await db.collection("users").doc(uid).get();
  const u = snap.exists ? snap.data() : {};
  let login = null;
  try {
    login = await auth.getUser(uid);
  } catch (e) {
    login = null;
  }
  return {
    uid,
    nome: u.fullName || u.tradeName || u.companyName || "(sem nome)",
    tipo: u.accountType || "?",
    email: (login && login.email) || u.email || "(sem e-mail)",
    desativado: login ? login.disabled : null,
    motoristaAtivo: u.driverActive === false ? "NÃO" : "sim",
    telefone: u.phone || null,
    ultimoLogin: (login && login.metadata.lastSignInTime) || "nunca",
    companyId: u.companyId || null,
  };
}

function mostra(titulo, p) {
  if (!p) {
    console.log(`${titulo}: (nenhum)`);
    return;
  }
  console.log(`${titulo}: ${p.nome}  [${p.tipo}]`);
  console.log(`    e-mail/login: ${p.email}   (uid ${p.uid})`);
  console.log(`    último login: ${p.ultimoLogin}${p.desativado ? "   LOGIN DESATIVADO" : ""}`);
  if (p.telefone) console.log(`    telefone: ${p.telefone}`);
}

async function main() {
  const placa = norm(process.argv[2]);
  if (placa.length < 6) {
    console.error("Informe a placa. Ex.: node scripts/consultar_placa.js JHA5665");
    process.exit(1);
  }
  admin.initializeApp({projectId: PROJETO});
  const db = admin.firestore();
  const auth = admin.auth();

  // Pela regra do app a placa é o ID do documento, mas confere pelos dois jeitos.
  const achados = new Map();
  const porId = await db.collection("vehicles").doc(placa).get();
  if (porId.exists) achados.set(porId.id, porId.data());
  const porCampo = await db.collection("vehicles").where("licensePlate", "==", placa).get();
  porCampo.forEach((d) => achados.set(d.id, d.data()));
  const comTraco = await db.collection("vehicles").where("licensePlate", "==", `${placa.slice(0, 3)}-${placa.slice(3)}`).get();
  comTraco.forEach((d) => achados.set(d.id, d.data()));

  if (achados.size === 0) {
    console.log(`\nA placa ${placa} NÃO está cadastrada em nenhum veículo no projeto ${PROJETO}.`);
    console.log("Cadastre em Gestão de Frota > Adicionar veículo, com a conta da empresa.");
    return;
  }

  for (const [id, v] of achados) {
    console.log(`\n=== Veículo ${id} ===`);
    console.log(`Placa: ${v.licensePlate}   Veículo: ${[v.make, v.model, v.year].filter(Boolean).join(" ") || v.nickname || "(sem nome)"}   Tipo: ${v.type || "(sem tipo)"}`);
    console.log(`Dono (userId): ${v.userId || "-"}   Empresa (companyId): ${v.companyId || "-"}`);
    mostra("Dono", await pessoa(db, auth, v.userId));
    const empresaId = v.companyId && v.companyId !== v.userId ? v.companyId : null;
    if (empresaId) mostra("Empresa", await pessoa(db, auth, empresaId));
    else if (v.companyId) console.log("Empresa: é o próprio dono (conta da empresa)");
    mostra("Motorista atribuído", await pessoa(db, auth, v.assignedDriverId));

    const ativas = await db.collection("active_trips").where("vehicleId", "==", id).get();
    console.log(`Viagens em andamento com este veículo: ${ativas.size}`);
    ativas.forEach((d) => console.log(`    ${d.data().driverName || d.id} desde ${d.data().startTime && d.data().startTime.toDate ? d.data().startTime.toDate().toISOString() : "?"}`));

    const empresa = v.companyId || v.userId;
    if (empresa) {
      const equipe = await db.collection("users").where("companyId", "==", empresa).get();
      console.log(`\nMotoristas da empresa (${equipe.size}):`);
      for (const d of equipe.docs) {
        if (d.id === empresa) continue;
        const p = await pessoa(db, auth, d.id);
        console.log(`    - ${p.nome} | ${p.email} | ativo: ${p.motoristaAtivo} | último login: ${p.ultimoLogin}`);
      }
    }
  }
  console.log("\nSenha: o Firebase não guarda a senha (só um hash), então ela não pode ser lida.");
  console.log("Para entrar com um desses logins: node scripts/definir_senha.js EMAIL --gerar");
}

main().catch((e) => {
  console.error("\nFalhou:", e.message || e);
  process.exit(1);
});
