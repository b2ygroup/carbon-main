// functions/engagement.js
//
// Dados de engajamento do cockpit (app) e do site: ranking de empresas que
// aceitaram aparecer publicamente (opt-in), totais agregados da plataforma e
// manchetes de notícias sobre mercado de carbono (com fonte e link).
//
// Ranking = CO2 evitado em viagens + CO2 compensado por B2Y Coin + créditos
// certificados aposentados, tudo registrado na plataforma. Não é ranking de
// emissões nem de "melhor empresa": mede ação registrada aqui dentro.

const {onCall, onRequest, HttpsError} = require("firebase-functions/v2/https");
const {isApproved} = require("./fleet_core");
const admin = require("firebase-admin");

if (!admin.apps.length) {
  admin.initializeApp();
}
const db = admin.firestore();

const OPTS = {region: "southamerica-east1", memory: "256MiB", timeoutSeconds: 60};
const KG_PER_TREE = 22.0;
const RANKING_TTL_MS = 10 * 60 * 1000;
const NEWS_TTL_MS = 30 * 60 * 1000;
const NEWS_QUERY = "\"crédito de carbono\" OR \"mercado de carbono\" OR \"SBCE\" OR \"inventário de emissões\"";

let rankingCache = null;
let newsCache = null;
let adsCache = null;
const ADS_TTL_MS = 5 * 60 * 1000;

function chunk(arr, n) {
  const out = [];
  for (let i = 0; i < arr.length; i += n) out.push(arr.slice(i, i + n));
  return out;
}

async function buildRanking() {
  if (rankingCache && Date.now() - rankingCache.at < RANKING_TTL_MS) {
    return rankingCache.data;
  }
  const snap = await db.collection("users").where("accountType", "==", "PJ").get();
  const companies = {};
  snap.forEach((doc) => {
    const d = doc.data();
    companies[doc.id] = {
      companyId: doc.id,
      name: String(d.tradeName || d.fullName || "Empresa").slice(0, 80),
      sector: String(d.sector || ""),
      city: d.address && d.address.city ? String(d.address.city) : "",
      state: d.address && d.address.state ? String(d.address.state) : "",
      optIn: d.publicRanking === true,
      tripsKg: 0,
      coinKg: 0,
      certifiedKg: 0,
    };
  });
  const ids = Object.keys(companies);

  for (const batch of chunk(ids, 30)) {
    const trips = await db.collection("trips").where("companyId", "in", batch).get();
    trips.forEach((doc) => {
      const d = doc.data();
      if (companies[d.companyId] && isApproved(d)) companies[d.companyId].tripsKg += Number(d.co2SavedKg || 0);
    });
    const offs = await db.collection("carbon_offsets").where("userId", "in", batch).get();
    offs.forEach((doc) => {
      const d = doc.data();
      if (companies[d.userId]) companies[d.userId].coinKg += Number(d.offsetAmountKg || 0);
    });
    const cert = await db.collection("certified_offset_orders")
        .where("companyId", "in", batch).where("status", "==", "retired").get();
    cert.forEach((doc) => {
      const d = doc.data();
      const t = Number((d.retirement && d.retirement.quantity) || d.tonnes || 0);
      if (companies[d.companyId]) companies[d.companyId].certifiedKg += t * 1000;
    });
  }

  const list = Object.values(companies).map((c) => ({
    ...c,
    totalKg: Math.round((c.tripsKg + c.coinKg + c.certifiedKg) * 100) / 100,
  })).filter((c) => c.totalKg > 0).sort((a, b) => b.totalKg - a.totalKg);
  list.forEach((c, i) => {
    c.rank = i + 1;
  });

  const totals = {
    companiesRegistered: ids.length,
    companiesActive: list.length,
    totalKg: Math.round(list.reduce((s, c) => s + c.totalKg, 0)),
    certifiedKg: Math.round(list.reduce((s, c) => s + c.certifiedKg, 0)),
  };
  totals.treesEquivalent = Math.floor(totals.totalKg / KG_PER_TREE);

  const data = {list, totals};
  rankingCache = {at: Date.now(), data};
  return data;
}

function publicRow(c) {
  return {
    rank: c.rank,
    name: c.name,
    sector: c.sector,
    city: c.city,
    state: c.state,
    totalKg: c.totalKg,
    certifiedKg: Math.round(c.certifiedKg),
    treesEquivalent: Math.floor(c.totalKg / KG_PER_TREE),
  };
}

function decodeXml(s) {
  return s.replace(/<!\[CDATA\[([\s\S]*?)\]\]>/g, "$1")
      .replace(/&amp;/g, "&").replace(/&lt;/g, "<").replace(/&gt;/g, ">")
      .replace(/&quot;/g, "\"").replace(/&#39;/g, "'").trim();
}

function tag(block, name) {
  const m = block.match(new RegExp(`<${name}[^>]*>([\\s\\S]*?)</${name}>`));
  return m ? decodeXml(m[1]) : "";
}

async function fetchNews() {
  if (newsCache && Date.now() - newsCache.at < NEWS_TTL_MS) return newsCache.items;
  let items = [];
  try {
    const url = "https://news.google.com/rss/search?q=" + encodeURIComponent(NEWS_QUERY) +
        "&hl=pt-BR&gl=BR&ceid=BR:pt-419";
    const res = await fetch(url, {headers: {"User-Agent": "B2YCarbon/1.0"}});
    if (res.ok) {
      const xml = await res.text();
      const blocks = xml.match(/<item>[\s\S]*?<\/item>/g) || [];
      items = blocks.slice(0, 12).map((b) => {
        let title = tag(b, "title");
        const source = tag(b, "source");
        if (source && title.endsWith(" - " + source)) {
          title = title.slice(0, -(source.length + 3));
        }
        const pub = new Date(tag(b, "pubDate"));
        return {
          title: title.slice(0, 220),
          source: source.slice(0, 80),
          url: tag(b, "link"),
          publishedAt: isNaN(pub.getTime()) ? null : pub.toISOString(),
        };
      }).filter((n) => n.title && /^https:\/\//.test(n.url));
    }
  } catch (e) {
    console.warn("fetchNews falhou:", e.message);
  }
  if (items.length === 0) {
    try {
      const snap = await db.collection("news_items").where("isActive", "==", true).limit(12).get();
      snap.forEach((doc) => {
        const d = doc.data();
        if (d.title && /^https:\/\//.test(d.url || "")) {
          items.push({
            title: String(d.title).slice(0, 220),
            source: String(d.source || "").slice(0, 80),
            url: d.url,
            publishedAt: d.publishedAt && d.publishedAt.toDate ? d.publishedAt.toDate().toISOString() : null,
          });
        }
      });
    } catch (e) {
      console.warn("news_items falhou:", e.message);
    }
  }
  if (items.length > 0) newsCache = {at: Date.now(), items};
  return items;
}

function hexOrNull(v) {
  return /^#[0-9a-fA-F]{6}$/.test(String(v || "")) ? String(v) : null;
}

function httpsOrEmpty(v) {
  const u = String(v || "").trim();
  return /^https:\/\/[^\s]+$/.test(u) ? u : "";
}

// Anúncios ativos criados pelo admin no app (coleção ads). São conteúdo
// publicitário feito para ser exibido; só campos de exibição saem daqui.
async function fetchAds() {
  if (adsCache && Date.now() - adsCache.at < ADS_TTL_MS) return adsCache.items;
  let items = [];
  try {
    const snap = await db.collection("ads").where("isActive", "==", true).get();
    snap.forEach((doc) => {
      const d = doc.data();
      if (!d.title) return;
      items.push({
        order: Number(d.order || 0),
        title: String(d.title).slice(0, 140),
        subtitle: String(d.subtitle || "").slice(0, 140),
        badge: String(d.badge || "").slice(0, 24),
        bg: hexOrNull(d.backgroundColorHex),
        fg: hexOrNull(d.textColorHex),
        image: httpsOrEmpty(d.backgroundImageUrl),
        url: httpsOrEmpty(d.linkUrl),
      });
    });
    items.sort((a, b) => a.order - b.order);
    items = items.slice(0, 8).map(({order, ...rest}) => rest);
  } catch (e) {
    console.warn("fetchAds falhou:", e.message);
    items = [];
  }
  adsCache = {at: Date.now(), items};
  return items;
}

exports.getEngagementFeed = onCall(OPTS, async (request) => {
  if (!request.auth) throw new HttpsError("unauthenticated", "Faça login para continuar.");
  const uid = request.auth.uid;
  const [{list, totals}, news] = await Promise.all([buildRanking(), fetchNews()]);
  const mine = list.find((c) => c.companyId === uid) || null;
  const optedIn = list.filter((c) => c.optIn);
  return {
    ranking: optedIn.slice(0, 10).map((c, i) => ({...publicRow(c), rank: i + 1, isMe: c.companyId === uid})),
    me: mine ? {
      rank: mine.rank,
      of: list.length,
      totalKg: mine.totalKg,
      tripsKg: Math.round(mine.tripsKg),
      coinKg: Math.round(mine.coinKg),
      certifiedKg: Math.round(mine.certifiedKg),
      optIn: mine.optIn,
    } : null,
    totals,
    news,
    generatedAt: new Date().toISOString(),
  };
});

exports.publicEngagement = onRequest({...OPTS, cors: true}, async (req, res) => {
  if (req.method !== "GET") {
    res.status(405).json({error: "method_not_allowed"});
    return;
  }
  try {
    const [{list, totals}, news, ads] = await Promise.all([buildRanking(), fetchNews(), fetchAds()]);
    res.set("Cache-Control", "public, max-age=300, s-maxage=600");
    res.json({
      ranking: list.filter((c) => c.optIn).slice(0, 20).map((c, i) => ({...publicRow(c), rank: i + 1})),
      totals,
      news,
      ads,
      generatedAt: new Date().toISOString(),
      note: "Ranking de CO2 evitado e compensado registrado na plataforma B2Y Carbon, apenas de empresas que aceitaram aparecer. Não é auditoria nem certificação.",
    });
  } catch (e) {
    console.error("publicEngagement:", e);
    res.status(500).json({error: "internal"});
  }
});
