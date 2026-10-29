// functions/incentives_catalog.js
//
// Catálogo de incentivos e benefícios para empresas. Fonte: "Guia Empresarial
// B2Y Carbon — ESG, incentivos fiscais e recursos não reembolsáveis"
// (atualização de 20/10/2026). Fica no servidor para poder ser corrigido sem
// publicar nova versão do app — leis mudam e editais têm prazo próprio.
//
// Regra de ouro (seção 11 do guia): NÃO prometemos créditos de carbono,
// redução tributária ou recursos públicos automáticos pela adoção da
// plataforma. Nenhum texto aqui pode afirmar o contrário nem citar valores
// de editais (valores mudam; conferir sempre na fonte oficial).

"use strict";

const CATALOG_VERSION = "2026-10-20";

const LEGAL_NOTICE =
  "A B2Y Carbon apresenta uma proposta tecnológica de apoio à gestão de carbono e indicadores ambientais. " +
  "Empresas que investem em inovação, reciclagem ou serviços ambientais podem avaliar programas legais de incentivo e fomento, " +
  "sujeitos a critérios próprios. Não prometemos créditos de carbono, redução tributária ou recursos públicos automáticos pela " +
  "simples adoção da plataforma. Este conteúdo é informativo e não substitui assessoria jurídica, tributária ou de auditoria de emissões. " +
  "A legislação pode mudar e os editais têm prazos e requisitos próprios.";

const INCENTIVES = [
  {
    id: "lei_do_bem",
    category: "fiscal",
    categoryLabel: "Incentivo fiscal",
    title: "Lei do Bem — inovação tecnológica",
    summary: "Benefícios fiscais para empresas que fazem pesquisa, desenvolvimento e inovação tecnológica (PD&I).",
    legalBasis: "Lei nº 11.196/2005 (arts. 17 a 26) e Decreto nº 5.798/2006",
    benefit:
      "Exclusões adicionais sobre dispêndios elegíveis de PD&I na apuração de IRPJ/CSLL (percentuais previstos na legislação), " +
      "redução de 50% do IPI de equipamentos destinados a PD&I e depreciação/amortização aceleradas, conforme requisitos.",
    requirements: [
      "Empresa tributada pelo lucro real.",
      "Regularidade fiscal.",
      "Atividades qualificáveis de PD&I, com dispêndios comprovados.",
    ],
    notThis: [
      "Não é desconto automático por contratar o aplicativo.",
      "A licença mensal do app, sem PD&I qualificável, não gera o incentivo.",
      "Valores custeados com subvenção não reembolsável não contam como investimento próprio elegível.",
    ],
    howB2yHelps: [
      "Se a empresa executar um projeto genuíno de desenvolvimento tecnológico com apoio da B2Y (por exemplo, um método novo de cálculo de emissões da sua operação), os dispêndios do projeto podem ser examinados.",
      "Os dados e relatórios do app servem de evidência do projeto — a elegibilidade vem do projeto e dos gastos comprovados.",
    ],
    documents: [
      "Descrição do projeto de PD&I, com o desafio tecnológico e a novidade.",
      "Comprovação dos dispêndios (folha, serviços, materiais) por projeto.",
      "Certidões e comprovação de regularidade fiscal.",
      "Relatório técnico anual do projeto.",
    ],
    nextSteps: [
      "Confirmar com o contador o regime tributário (lucro real).",
      "Estruturar o projeto de PD&I e a contabilidade por projeto.",
      "Pedir um diagnóstico tributário antes de qualquer investimento.",
    ],
    links: [
      {label: "MCTI — Lei do Bem", url: "https://www.gov.br/mcti/pt-br/acompanhe-o-mcti/lei-do-bem/paginas/o-que-e-a-lei-do-bem"},
    ],
  },
  {
    id: "lir",
    category: "fiscal",
    categoryLabel: "Incentivo fiscal",
    title: "Lei de Incentivo à Reciclagem (LIR)",
    summary: "Dedução de parte do imposto de renda para quem apoia projetos de reciclagem aprovados.",
    legalBasis: "Lei nº 14.260/2021 e Decreto nº 12.106/2024, com regulamentação do Ministério do Meio Ambiente",
    benefit:
      "Pessoas jurídicas tributadas pelo lucro real podem deduzir até 1% do imposto de renda devido pelo aporte em projetos de " +
      "reciclagem admitidos na forma legal, observados o regramento e os limites.",
    requirements: [
      "Empresa tributada pelo lucro real (para quem patrocina).",
      "Aporte em projeto de reciclagem previamente aprovado e publicado.",
      "Documentação do aporte guardada para o aproveitamento fiscal.",
    ],
    notThis: [
      "Não é dinheiro dado à empresa: é apoio a projeto com benefício fiscal.",
      "Não é desconto de 1% sobre a receita nem sobre o valor do aplicativo.",
      "O pagamento do app, isoladamente, não é dedutível pela LIR.",
    ],
    howB2yHelps: [
      "Para proponentes de projetos de reciclagem: tecnologia de gestão, rastreabilidade e monitoramento (MTR e CDF como comprovante de destino), se o projeto aprovado contemplar esses serviços.",
      "Para patrocinadores: aproximar empresas e iniciativas, sem afirmar benefício fiscal pelo uso do app.",
    ],
    documents: [
      "Identificação do projeto habilitado e da sua aprovação.",
      "Comprovante do aporte realizado dentro das regras.",
      "Registros de rastreabilidade do projeto (MTR, CDF), quando aplicável.",
    ],
    nextSteps: [
      "Identificar um projeto habilitado (lista oficial do SINIR).",
      "Validar com o contador o limite de dedução e o efeito no seu caso.",
    ],
    links: [
      {label: "SINIR — Lei de Incentivo à Reciclagem", url: "https://www.sinir.gov.br/lei-de-incentivo-a-reciclagem/sobre-a-lir/"},
      {label: "Lei nº 14.260/2021", url: "https://www.planalto.gov.br/ccivil_03/_ato2019-2022/2021/lei/l14260.htm"},
      {label: "Decreto nº 12.106/2024", url: "https://www.planalto.gov.br/ccivil_03/_ato2023-2026/2024/decreto/d12106.htm"},
    ],
  },
  {
    id: "psa",
    category: "pagamento_ambiental",
    categoryLabel: "Pagamento por serviços ambientais",
    title: "Pagamento por Serviços Ambientais (PSA)",
    summary: "Remuneração por manter, recuperar ou melhorar serviços ecossistêmicos, mediante programa ou contrato elegível.",
    legalBasis: "Lei nº 14.119/2021 (Política Nacional de PSA)",
    benefit:
      "Programas e contratos podem remunerar serviços de manutenção, recuperação ou melhoria dos serviços ecossistêmicos. " +
      "A lei prevê tratamento tributário para esses pagamentos nas condições que estabelece.",
    requirements: [
      "Ser provedor elegível segundo o programa ou contrato específico.",
      "Contratos privados dependem do registro exigido em lei.",
      "Conferir regulamentação e disponibilidade de programas na sua região.",
    ],
    notThis: [
      "Não é pagamento por simplesmente possuir uma área verde sem projeto.",
      "O pagamento ao proprietário/provedor não pertence automaticamente à plataforma.",
    ],
    howB2yHelps: [
      "Monitoramento e registro ambiental da área (contorno no mapa e alerta por satélite) como evidência para projetos com remuneração contratual própria.",
    ],
    documents: [
      "Documentos de posse/propriedade da área.",
      "Contorno georreferenciado e histórico de monitoramento.",
      "Contrato ou termo do programa de PSA, quando houver.",
    ],
    nextSteps: [
      "Cadastrar a área e manter o monitoramento ativo no app.",
      "Procurar programas de PSA abertos no seu estado ou município.",
    ],
    links: [
      {label: "Lei nº 14.119/2021", url: "https://www.planalto.gov.br/ccivil_03/_ato2019-2022/2021/lei/l14119.htm"},
    ],
  },
  {
    id: "carbono",
    category: "mercado_carbono",
    categoryLabel: "Mercado de carbono",
    title: "Créditos de carbono (receita potencial)",
    summary: "Receita possível apenas com projeto que gere redução ou remoção verificada de emissões.",
    legalBasis: "Lei nº 15.042/2024 (SBCE), ainda em implementação e regulamentação",
    benefit:
      "Projetos que demonstrem redução ou remoção de emissões conforme metodologia adequada, comprovação, verificação, titularidade " +
      "e regras aplicáveis podem gerar ativos comercializáveis. Uma tonelada de CO₂ equivalente é a unidade de referência de um crédito qualificado.",
    requirements: [
      "Projeto com adicionalidade e linha de base definidas.",
      "Metodologia, monitoramento e validação/verificação por terceiro.",
      "Titularidade e registro aplicáveis.",
    ],
    notThis: [
      "Medir emissões, cadastrar uma frota ou usar o app não cria créditos negociáveis.",
      "B2Y Coin é crédito de uso interno da plataforma — não é crédito de carbono certificado.",
      "Não anunciamos valores de crédito sem projeto concreto.",
    ],
    howB2yHelps: [
      "Dados auxiliares de monitoramento para o projeto, quando o método autorizar o uso.",
      "Para compensar emissões com crédito certificado, existe o fluxo de cotação de compensação certificada (Verra, Gold Standard), com aposentadoria em registro externo.",
    ],
    documents: [
      "Documento de concepção do projeto e metodologia.",
      "Relatórios de monitoramento.",
      "Relatório de validação/verificação por organismo independente.",
    ],
    nextSteps: [
      "Só avançar se existir (ou for planejado) um projeto real de redução/remoção.",
      "Para apenas compensar, usar a Compensação certificada do app.",
    ],
    links: [
      {label: "Lei nº 15.042/2024", url: "https://www.planalto.gov.br/ccivil_03/_ato2023-2026/2024/lei/l15042.htm"},
      {label: "Ministério da Fazenda — SBCE", url: "https://www.gov.br/fazenda/pt-br/composicao/orgaos/mercado-de-carbono/sobre"},
    ],
  },
  {
    id: "fomento",
    category: "subvencao",
    categoryLabel: "Subvenção / recursos não reembolsáveis",
    title: "Fomento à inovação (FAPESP PIPE e Finep)",
    summary: "Recursos públicos para projeto de pesquisa e inovação aprovado, em regra sem devolução se cumpridas as condições.",
    legalBasis: "Lei nº 10.973/2004 e Decreto nº 9.283/2018 (subvenção); normas do PIPE-FAPESP",
    benefit:
      "Chamadas da Finep e de agentes parceiros, e o programa PIPE da FAPESP (pequenas empresas no Estado de São Paulo), podem apoiar " +
      "projetos selecionados de pesquisa e desenvolvimento, com prestação de contas e, conforme o edital, contrapartida.",
    requirements: [
      "Projeto de pesquisa tecnológica inovadora, com desafio tecnológico mensurável.",
      "PIPE: empresa de pequeno porte sediada no Estado de São Paulo e pesquisador responsável.",
      "Finep: aderência a um edital aberto no momento da candidatura.",
      "Orçamento, cronograma, equipe técnica e documentação fiscal da empresa.",
    ],
    notThis: [
      "Não é verba livre para despesas comerciais gerais.",
      "Valores são tetos por proposta aprovada, não garantias de pagamento — confira sempre o edital vigente.",
      "Em caso de descumprimento, pode haver cobrança de devolução dos recursos.",
    ],
    howB2yHelps: [
      "Parceria técnica em projetos de estimativa e verificação de emissões e integração de dados de transporte e meio ambiente.",
      "Dados do piloto na sua frota como evidência de resultado (medição antes e depois).",
    ],
    documents: [
      "CNPJ, endereço da sede, porte e faturamento.",
      "Documentação fiscal regular.",
      "Projeto de PD&I, orçamento e cronograma.",
      "Currículo da equipe técnica.",
    ],
    nextSteps: [
      "Acompanhar o PIPE-FAPESP e as chamadas da Finep e verificar prazo e regulamento antes de qualquer promessa.",
      "Estruturar um piloto com indicadores medidos antes e depois.",
    ],
    links: [
      {label: "FAPESP — PIPE", url: "https://fapesp.br/pipe/normas/"},
      {label: "Finep — Subvenção Econômica", url: "https://www.finep.gov.br/area-para-clientes-externo/subvencao-economica"},
      {label: "Finep — Oportunidades", url: "https://www.finep.gov.br/oportunidades/"},
    ],
  },
  {
    id: "ipva_eletricos",
    category: "fiscal_estadual",
    categoryLabel: "Benefício estadual",
    title: "Veículos elétricos: IPVA e benefícios estaduais",
    summary: "Isenção ou alíquota reduzida de IPVA para veículos elétricos, que varia muito de estado para estado.",
    legalBasis: "Legislação estadual de IPVA (cada estado define regras, tetos e prazos)",
    benefit:
      "Vários estados têm isenção ou alíquota reduzida de IPVA para veículos elétricos e, em alguns casos, híbridos. " +
      "As condições mudam: tetos de valor do veículo, primeiro ano apenas, tipo de motorização e quem pode pedir.",
    requirements: [
      "Veículo que se enquadre na regra do estado (tipo, valor, motorização).",
      "Conferir se o benefício vale para pessoa jurídica no seu estado.",
      "Cumprir o procedimento e os prazos da Secretaria da Fazenda.",
    ],
    notThis: [
      "Não é benefício federal nem vale em todos os estados.",
      "Não vale para qualquer veículo: muitos estados limitam por preço e tipo.",
      "Em alguns estados a regra atende só pessoa física.",
    ],
    howB2yHelps: [
      "Comparar, com os seus dados, as emissões por tipo de veículo antes de decidir eletrificar parte da frota.",
      "Medir antes e depois da troca, com prova por viagem, para demonstrar a redução.",
    ],
    documents: [
      "Nota fiscal e documento do veículo.",
      "Comprovação do enquadramento exigida pela Sefaz.",
    ],
    nextSteps: [
      "Consultar a Sefaz do seu estado sobre a regra vigente para CNPJ.",
      "Medir a frota atual para saber onde a eletrificação faria mais diferença.",
    ],
    links: [],
  },
];

// Ganhos que NÃO são incentivo público (seção 8 do guia) — mostrados à parte
// para a empresa não confundir ganho operacional com subvenção.
const VALUE_ITEMS = [
  {id: "custos", title: "Gestão de custos", text: "Indicadores por veículo e período ajudam a achar oportunidades de reduzir combustível e desperdício. É ganho operacional potencial: depende de ações concretas e de medição antes e depois."},
  {id: "relatorios", title: "Relatórios ESG", text: "O app ajuda a organizar evidências para inventário de GEE, metas internas e questionários de clientes. Sozinho, ele não torna o relatório auditado nem conforme ao GHG Protocol."},
  {id: "contratos", title: "Compras e contratos", text: "Dados ambientais com prova ajudam a responder exigências de contratantes. Não há garantia de vencer licitações ou contratos pelo uso do app."},
  {id: "regulatorio", title: "Informação regulatória", text: "Dados organizados facilitam auditorias e compromissos climáticos, desde que haja padrão adequado, governança e verificação."},
];


// Por que medir: obrigações e exigências reais que tornam o inventário de
// emissões uma necessidade — e a base para qualquer incentivo ou meta.
const WHY_MEASURE = [
  {
    id: "sbce",
    title: "Mercado regulado de carbono (SBCE)",
    text:
      "A Lei nº 15.042/2024 criou o mercado regulado de carbono. Operadores acima de 10 mil tCO₂e por ano entram nas obrigações de " +
      "monitoramento, relato e verificação; acima de 25 mil há obrigações adicionais, como plano de monitoramento. A regra mira " +
      "instalações e depende de regulamentação em andamento — confirme com especialista se a sua operação é alcançada.",
    link: {label: "Lei nº 15.042/2024", url: "https://www.planalto.gov.br/ccivil_03/_ato2023-2026/2024/lei/l15042.htm"},
  },
  {
    id: "ghg",
    title: "Inventário no padrão GHG Protocol",
    text:
      "O Programa Brasileiro GHG Protocol mantém um registro público de inventários, com selos Bronze, Prata e Ouro conforme a " +
      "completude (Escopos 1 e 2) e a verificação por organismo acreditado. A frota da empresa é Escopo 1 (combustão móvel): o " +
      "app organiza esse dado, mas o selo depende de adesão ao programa e, no Ouro, de verificação independente.",
    link: {label: "Programa Brasileiro GHG Protocol (FGVces)", url: "https://eaesp.fgv.br/sites/default/files/uploads/FGVces/PROJETOS/Programa%20Brasileiro%20GHG%20Protocol/ghg_info_2026.pdf"},
  },
  {
    id: "cadeia",
    title: "Exigência de clientes e da cadeia",
    text:
      "Grandes contratantes, bancos e exportadores pedem dados de emissões dos fornecedores em questionários e processos de " +
      "contratação. Quem já mede, com prova por viagem, responde com números em vez de estimativas.",
    link: null,
  },
];

module.exports = {CATALOG_VERSION, LEGAL_NOTICE, INCENTIVES, VALUE_ITEMS, WHY_MEASURE};
