// functions/carbon_projects_core.js
//
// Regras puras da jornada "Projetos de carbono": etapas, tipos de projeto, checklist de documentos
// (modelo de mercado: elegibilidade, PDD, validação, registro, monitoramento, verificação, emissão)
// e a trilha de compra com diligência. Sem acesso a banco: só dados e funções, para testar fácil.
//
// Regra de ouro: a B2Y Carbon organiza o projeto e confere se os documentos estão completos.
// NÃO valida, NÃO registra e NÃO emite crédito. Quem valida/verifica é o organismo acreditado (VVB)
// e quem registra e emite é o padrão (registro). O app só controla o caminho até lá.

"use strict";

const ROLES = ["owner", "company", "consultancy", "buyer"];

const KINDS = ["redd", "arr", "agro", "energy", "waste", "transport", "industry", "buy"];
const LAND_KINDS = ["redd", "arr", "agro"];

const ORIG_STAGES = [
  {id: "triagem", label: "Triagem e elegibilidade"},
  {id: "estrutura", label: "Estruturação (linha de base e PDD)"},
  {id: "validacao", label: "Validação"},
  {id: "registro", label: "Registro no padrão"},
  {id: "monitoramento", label: "Monitoramento"},
  {id: "verificacao", label: "Verificação"},
  {id: "emissao", label: "Emissão e venda"},
];

const BUY_STAGES = [
  {id: "oferta", label: "Oferta e preço"},
  {id: "diligencia", label: "Diligência do projeto"},
  {id: "contrato", label: "Contrato"},
  {id: "liquidacao", label: "Pagamento e entrega"},
  {id: "aposentadoria", label: "Aposentadoria e comunicação"},
];

const G_LEGAL = "Titularidade e legal";
const G_TEC = "Técnico";
const G_SOC = "Social e ambiental";
const G_FIN = "Financeiro e contratos";
const G_REG = "Registro e órgãos";

// it(id, stage, group, title, help, opts)
//  opts.critical: trava a saída da etapa (precisa estar recebido, conferido ou "não se aplica")
//  opts.who: quem costuma entregar (titular, consultor, vvb, registro, comprador, vendedor)
//  opts.kinds / opts.roles: só entra para esses tipos / perfis
//  opts.detect: o app consegue conferir sozinho (forest, trips, inventory, recycling, offset)
//  opts.segment: jornada do app onde isso é feito
//  opts.value: item de informação (texto), não de arquivo. Ex.: o ID do projeto no registro
function it(id, stage, group, title, help, opts) {
  const o = opts || {};
  const out = {
    id, stage, group, title, help,
    critical: !!o.critical,
    who: o.who || "titular",
  };
  if (o.kinds) out.kinds = o.kinds;
  if (o.roles) out.roles = o.roles;
  if (o.detect) out.detect = o.detect;
  if (o.segment) out.segment = o.segment;
  if (o.value) out.value = o.value;
  return out;
}

const ORIG_ITEMS = [
  // ------------------------------------------------------------------ Triagem
  it("t_titular", "triagem", G_LEGAL, "Identificação do titular e do representante legal",
      "Documento do titular (RG/CPF ou contrato social e CNPJ) e de quem assina pelo projeto.",
      {critical: true}),
  it("t_contrato_titular", "triagem", G_LEGAL, "Contrato com o titular do ativo",
      "Escopo, honorários, exclusividade e divisão de receita entre a consultoria e o titular.",
      {critical: true, roles: ["consultancy"], who: "consultor"}),
  it("t_procuracao", "triagem", G_LEGAL, "Procuração para atuar no registro e junto ao VVB",
      "Dá poder à consultoria para falar com o padrão e com o organismo de validação em nome do titular.",
      {critical: true, roles: ["consultancy"], who: "consultor"}),
  it("t_terra", "triagem", G_LEGAL, "Matrícula do imóvel e posse da terra",
      "Matrícula atualizada ou documento de posse. O banco e o validador pedem prova de quem pode gerar o crédito.",
      {critical: true, kinds: LAND_KINDS}),
  it("t_car", "triagem", G_LEGAL, "CAR ativo e sem sobreposição",
      "Recibo do CAR e conferência de que não há sobreposição com outra área ou com terra indígena ou unidade de conservação.",
      {critical: true, kinds: LAND_KINDS}),
  it("t_regularidade", "triagem", G_LEGAL, "CCIR, ITR e licenças em dia",
      "Regularidade fiscal e ambiental do imóvel. Pendência aqui costuma barrar a validação.",
      {kinds: LAND_KINDS}),
  it("t_licenca", "triagem", G_LEGAL, "Licença ou autorização do órgão competente",
      "Licença ambiental, de operação ou autorização do setor (ANEEL, órgão ambiental). Marque \"não se aplica\" se não existir.",
      {kinds: ["energy", "waste", "industry"]}),
  it("t_ideia", "triagem", G_TEC, "Nota de ideia do projeto (ficha de elegibilidade)",
      "Resumo de uma ou duas páginas: atividade, local, área ou capacidade, reduções esperadas e quem participa.",
      {critical: true, who: "consultor"}),
  it("t_metodologia", "triagem", G_TEC, "Padrão e metodologia escolhidos",
      "Informe o padrão (ex.: Verra VCS, Gold Standard) e a metodologia aplicável ao tipo de projeto.",
      {critical: true, who: "consultor", value: "Padrão e metodologia"}),
  it("t_historico", "triagem", G_TEC, "Série histórica de desmatamento e uso do solo",
      "Imagens de satélite e dados oficiais dos últimos 10 anos da área e da região de referência.",
      {kinds: ["redd"], who: "consultor", detect: "forest", segment: "forest"}),
  it("t_ameaca", "triagem", G_TEC, "Análise da ameaça de desmatamento",
      "Quem pressiona a área, onde e por quê. Sustenta a linha de base e a adicionalidade.",
      {kinds: ["redd"], who: "consultor"}),
  it("t_adicional", "triagem", G_TEC, "Análise preliminar de adicionalidade",
      "Por que o projeto só acontece com a receita do crédito: barreiras financeiras, tecnológicas ou legais.",
      {critical: true, who: "consultor"}),
  it("t_estimativa", "triagem", G_TEC, "Estimativa preliminar de créditos por ano (tCO₂e)",
      "Faixa de créditos esperada por ano e no total, com as premissas usadas.",
      {who: "consultor", value: "Estimativa (tCO₂e por ano)"}),
  it("t_limites", "triagem", G_TEC, "Limites do projeto e mapa (KML, shapefile ou GeoJSON)",
      "Polígono da área. O validador confere o mapa contra o CAR e as imagens de satélite.",
      {critical: true, kinds: LAND_KINDS, who: "consultor"}),
  it("t_viabilidade", "triagem", G_FIN, "Estudo de viabilidade e custo do projeto",
      "Investimento, custos de validação e verificação, prazo e receita esperada. Define se o projeto fecha a conta.",
      {who: "consultor"}),

  // ------------------------------------------------------------------ Estruturação
  it("e_pdd", "estrutura", G_TEC, "Documento de concepção do projeto (PDD)",
      "O documento central que será validado. Versão completa, com linha de base, monitoramento e salvaguardas.",
      {critical: true, who: "consultor"}),
  it("e_linha_base", "estrutura", G_TEC, "Linha de base e cenário de referência",
      "O que aconteceria sem o projeto, com dados e cálculos. É o número mais questionado na validação.",
      {critical: true, who: "consultor"}),
  it("e_monitoramento", "estrutura", G_TEC, "Plano de monitoramento",
      "Parâmetros medidos, frequência, responsáveis, equipamentos e como o dado é guardado.",
      {critical: true, who: "consultor"}),
  it("e_vazamento", "estrutura", G_TEC, "Vazamento (leakage) e permanência (reserva de buffer)",
      "Como o projeto evita só mover o problema para outro lugar e como cobre o risco de reversão.",
      {kinds: LAND_KINDS, who: "consultor"}),
  it("e_especies", "estrutura", G_TEC, "Plano de espécies, densidade de plantio e proteção contra fogo",
      "Espécies nativas, espaçamento, manutenção e brigada ou aceiros.",
      {kinds: ["arr"], who: "consultor"}),
  it("e_praticas", "estrutura", G_TEC, "Descrição das práticas de baixo carbono",
      "ILPF, pastagem, plantio direto e outras. Onde, quando e em qual área cada prática entra.",
      {kinds: ["agro"], who: "consultor"}),
  it("e_medicao", "estrutura", G_TEC, "Sistema de medição (medidor, faturas, vazão)",
      "Como a geração, o gás ou o consumo é medido, quem calibra e onde ficam os registros.",
      {kinds: ["energy", "waste", "industry"], who: "consultor"}),
  it("e_fator", "estrutura", G_TEC, "Fatores de emissão e fontes de dados",
      "Fonte de cada fator usado (ex.: fator da rede elétrica do MCTI, fatores do inventário).",
      {kinds: ["energy", "industry", "transport"], who: "consultor"}),
  it("e_inventario", "estrutura", G_TEC, "Inventário de emissões do ano-base",
      "Base da linha de base da empresa. O inventário da plataforma entra aqui.",
      {kinds: ["industry"], detect: "inventory", segment: "inventory"}),
  it("e_frota", "estrutura", G_TEC, "Cadastro da frota e consumo de combustível",
      "Veículos por placa, tipo e combustível. As viagens por GPS comprovam o uso real.",
      {kinds: ["transport"], detect: "trips", segment: "vehicle"}),
  it("e_residuos", "estrutura", G_TEC, "Caracterização dos resíduos e destinação",
      "Tipo e volume do resíduo, composição e comprovantes de destinação (MTR, CDF).",
      {kinds: ["waste"], detect: "recycling", segment: "recycling"}),
  it("e_salvaguardas", "estrutura", G_SOC, "Salvaguardas socioambientais e benefícios",
      "Riscos para comunidades e biodiversidade, como são tratados e os benefícios do projeto (ODS).",
      {critical: true, who: "consultor"}),
  it("e_consulta", "estrutura", G_SOC, "Consulta às partes interessadas, com registro",
      "Atas, listas de presença e respostas às dúvidas das comunidades vizinhas e dos moradores.",
      {critical: true, kinds: LAND_KINDS, who: "consultor"}),
  it("e_contrato_dev", "estrutura", G_FIN, "Contrato com o desenvolvedor e divisão de receita",
      "Quanto fica com o titular, com a consultoria e com a comunidade, e por quanto tempo.",
      {who: "consultor"}),

  // ------------------------------------------------------------------ Validação
  it("v_vvb", "validacao", G_REG, "Organismo de validação e verificação (VVB) contratado",
      "Contrato e proposta de um organismo acreditado pelo padrão escolhido.",
      {critical: true, who: "titular", value: "Nome do VVB"}),
  it("v_pdd_publico", "validacao", G_REG, "PDD publicado para consulta pública",
      "Comprovante da publicação e do período de comentários exigido pelo padrão.",
      {critical: true, who: "registro"}),
  it("v_comentarios", "validacao", G_SOC, "Comentários públicos e respostas",
      "Cada comentário recebido e a resposta dada. O validador confere que nada ficou sem resposta.",
      {who: "consultor"}),
  it("v_acoes", "validacao", G_REG, "Solicitações de esclarecimento e correção do VVB respondidas",
      "Lista de pendências apontadas pelo validador e a evidência de cada correção.",
      {who: "consultor"}),
  it("v_relatorio", "validacao", G_REG, "Relatório e parecer de validação",
      "Documento assinado pelo VVB dizendo que o projeto atende ao padrão.",
      {critical: true, who: "vvb"}),

  // ------------------------------------------------------------------ Registro
  it("r_conta", "registro", G_REG, "Conta no registro (Verra, Gold Standard ou outro)",
      "Titular e consultoria cadastrados no sistema do padrão.",
      {critical: true}),
  it("r_pedido", "registro", G_REG, "Pedido de registro e taxas pagas",
      "Protocolo do pedido e comprovante de pagamento das taxas.",
      {critical: true}),
  it("r_id", "registro", G_REG, "Projeto registrado: ID no padrão",
      "Número do projeto no registro, quando for aprovado.",
      {critical: true, who: "registro", value: "ID do projeto no registro"}),
  it("r_autorizacao", "registro", G_REG, "Carta de autorização do governo (se for vender no exterior)",
      "Necessária em alguns casos de venda internacional, para evitar contagem em dobro. Marque \"não se aplica\" se não for o caso.",
      {who: "consultor"}),

  // ------------------------------------------------------------------ Monitoramento
  it("m_dados", "monitoramento", G_TEC, "Dados e evidências do período de monitoramento",
      "Medições, imagens de satélite, fotos, notas fiscais e registros de campo do período.",
      {critical: true, detect: "forest", segment: "forest"}),
  it("m_relatorio", "monitoramento", G_TEC, "Relatório de monitoramento do período",
      "Cálculo das reduções ou remoções do período, com base no plano de monitoramento.",
      {critical: true, who: "consultor"}),
  it("m_calibracao", "monitoramento", G_TEC, "Calibração e manutenção dos equipamentos",
      "Certificados de calibração e registro de manutenção de medidores e sensores.",
      {kinds: ["energy", "waste", "industry"]}),
  it("m_alertas", "monitoramento", G_TEC, "Alertas de desmatamento ou fogo tratados",
      "Cada alerta de satélite e o que foi feito em campo. Mantém o histórico limpo para a verificação.",
      {kinds: ["redd", "arr"], detect: "forest", segment: "forest"}),
  it("m_campo", "monitoramento", G_TEC, "Inventário de campo (sobrevivência e crescimento)",
      "Parcelas medidas, fotos georreferenciadas e planilha de cálculo.",
      {kinds: ["arr"], who: "consultor"}),
  it("m_solo", "monitoramento", G_TEC, "Análises de solo por talhão",
      "Amostras e laudos de carbono no solo, com datas e coordenadas.",
      {kinds: ["agro"], who: "consultor"}),
  it("m_desvios", "monitoramento", G_TEC, "Desvios e mudanças no projeto",
      "Qualquer mudança em relação ao PDD precisa ser registrada e justificada.",
      {}),

  // ------------------------------------------------------------------ Verificação
  it("f_vvb", "verificacao", G_REG, "VVB da verificação contratado",
      "Pode ser o mesmo da validação, se o padrão permitir. Guarde o contrato.",
      {critical: true, value: "Nome do VVB"}),
  it("f_relatorio", "verificacao", G_REG, "Relatório de verificação",
      "Confirma as reduções ou remoções do período e o número de créditos.",
      {critical: true, who: "vvb"}),
  it("f_declaracao", "verificacao", G_REG, "Declaração de verificação assinada",
      "Documento final do VVB que acompanha o pedido de emissão.",
      {critical: true, who: "vvb"}),

  // ------------------------------------------------------------------ Emissão e venda
  it("i_pedido", "emissao", G_REG, "Pedido de emissão dos créditos",
      "Protocolo do pedido ao registro, com a declaração de verificação anexa.",
      {critical: true}),
  it("i_serie", "emissao", G_REG, "Créditos emitidos: números de série",
      "Faixa de números de série e quantidade emitida, conforme o registro.",
      {critical: true, who: "registro", value: "Faixa de números de série"}),
  it("i_buffer", "emissao", G_REG, "Reserva de permanência (buffer) aplicada",
      "Percentual retido do total para cobrir risco de reversão.",
      {kinds: LAND_KINDS, who: "registro"}),
  it("i_contrato_venda", "emissao", G_FIN, "Contrato de venda dos créditos",
      "Preço, volume, safra, forma de entrega e quem aposenta. Guarde a versão assinada.",
      {critical: true}),
  it("i_receita", "emissao", G_FIN, "Distribuição da receita conforme o contrato",
      "Comprovantes de repasse ao titular, à consultoria e às comunidades.",
      {}),
  it("i_aposentadoria", "emissao", G_REG, "Comprovante de aposentadoria pelo comprador",
      "Prova de que o crédito foi retirado do mercado e não pode ser vendido de novo.",
      {detect: "offset", segment: "inventory", who: "comprador"}),
];

const BUY_ITEMS = [
  // ------------------------------------------------------------------ Oferta e preço
  it("b_oferta", "oferta", G_FIN, "Cotação por escrito",
      "Preço por tonelada, safra, volume, moeda, validade e condições de entrega.",
      {critical: true, who: "vendedor"}),
  it("b_volume", "oferta", G_FIN, "Volume mínimo, fracionamento e tokenização",
      "Qual o lote mínimo, se dá para comprar em quilos e em qual blockchain ou custódia o crédito fica.",
      {critical: true, who: "vendedor"}),
  it("b_vendedor", "oferta", G_LEGAL, "Identificação do vendedor e poder de venda",
      "Quem vende, se é o titular ou intermediário e prova de que tem os créditos para entregar.",
      {critical: true, who: "vendedor"}),
  it("b_projeto", "oferta", G_TEC, "Projeto e safra escolhidos",
      "Nome do projeto, ID no registro e ano da safra (vintage).",
      {critical: true, who: "comprador", value: "Projeto, ID no registro e safra"}),
  // ------------------------------------------------------------------ Diligência
  it("d_registro", "diligencia", G_REG, "Projeto e créditos conferidos no registro público",
      "Abra o projeto no registro e confira o ID, o titular, o status e as emissões.",
      {critical: true, who: "comprador"}),
  it("d_serie", "diligencia", G_REG, "Números de série e prova de que não foram aposentados",
      "Os créditos ofertados precisam existir, estar disponíveis e não ter sido vendidos antes.",
      {critical: true, who: "comprador", value: "Faixa de números de série"}),
  it("d_documentos", "diligencia", G_TEC, "PDD e relatórios de validação e verificação lidos",
      "Guarde os documentos que você leu. Anote metodologia, período e quantidade verificada.",
      {critical: true, who: "vendedor"}),
  it("d_integridade", "diligencia", G_TEC, "Selo de integridade e avaliação de qualidade",
      "Se o crédito tem selo de integridade reconhecido (ex.: ICVCM CCP) e o que dizem as avaliações independentes.",
      {who: "comprador"}),
  it("d_riscos", "diligencia", G_TEC, "Adicionalidade, permanência e vazamento",
      "Os pontos que mais derrubam a qualidade de um crédito. Safra antiga pede mais atenção.",
      {who: "comprador"}),
  it("d_social", "diligencia", G_SOC, "Salvaguardas, consulta às comunidades e conflitos de terra",
      "Procure reclamações públicas, disputa fundiária e acordo de repartição de benefícios.",
      {who: "comprador"}),
  it("d_terra", "diligencia", G_LEGAL, "Titularidade da terra e regularidade ambiental",
      "Matrícula, CAR e licenças do projeto de origem.",
      {who: "vendedor"}),
  it("d_claims", "diligencia", G_LEGAL, "O que a empresa pode dizer com esse crédito",
      "Defina o texto de comunicação antes de comprar. Evite \"neutro\" ou \"carbono zero\" sem base.",
      {critical: true, who: "comprador"}),
  it("d_juridico", "diligencia", G_LEGAL, "Parecer jurídico e conformidade",
      "Conferência do vendedor, lavagem de dinheiro e regras do seu setor.",
      {who: "comprador"}),
  // ------------------------------------------------------------------ Contrato
  it("c_contrato", "contrato", G_FIN, "Contrato de compra e venda assinado",
      "Contrato com preço, volume, safra, entrega e responsabilidades.",
      {critical: true}),
  it("c_garantias", "contrato", G_FIN, "Garantias de substituição",
      "O que o vendedor faz se o crédito for invalidado ou o projeto sofrer reversão.",
      {}),
  it("c_kyc", "contrato", G_LEGAL, "Cadastro e KYC das partes",
      "Documentos das duas partes e dos signatários.",
      {}),
  it("c_fiscal", "contrato", G_FIN, "Nota fiscal ou invoice e tratamento tributário",
      "Como a compra será documentada e tributada.",
      {}),
  // ------------------------------------------------------------------ Pagamento e entrega
  it("l_pagamento", "liquidacao", G_FIN, "Pagamento realizado",
      "Comprovante do pagamento conforme o contrato.",
      {critical: true}),
  it("l_entrega", "liquidacao", G_REG, "Créditos ou tokens recebidos e conferidos",
      "Comprovante da transferência e conferência dos números de série.",
      {critical: true, who: "vendedor"}),
  // ------------------------------------------------------------------ Aposentadoria
  it("a_aposentadoria", "aposentadoria", G_REG, "Aposentadoria em nome do comprador",
      "Comprovante do registro mostrando que o crédito foi aposentado em nome da sua empresa.",
      {critical: true, who: "registro"}),
  it("a_certificado", "aposentadoria", G_REG, "Certificado de aposentadoria verificável",
      "Certificado com código de conferência. A compensação feita na plataforma gera esse certificado.",
      {critical: true, detect: "offset", segment: "inventory"}),
  it("a_comunicacao", "aposentadoria", G_LEGAL, "Texto de comunicação revisado",
      "Revisão final do que será dito em relatório, site e propaganda.",
      {}),
  it("a_relatorio", "aposentadoria", G_TEC, "Lançamento no inventário e no relatório ESG",
      "Registre a compensação no inventário do ano.",
      {detect: "inventory", segment: "inventory"}),
];

const MAX_ITEMS = 80;

function stagesFor(kind) {
  return kind === "buy" ? BUY_STAGES : ORIG_STAGES;
}

function itemApplies(item, role, kind) {
  if (item.kinds && !item.kinds.includes(kind)) return false;
  if (item.roles && !item.roles.includes(role)) return false;
  return true;
}

// Monta os itens iniciais do projeto: {itemId: {...}}, na ordem de exibição.
function buildItems(role, kind) {
  if (!ROLES.includes(role)) throw new Error("role inválido");
  if (!KINDS.includes(kind)) throw new Error("kind inválido");
  const src = kind === "buy" ? BUY_ITEMS : ORIG_ITEMS;
  const out = {};
  let order = 0;
  src.filter((i) => itemApplies(i, role, kind)).forEach((i) => {
    const {kinds, roles, ...rest} = i; // eslint-disable-line no-unused-vars
    out[i.id] = {
      ...rest,
      order: order++,
      status: "pending",
      note: "",
      assignee: "",
      dueMs: 0,
      validUntilMs: 0,
      docId: "",
      docName: "",
      sha256: "",
      docCount: 0,
      valueText: "",
      requestedMs: 0,
      requestedTo: "",
      updatedMs: 0,
    };
  });
  return out;
}

const DONE_STATUSES = ["received", "validated", "na"];

function isDone(item) {
  return !!item && DONE_STATUSES.includes(item.status);
}

// Itens críticos da etapa que ainda não estão prontos (não contam os conferidos pelo app).
function missingCritical(items, stageId) {
  return Object.values(items || {})
      .filter((i) => i.stage === stageId && i.critical && !isDone(i))
      .sort((a, b) => a.order - b.order)
      .map((i) => ({id: i.id, title: i.title}));
}

function stageIndex(stages, stageId) {
  return stages.findIndex((s) => s.id === stageId);
}

// Progresso (0..1) de uma etapa ou do projeto todo (stageId vazio).
function readiness(items, stageId) {
  const list = Object.values(items || {}).filter((i) => !stageId || i.stage === stageId);
  if (list.length === 0) return 0;
  return list.filter(isDone).length / list.length;
}

// -------------------------------------------------------------------------------- plano por projeto
const TRIAL_DAYS = 30;
const REQUEST_GRACE_DAYS = 7;
const DAY_MS = 24 * 60 * 60 * 1000;

function newPlan(nowMs) {
  return {status: "trial", trialEndsMs: nowMs + TRIAL_DAYS * DAY_MS, requestedMs: 0, activeUntilMs: 0};
}

// Resultado: {state: 'trial'|'active'|'expired', daysLeft, writable}
function planState(plan, nowMs) {
  const p = plan || {};
  if (p.status === "active") {
    if (!p.activeUntilMs || nowMs <= p.activeUntilMs) {
      return {state: "active", daysLeft: p.activeUntilMs ? Math.ceil((p.activeUntilMs - nowMs) / DAY_MS) : -1, writable: true};
    }
    return {state: "expired", daysLeft: 0, writable: false};
  }
  let until = Number(p.trialEndsMs || 0);
  if (p.status === "requested" && p.requestedMs) {
    until = Math.max(until, Number(p.requestedMs) + REQUEST_GRACE_DAYS * DAY_MS);
  }
  if (nowMs <= until) {
    return {state: "trial", daysLeft: Math.max(0, Math.ceil((until - nowMs) / DAY_MS)), writable: true};
  }
  return {state: "expired", daysLeft: 0, writable: false};
}

module.exports = {
  ROLES, KINDS, LAND_KINDS, ORIG_STAGES, BUY_STAGES, ORIG_ITEMS, BUY_ITEMS, MAX_ITEMS,
  DONE_STATUSES, TRIAL_DAYS, REQUEST_GRACE_DAYS, DAY_MS,
  stagesFor, itemApplies, buildItems, isDone, missingCritical, stageIndex, readiness,
  newPlan, planState,
};
