"use strict";

// Guias por setor: o que a empresa precisa levantar para montar o inventário.
// SÓ orientação (quais categorias pesam, quais dados e documentos coletar e de
// onde vêm os fatores). Nenhum número de emissão é inventado aqui: fatores entram
// pela biblioteca de referência (validada) ou pelo fator do fornecedor/laudo.
//
// relevance: "core" = costuma pesar no total do setor; "common" = existe na maioria
// das empresas do setor; "check" = verificar se se aplica.

const G = {
  eletricidade: {category: "s2_localizacao", relevance: "core", collect: "Consumo mensal de energia elétrica (kWh) por unidade", documents: "Fatura da distribuidora ou medição do mercado livre", factorFrom: "Fator médio do SIN (MCTI), por ano"},
  eletricidadeEscolha: {category: "s2_escolha", relevance: "check", collect: "Energia comprada por contrato específico (I-REC, geração própria, mercado livre incentivado)", documents: "Contrato e certificado de origem", factorFrom: "Fator do fornecedor ou do certificado, com o documento"},
  estacionaria: {category: "s1_estacionaria", relevance: "core", collect: "Combustível queimado em caldeiras, fornos, geradores e empilhadeiras, por tipo (litros, m³, kg)", documents: "Nota fiscal de compra, leitura de medidor, controle de estoque", factorFrom: "Programa Brasileiro GHG Protocol / inventário nacional (IPCC), por combustível"},
  movel: {category: "s1_movel", relevance: "common", collect: "Combustível da frota própria por tipo (litros) ou distância por veículo", documents: "Notas de abastecimento, cartão de combustível, telemetria", factorFrom: "Programa Brasileiro GHG Protocol; separar CO2 biogênico de etanol e biodiesel"},
  fugitivas: {category: "s1_fugitivas", relevance: "common", collect: "Recargas de gases refrigerantes e extintores (kg por gás), vazamentos de gás natural/GLP", documents: "Ordem de serviço da manutenção, nota do fornecedor do gás", factorFrom: "Potencial de aquecimento (GWP) do gás pela tabela IPCC adotada; registrar AR5 ou AR6"},
  processos: {category: "s1_processos", relevance: "core", collect: "Quantidade de matéria-prima ou produto que gera emissão no processo (t)", documents: "Relatório de produção, balanço de massa, laudo de composição", factorFrom: "Diretrizes IPCC 2006/2019 do setor ou fator medido pela própria planta, com metodologia"},
  residuos: {category: "s3_residuos", relevance: "common", collect: "Resíduos por destino (aterro, reciclagem, incineração, compostagem) em toneladas", documents: "MTR e CDF dos transportadores e destinos", factorFrom: "Programa Brasileiro GHG Protocol / literatura por destino"},
  viagens: {category: "s3_viagens", relevance: "common", collect: "Viagens aéreas e terrestres (trecho, distância ou gasto)", documents: "Relatório da agência de viagens, reembolsos", factorFrom: "Programa Brasileiro GHG Protocol / DEFRA, por modal"},
  deslocamento: {category: "s3_deslocamento", relevance: "common", collect: "Deslocamento de colaboradores (modal, distância, dias) por pesquisa interna", documents: "Pesquisa com colaboradores, vale-transporte", factorFrom: "Programa Brasileiro GHG Protocol, por modal"},
  compras: {category: "s3_bens_servicos", relevance: "core", collect: "Principais insumos comprados (quantidade em kg/t ou gasto) e fornecedor", documents: "Notas de compra, declaração de pegada do fornecedor (EPD/ACV)", factorFrom: "Dado do fornecedor primeiro; base de ACV licenciada (ex.: ecoinvent) ou fator por gasto como último recurso, sinalizado"},
  entrada: {category: "s3_transporte_entrada", relevance: "common", collect: "Frete de insumos: toneladas, distância e modal (t·km)", documents: "CT-e, contrato de transporte", factorFrom: "Programa Brasileiro GHG Protocol, por modal"},
  saida: {category: "s3_transporte_saida", relevance: "common", collect: "Frete de produtos vendidos: toneladas, distância e modal (t·km)", documents: "CT-e, relatório da transportadora", factorFrom: "Programa Brasileiro GHG Protocol, por modal"},
  usoProdutos: {category: "s3_uso_produtos", relevance: "check", collect: "Energia ou combustível consumido pelo produto durante a vida útil e unidades vendidas", documents: "Ficha técnica do produto, volume de vendas", factorFrom: "Cenário de uso documentado + fator de energia/combustível"},
  fimVida: {category: "s3_fim_vida", relevance: "check", collect: "Massa dos produtos e embalagens vendidos por destino final (reciclagem, aterro)", documents: "Volume de vendas, ficha de materiais, taxa de reciclagem do setor", factorFrom: "Cenário de destino documentado + fator por destino"},
};

const pick = (...items) => items.map(([key, overrides]) => ({...G[key], ...(overrides || {})}));

const SECTORS = [
  {
    id: "metalurgia", name: "Metalurgia e siderurgia (alumínio, aço, fundição)",
    summary: "Costuma concentrar emissões em energia elétrica, combustão em fornos e processo de redução.",
    items: pick(
        ["eletricidade", {collect: "Consumo mensal de energia elétrica (kWh) por unidade, separando fornos elétricos e laminação"}],
        ["estacionaria", {collect: "Gás natural, GLP, óleo e carvão queimados em fornos, tratamento térmico e caldeiras"}],
        ["processos", {collect: "Consumo de ânodos de carbono, coque/carvão como redutor, calcário e cal; no alumínio, registrar também gases fluorados do processo (PFC) medidos pela planta", documents: "Relatório de produção, balanço de massa, medição de PFC pela planta", factorFrom: "Diretrizes IPCC do setor de metais ou medição da planta"}],
        ["fugitivas"], ["compras", {collect: "Matéria-prima principal (bauxita/alumina, sucata, minério, ligas), insumos e embalagens"}],
        ["entrada"], ["saida"], ["residuos"], ["fimVida", {collect: "Produto reciclável: taxa de reciclagem informada e massa vendida"}], ["viagens"], ["deslocamento"]),
  },
  {
    id: "quimica", name: "Química e petroquímica",
    summary: "Processo químico e combustão pesam; atenção a gases de alto potencial de aquecimento.",
    items: pick(["estacionaria"], ["processos", {collect: "Produção por rota química (ex.: amônia, ácido nítrico, cal, soda) e gases emitidos no processo"}], ["eletricidade"], ["fugitivas"], ["compras"], ["entrada"], ["saida"], ["residuos"], ["usoProdutos"], ["fimVida"], ["viagens"], ["deslocamento"]),
  },
  {
    id: "alimentos", name: "Alimentos e bebidas",
    summary: "Escopo 3 de agropecuária e embalagem costuma superar o das fábricas.",
    items: pick(["eletricidade"], ["estacionaria", {collect: "Combustível de caldeiras e secadores (inclui biomassa, que é biogênica e deve ser reportada à parte)"}], ["fugitivas", {collect: "Gases refrigerantes de câmaras frias e sistemas de refrigeração industrial"}], ["compras", {collect: "Matérias-primas agrícolas e embalagens (vidro, alumínio, PET, papel)"}], ["entrada"], ["saida"], ["residuos", {collect: "Resíduos orgânicos, efluentes e embalagens, por destino"}], ["movel"], ["fimVida", {collect: "Embalagens colocadas no mercado por material"}], ["viagens"], ["deslocamento"]),
  },
  {
    id: "embalagens", name: "Embalagens e plásticos",
    summary: "Pesam resina e energia; vale cobrar do fornecedor a pegada do material.",
    items: pick(["eletricidade"], ["estacionaria"], ["compras", {collect: "Resinas, alumínio, papel, vidro e tintas (t por material)"}], ["processos"], ["entrada"], ["saida"], ["residuos"], ["fimVida", {collect: "Massa de embalagens vendidas por material e taxa de reciclagem do mercado atendido"}], ["fugitivas"], ["viagens"], ["deslocamento"]),
  },
  {
    id: "cimento_vidro", name: "Cimento, cerâmica, cal e vidro",
    summary: "Emissão de processo (descarbonatação) e fornos concentram o inventário.",
    items: pick(["processos", {collect: "Produção de clínquer, cal, vidro ou cerâmica e teor de carbonatos nas matérias-primas", documents: "Relatório de produção, análise química da matéria-prima", factorFrom: "Diretrizes IPCC 2006/2019 (minerais) ou análise da própria planta"}], ["estacionaria", {collect: "Combustíveis de forno, incluindo coprocessamento (fração fóssil e biogênica separadas)"}], ["eletricidade"], ["compras"], ["entrada"], ["saida"], ["residuos"], ["movel"], ["viagens"], ["deslocamento"]),
  },
  {
    id: "papel_celulose", name: "Papel, celulose e madeira",
    summary: "Biomassa é a maior fonte de combustão e precisa ser separada (CO2 biogênico).",
    items: pick(["estacionaria", {collect: "Licor negro, cavaco, óleo e gás natural em caldeiras e fornos de cal; biogênico reportado à parte"}], ["eletricidade"], ["processos"], ["compras"], ["entrada", {collect: "Transporte de madeira e insumos (t·km)"}], ["saida"], ["residuos"], ["movel"], ["viagens"], ["deslocamento"]),
  },
  {
    id: "agro", name: "Agropecuária e agroindústria",
    summary: "Metano, óxido nitroso e uso do solo dominam; use as diretrizes do IPCC e dados de manejo.",
    items: pick(["processos", {collect: "Rebanho por categoria, manejo de dejetos, fertilizantes nitrogenados (t), calagem e área cultivada", documents: "Cadastro do rebanho, notas de insumos, caderno de campo", factorFrom: "Diretrizes IPCC (agricultura e pecuária) e fatores nacionais"}], ["movel", {collect: "Diesel de máquinas e implementos"}], ["estacionaria"], ["eletricidade", {collect: "Energia elétrica, incluindo irrigação"}], ["compras", {collect: "Fertilizantes, defensivos, ração e sementes"}], ["entrada"], ["saida"], ["residuos"], ["fugitivas"]),
  },
  {
    id: "mineracao", name: "Mineração",
    summary: "Diesel de frota pesada e explosivos pesam; eletricidade vem de beneficiamento.",
    items: pick(["movel", {collect: "Diesel de frota fora de estrada e equipamentos de lavra"}], ["estacionaria"], ["processos", {collect: "Explosivos (t) e processos de beneficiamento com emissão própria"}], ["eletricidade"], ["fugitivas", {collect: "Metano de minas (carvão) e gases refrigerantes"}], ["compras"], ["entrada"], ["saida"], ["residuos"], ["viagens"], ["deslocamento"]),
  },
  {
    id: "energia", name: "Energia, utilities e saneamento",
    summary: "Combustão para geração e perdas de rede definem o perfil; saneamento tem metano de tratamento.",
    items: pick(["estacionaria", {collect: "Combustível de usinas térmicas e geradores"}], ["fugitivas", {collect: "Perdas de gás natural, SF6 de subestações e gases refrigerantes"}], ["processos", {collect: "Tratamento de esgoto e lodo (volume, DBO), quando aplicável"}], ["eletricidade", {collect: "Consumo próprio e perdas técnicas de rede, quando aplicável"}], ["movel"], ["compras"], ["residuos"], ["viagens"], ["deslocamento"]),
  },
  {
    id: "transporte", name: "Transporte e logística",
    summary: "Combustível da frota domina; terceirizados entram no escopo 3.",
    items: pick(["movel", {collect: "Combustível por tipo e por veículo da frota própria (litros) e quilometragem"}], ["entrada", {collect: "Subcontratados: t·km ou gasto por modal"}], ["estacionaria"], ["eletricidade", {collect: "Energia de armazéns, terminais e recarga de veículos elétricos"}], ["fugitivas", {collect: "Gases refrigerantes de caminhões frigoríficos e câmaras"}], ["compras"], ["residuos"], ["viagens"], ["deslocamento"]),
  },
  {
    id: "varejo", name: "Varejo, atacado e distribuição",
    summary: "Energia de lojas e refrigeração, mais logística e produtos vendidos no escopo 3.",
    items: pick(["eletricidade", {collect: "Consumo por loja e centro de distribuição"}], ["fugitivas", {collect: "Recargas de gases refrigerantes por loja"}], ["movel"], ["entrada"], ["saida"], ["compras", {collect: "Produtos revendidos por categoria (kg ou gasto)"}], ["residuos"], ["usoProdutos"], ["fimVida"], ["viagens"], ["deslocamento"]),
  },
  {
    id: "construcao", name: "Construção civil e incorporação",
    summary: "Materiais (cimento, aço) e máquinas pesam; obra e sede devem ser separadas.",
    items: pick(["compras", {collect: "Cimento, aço, concreto, vidro e cerâmica comprados por obra (t)"}], ["movel", {collect: "Diesel de máquinas e equipamentos de obra"}], ["estacionaria", {collect: "Geradores de canteiro"}], ["eletricidade"], ["entrada"], ["residuos", {collect: "Resíduos de construção por classe e destino (MTR)"}], ["viagens"], ["deslocamento"], ["usoProdutos", {collect: "Energia operacional da edificação entregue, quando fizer parte do escopo"}]),
  },
  {
    id: "saude", name: "Saúde e hospitais",
    summary: "Energia, gases anestésicos e refrigerantes, e resíduos de serviços de saúde.",
    items: pick(["eletricidade"], ["estacionaria", {collect: "Caldeiras, geradores e esterilização"}], ["fugitivas", {collect: "Gases anestésicos, refrigerantes e extintores"}], ["residuos", {collect: "Resíduos de serviços de saúde por grupo e destino"}], ["compras"], ["movel"], ["viagens"], ["deslocamento"]),
  },
  {
    id: "tecnologia", name: "Tecnologia, serviços e escritórios",
    summary: "Energia (inclui data centers) e escopo 3 de compras e deslocamento dominam.",
    items: pick(["eletricidade", {collect: "Consumo de escritórios e data centers; nuvem contratada entra em compras"}], ["eletricidadeEscolha"], ["viagens"], ["deslocamento", {collect: "Deslocamento e trabalho remoto (dias e modal)"}], ["compras", {collect: "Equipamentos, serviços de nuvem e terceirizados (gasto ou kg)"}], ["fugitivas"], ["residuos"], ["movel"]),
  },
  {
    id: "textil_auto", name: "Têxtil, automotivo e bens duráveis",
    summary: "Insumos comprados e uso do produto costumam ser o maior escopo 3.",
    items: pick(["compras", {collect: "Fibras, aço, plásticos, borracha, componentes (t por material)"}], ["eletricidade"], ["estacionaria"], ["processos"], ["entrada"], ["saida"], ["usoProdutos", {collect: "Energia ou combustível usado pelo produto na vida útil e unidades vendidas"}], ["fimVida"], ["residuos"], ["fugitivas"], ["viagens"], ["deslocamento"]),
  },
  {
    id: "outros", name: "Outro setor",
    summary: "Roteiro geral: comece por energia e combustíveis e avance para o escopo 3.",
    items: pick(["eletricidade"], ["estacionaria"], ["movel"], ["fugitivas"], ["processos"], ["compras"], ["entrada"], ["saida"], ["residuos"], ["viagens"], ["deslocamento"], ["usoProdutos"], ["fimVida"]),
  },
];

function listSectorGuides(categoryScope) {
  return SECTORS.map((s) => ({
    id: s.id,
    name: s.name,
    summary: s.summary,
    items: s.items.map((i) => ({...i, scope: categoryScope[i.category]})),
  }));
}

module.exports = {SECTORS, listSectorGuides};
