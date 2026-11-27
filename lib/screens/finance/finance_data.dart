// lib/screens/finance/finance_data.dart
//
// Dados da jornada "Financiamento sustentável": as linhas de crédito verde e o checklist de
// provas que o analista de crédito do banco costuma pedir.
//
// Regra de ouro: a B2Y organiza e pré-confere as provas. NÃO audita, NÃO certifica e NÃO aprova
// crédito; quem decide é o banco. Item "detectado" vem de dados que já estão no app; item
// "declarado" é autodeclaração da pessoa e o banco pode pedir o documento.

import 'package:flutter/material.dart';

// Paleta própria da jornada (verde-azulado sobre grafite), no mesmo clima da jornada Banco.
const Color kFinBg = Color(0xFF0B0F14);
const Color kFinSurface = Color(0xFF141A21);
const Color kFinSurface2 = Color(0xFF1B232C);
const Color kFinMint = Color(0xFF3DF5A8);
const Color kFinCyan = Color(0xFF35D0FF);
const Color kFinAmber = Color(0xFFFFC857);
const Color kFinViolet = Color(0xFFB69CFF);

/// WhatsApp comercial para o pedido de análise (só dígitos, com 55). Troque aqui se mudar.
const String kFinanceWhatsapp = '5511982323459';

enum FinLine { rural, fleet, industry, esg }

class FinLineMeta {
  final FinLine line;
  final String label;
  final String short;
  final String blurb;
  final IconData icon;
  final Color color;
  const FinLineMeta(this.line, this.label, this.short, this.blurb, this.icon, this.color);
}

const List<FinLineMeta> kFinLines = <FinLineMeta>[
  FinLineMeta(
      FinLine.rural,
      'Crédito rural e área de mata',
      'Rural e mata',
      'Escritura, satélite sem alertas, CAR e laudos para crédito rural e CPR verde.',
      Icons.forest_rounded,
      kFinMint),
  FinLineMeta(
      FinLine.fleet,
      'Frota e energia limpa',
      'Frota e energia',
      'GPS, veículos elétricos e CO₂ evitado para financiar frota e carregadores.',
      Icons.electric_car_rounded,
      kFinCyan),
  FinLineMeta(
      FinLine.industry,
      'Indústria e obras',
      'Indústria e obras',
      'Inventário, notas fiscais, reciclagem e licenças para projetos industriais e obras.',
      Icons.factory_rounded,
      kFinAmber),
  FinLineMeta(
      FinLine.esg,
      'Capital de giro verde (ESG)',
      'Capital de giro ESG',
      'Inventário por escopo, meta, verificação independente e compensação certificada.',
      Icons.verified_rounded,
      kFinViolet),
];

FinLineMeta finMeta(FinLine l) => kFinLines.firstWhere((m) => m.line == l);

/// Como o app consegue conferir um item sozinho (nulo = só a pessoa sabe).
enum FinDetect { forest, trips, recycling, inventory, offset }

class FinItem {
  final String id;
  final FinLine line;
  final String title;
  final String help;
  final IconData icon;

  /// Jornada do app onde o item é feito (chave do SegmentCatalog).
  final String? segment;
  final FinDetect? detect;

  const FinItem({
    required this.id,
    required this.line,
    required this.title,
    required this.help,
    required this.icon,
    this.segment,
    this.detect,
  });
}

const List<FinItem> kFinItems = <FinItem>[
  // ---- Crédito rural e área de mata
  FinItem(
      id: 'rural_area',
      line: FinLine.rural,
      title: 'Área de mata cadastrada',
      help: 'Cadastre a área com escritura ou posse. A escritura fica em análise humana.',
      icon: Icons.landscape_rounded,
      segment: 'forest',
      detect: FinDetect.forest),
  FinItem(
      id: 'rural_sat',
      line: FinLine.rural,
      title: 'Monitoramento por satélite ativo',
      help: 'As áreas cadastradas são checadas por satélite e guardam o histórico de alertas.',
      icon: Icons.satellite_alt_rounded,
      segment: 'forest',
      detect: FinDetect.forest),
  FinItem(
      id: 'rural_car',
      line: FinLine.rural,
      title: 'CAR e matrícula do imóvel',
      help: 'Documento fora do app. Marque quando estiver com os arquivos em mãos.',
      icon: Icons.description_rounded),
  FinItem(
      id: 'rural_laudo',
      line: FinLine.rural,
      title: 'Laudo ambiental ou de cobertura vegetal',
      help: 'Laudo de profissional habilitado. O banco costuma pedir com ART.',
      icon: Icons.assignment_turned_in_rounded),
  // ---- Frota e energia limpa
  FinItem(
      id: 'fleet_gps',
      line: FinLine.fleet,
      title: 'Viagens monitoradas por GPS',
      help: 'Histórico real de uso da frota, base do CO₂ evitado.',
      icon: Icons.route_rounded,
      segment: 'vehicle',
      detect: FinDetect.trips),
  FinItem(
      id: 'fleet_ev',
      line: FinLine.fleet,
      title: 'Veículos elétricos ou de baixa emissão',
      help: 'Cadastre os veículos na jornada de frota e confira o documento de cada um.',
      icon: Icons.ev_station_rounded,
      segment: 'vehicle'),
  FinItem(
      id: 'fleet_doc',
      line: FinLine.fleet,
      title: 'Proposta ou nota do veículo e do carregador',
      help: 'O bem que será financiado, com valor e fornecedor.',
      icon: Icons.receipt_long_rounded),
  // ---- Indústria e obras
  FinItem(
      id: 'ind_inv',
      line: FinLine.industry,
      title: 'Inventário de emissões do ano',
      help: 'Emissões por escopo, com evidências e trilha de auditoria.',
      icon: Icons.fact_check_rounded,
      segment: 'inventory',
      detect: FinDetect.inventory),
  FinItem(
      id: 'ind_nf',
      line: FinLine.industry,
      title: 'Notas fiscais de materiais e insumos',
      help: 'Importe as notas na jornada de obras para medir o carbono dos materiais.',
      icon: Icons.inventory_2_rounded,
      segment: 'construction'),
  FinItem(
      id: 'ind_rec',
      line: FinLine.industry,
      title: 'Comprovantes de reciclagem aprovados',
      help: 'MTR, CDF ou nota conferidos pela análise.',
      icon: Icons.recycling_rounded,
      segment: 'recycling',
      detect: FinDetect.recycling),
  FinItem(
      id: 'ind_lic',
      line: FinLine.industry,
      title: 'Licença de operação ou alvará ambiental',
      help: 'Documento do órgão ambiental, dentro da validade.',
      icon: Icons.badge_rounded),
  // ---- Capital de giro verde (ESG)
  FinItem(
      id: 'esg_inv',
      line: FinLine.esg,
      title: 'Inventário por escopo (1, 2 e 3)',
      help: 'Base de qualquer meta ou título ligado a sustentabilidade.',
      icon: Icons.stacked_bar_chart_rounded,
      segment: 'inventory',
      detect: FinDetect.inventory),
  FinItem(
      id: 'esg_meta',
      line: FinLine.esg,
      title: 'Meta de redução de emissões definida',
      help: 'Meta com prazo e ano-base, aprovada pela diretoria.',
      icon: Icons.flag_rounded,
      segment: 'inventory'),
  FinItem(
      id: 'esg_ver',
      line: FinLine.esg,
      title: 'Verificação independente (ISO 14064-3)',
      help: 'Relatório de verificador acreditado. A B2Y só registra a referência; quem verifica é o terceiro.',
      icon: Icons.workspace_premium_rounded),
  FinItem(
      id: 'esg_off',
      line: FinLine.esg,
      title: 'Compensação com certificado',
      help: 'Crédito certificado com série aposentada e certificado verificável.',
      icon: Icons.verified_user_rounded,
      segment: 'inventory',
      detect: FinDetect.offset),
];

/// Resultado da conferência automática. Nulo = não deu para conferir.
class FinDetected {
  final Map<FinDetect, bool?> found;
  const FinDetected(this.found);
  const FinDetected.empty() : found = const <FinDetect, bool?>{};

  bool? of(FinDetect d) => found[d];
  bool get anyFailed => found.values.any((v) => v == null);
}

enum FinState { detected, declared, pending }

String finStateLabel(FinState s) {
  switch (s) {
    case FinState.detected:
      return 'Detectado no app';
    case FinState.declared:
      return 'Você declarou';
    case FinState.pending:
      return 'Pendente';
  }
}

Color finStateColor(FinState s) {
  switch (s) {
    case FinState.detected:
      return kFinMint;
    case FinState.declared:
      return kFinAmber;
    case FinState.pending:
      return const Color(0xFF9AA7B4);
  }
}

String finStageLabel(double ratio) {
  if (ratio >= 1) return 'Pronto para enviar';
  if (ratio >= 0.75) return 'Quase pronto';
  if (ratio >= 0.4) return 'Em montagem';
  return 'Dossiê inicial';
}
