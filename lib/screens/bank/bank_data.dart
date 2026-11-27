// lib/screens/bank/bank_data.dart
//
// Dados e regras da jornada "Banco" (Extrato de Carbono).
//
// O que é: modelos, categorias, cores e o cálculo local de apoio. A tela chama a demonstração
// pública da API para bancos; se ela não responder, calcula aqui com os mesmos valores
// ILUSTRATIVOS do ambiente de testes e avisa na tela.
// O que NÃO é: dado real de conta bancária. Nada é lido de banco nenhum e nada é gravado.

import 'package:flutter/material.dart';

const String kBankDemoUrl =
    'https://southamerica-east1-b2y-carbon-app.cloudfunctions.net/partnerApi/v1/demo/statements';
const String kBankCertUrl =
    'https://appcarbon.com.br/certificado/?c=B2Y-DEMO-7K4Q-92XM';
const String kBankSiteUrl = 'https://appcarbon.com.br/bancos/';

// Paleta da jornada.
const Color kBankBg = Color(0xFF0B0F14);
const Color kBankSurface = Color(0xFF141A21);
const Color kBankSurface2 = Color(0xFF1B232C);
const Color kBankMint = Color(0xFF3DF5A8);
const Color kBankCyan = Color(0xFF35D0FF);
const Color kBankAmber = Color(0xFFFFC857);
const Color kBankDanger = Color(0xFFFF6B6B);

double bankRound6(double v) => (v * 1000000).round() / 1000000;

class BankPurchase {
  final String id;
  final String label;
  final int mcc;
  final String channel;
  final double amount;
  final DateTime date;

  const BankPurchase({
    required this.id,
    required this.label,
    required this.mcc,
    required this.channel,
    required this.amount,
    required this.date,
  });

  String get category => bankCategoryOf(mcc);

  // Pix para pessoa física fica fora do escopo do extrato.
  bool get inScope => channel != 'pix_pf';

  // Valor ILUSTRATIVO (ambiente de testes): gasto x fator da categoria.
  double get kg =>
      inScope ? bankRound6(amount * (kBankSandboxFactors[category] ?? 0.1)) : 0;
}

class BankCat {
  final String id;
  final double kg;
  const BankCat(this.id, this.kg);
}

class BankTip {
  final String categoryId;
  final String text;
  const BankTip(this.categoryId, this.text);
}

class BankBudget {
  final double limitKg;
  final double usedKg;
  final double usedPercent;
  final String status; // dentro | atencao | estourou
  const BankBudget(this.limitKg, this.usedKg, this.usedPercent, this.status);
}

class BankCmp {
  final double previousKg;
  final double deltaKg;
  final double? deltaPercent;
  final String direction; // subiu | caiu | igual
  const BankCmp(this.previousKg, this.deltaKg, this.deltaPercent, this.direction);
}

class BankStatement {
  final double totalKg;
  final List<BankCat> categories;
  final List<BankTip> insights;
  final int suggestedOffsetKg;
  final int pixPfExcluded;
  final String source;
  const BankStatement({
    required this.totalKg,
    required this.categories,
    required this.insights,
    required this.suggestedOffsetKg,
    required this.pixPfExcluded,
    required this.source,
  });
}

class BankCatMeta {
  final String name;
  final IconData icon;
  final Color color;
  const BankCatMeta(this.name, this.icon, this.color);
}

const Map<String, BankCatMeta> kBankCatMeta = {
  'combustivel': BankCatMeta(
      'Combustível', Icons.local_gas_station_rounded, Color(0xFFFF9F43)),
  'transporte_aereo': BankCatMeta(
      'Transporte aéreo', Icons.flight_takeoff_rounded, Color(0xFF7AA2FF)),
  'transporte_terrestre': BankCatMeta('Transporte terrestre',
      Icons.directions_bus_filled_rounded, Color(0xFF35D0FF)),
  'alimentacao': BankCatMeta(
      'Supermercado', Icons.shopping_basket_rounded, Color(0xFF3DF5A8)),
  'restaurantes':
      BankCatMeta('Restaurantes', Icons.restaurant_rounded, Color(0xFFFF7AA8)),
  'hospedagem':
      BankCatMeta('Hospedagem', Icons.hotel_rounded, Color(0xFFB388FF)),
  'energia_servicos': BankCatMeta(
      'Energia e serviços públicos', Icons.bolt_rounded, Color(0xFFFFD84D)),
  'varejo': BankCatMeta('Varejo', Icons.storefront_rounded, Color(0xFF4DD6C1)),
  'servicos': BankCatMeta('Serviços', Icons.work_rounded, Color(0xFF9AA7B4)),
  'outros': BankCatMeta('Outros', Icons.category_rounded, Color(0xFF9AA7B4)),
};

BankCatMeta bankMetaOf(String id) =>
    kBankCatMeta[id] ?? kBankCatMeta['outros']!;

// Valores ILUSTRATIVOS, os mesmos do ambiente de testes da API. Não são dado de referência.
const Map<String, double> kBankSandboxFactors = {
  'combustivel': 0.5,
  'transporte_aereo': 0.4,
  'transporte_terrestre': 0.2,
  'alimentacao': 0.25,
  'restaurantes': 0.15,
  'hospedagem': 0.1,
  'energia_servicos': 0.3,
  'varejo': 0.12,
  'servicos': 0.05,
  'outros': 0.1,
};

// Dicas qualitativas, sem números prometidos.
const Map<String, String> kBankTips = {
  'combustivel':
      'Agrupar trajetos, manter os pneus calibrados e, quando der, usar transporte coletivo ou carona costuma reduzir o combustível usado.',
  'transporte_aereo':
      'Voos diretos e menos viagens curtas por avião tendem a emitir menos. Para reuniões, vale avaliar a opção remota.',
  'transporte_terrestre':
      'Trocar parte das corridas por transporte coletivo, bicicleta ou caminhada reduz a emissão do deslocamento.',
  'alimentacao':
      'Planejar as compras para evitar desperdício de comida ajuda, porque o alimento jogado fora carrega a pegada de quem o produziu.',
  'restaurantes':
      'Pratos com menos carne vermelha e porções que não sobram costumam ter pegada menor.',
  'hospedagem':
      'Hospedagens que informam práticas de energia e água, e estadias mais longas em menos destinos, ajudam a reduzir.',
  'energia_servicos':
      'Reduzir o consumo nos horários de pico e revisar equipamentos antigos costuma baixar a conta e a emissão.',
  'varejo':
      'Comprar menos e escolher itens duráveis ou de segunda mão reduz a pegada do consumo.',
  'servicos':
      'Serviços têm pegada menor por real gasto; foque nas categorias maiores do extrato.',
  'outros':
      'Revise as compras sem categoria definida: elas podem esconder gastos de maior pegada.',
};

class BankPurchaseType {
  final String label;
  final int mcc;
  final IconData icon;
  const BankPurchaseType(this.label, this.mcc, this.icon);
}

const List<BankPurchaseType> kBankPurchaseTypes = [
  BankPurchaseType('Combustível', 5541, Icons.local_gas_station_rounded),
  BankPurchaseType('Supermercado', 5411, Icons.shopping_basket_rounded),
  BankPurchaseType('Restaurante', 5812, Icons.restaurant_rounded),
  BankPurchaseType('Passagem aérea', 4511, Icons.flight_takeoff_rounded),
  BankPurchaseType('Hotel', 7011, Icons.hotel_rounded),
  BankPurchaseType('Transporte por app', 4121, Icons.local_taxi_rounded),
  BankPurchaseType('Conta de energia', 4900, Icons.bolt_rounded),
  BankPurchaseType('Loja de departamentos', 5311, Icons.storefront_rounded),
  BankPurchaseType('Serviços', 7399, Icons.work_rounded),
];

const Map<String, String> kBankChannelNames = {
  'card_debit': 'Débito',
  'card_credit': 'Crédito',
  'pix_pj': 'Pix empresa',
  'pix_pf': 'Pix pessoa',
};

const Map<String, String> kBankChannelTags = {
  'card_debit': 'COMPRA NO DÉBITO',
  'card_credit': 'COMPRA NO CRÉDITO',
  'pix_pj': 'PIX PARA EMPRESA',
  'pix_pf': 'PIX PARA PESSOA',
};

String bankCategoryOf(int m) {
  if ((m >= 3000 && m <= 3299) || m == 4511 || m == 4582) {
    return 'transporte_aereo';
  }
  if ((m >= 3500 && m <= 3999) || m == 7011 || m == 7012) return 'hospedagem';
  if (const [4011, 4111, 4112, 4121, 4131, 4784, 7512, 7513].contains(m)) {
    return 'transporte_terrestre';
  }
  if (m == 5541 || m == 5542 || m == 5983) return 'combustivel';
  if (const [5411, 5422, 5441, 5451, 5462, 5499].contains(m)) {
    return 'alimentacao';
  }
  if (const [5811, 5812, 5813, 5814].contains(m)) return 'restaurantes';
  if (m == 4900 || m == 4814 || m == 4899) return 'energia_servicos';
  if ((m >= 7200 && m <= 7999) ||
      (m >= 8000 && m <= 8999) ||
      m == 6300 ||
      m == 6411) {
    return 'servicos';
  }
  if (m >= 5000 && m <= 5999) return 'varejo';
  return 'outros';
}

String bankStatusLabel(String status) {
  switch (status) {
    case 'estourou':
      return 'Acima da meta';
    case 'atencao':
      return 'Perto do limite';
    default:
      return 'Dentro da meta';
  }
}

Color bankStatusColor(String? status) {
  switch (status) {
    case 'estourou':
      return kBankDanger;
    case 'atencao':
      return kBankAmber;
    case 'dentro':
      return kBankMint;
    default:
      return kBankCyan;
  }
}

String _two(int n) => n < 10 ? '0$n' : '$n';

String bankDayLabel(DateTime d) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(d.year, d.month, d.day);
  final diff = today.difference(day).inDays;
  if (diff == 0) return 'Hoje';
  if (diff == 1) return 'Ontem';
  return '${_two(d.day)}/${_two(d.month)}/${d.year}';
}
