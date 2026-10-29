// lib/screens/inventory/inventory_models.dart
//
// Modelos do inventário de emissões DECLARADAS pela empresa. A B2Y Carbon não
// audita nem certifica esses valores: eles são informados pela própria empresa
// (por escopo e categoria, no formato do GHG Protocol) e ficam rotulados assim
// na tela e no PDF.

import 'package:cloud_firestore/cloud_firestore.dart';

class EmissionCategory {
  final String key;
  final int scope;
  final String label;
  const EmissionCategory(this.key, this.scope, this.label);
}

class InventoryCatalog {
  static const List<EmissionCategory> all = [
    EmissionCategory('s1_estacionaria', 1,
        'Combustão estacionária (caldeiras, geradores)'),
    EmissionCategory('s1_movel', 1, 'Combustão móvel (frota própria)'),
    EmissionCategory(
        's1_fugitivas', 1, 'Emissões fugitivas (refrigerantes e outros gases)'),
    EmissionCategory('s1_processos', 1, 'Processos industriais'),
    EmissionCategory('s2_localizacao', 2,
        'Energia elétrica comprada (abordagem por localização)'),
    EmissionCategory('s2_escolha', 2,
        'Energia elétrica comprada (abordagem por escolha de compra)'),
    EmissionCategory(
        's2_vapor', 2, 'Vapor, calor ou refrigeração comprados'),
    EmissionCategory('s3_bens_servicos', 3, 'Bens e serviços comprados'),
    EmissionCategory(
        's3_transporte_entrada', 3, 'Transporte e distribuição a montante'),
    EmissionCategory('s3_residuos', 3, 'Resíduos gerados nas operações'),
    EmissionCategory('s3_viagens', 3, 'Viagens a negócios'),
    EmissionCategory('s3_deslocamento', 3, 'Deslocamento de funcionários'),
    EmissionCategory(
        's3_transporte_saida', 3, 'Transporte e distribuição a jusante'),
    EmissionCategory('s3_uso_produtos', 3, 'Uso dos produtos vendidos'),
    EmissionCategory(
        's3_fim_vida', 3, 'Tratamento de fim de vida dos produtos'),
    EmissionCategory('s3_outros', 3, 'Outras emissões de escopo 3'),
  ];

  static List<EmissionCategory> forScope(int scope) =>
      all.where((c) => c.scope == scope).toList();

  static String labelOf(String key) {
    for (final c in all) {
      if (c.key == key) return c.label;
    }
    return key;
  }

  static const Map<int, String> scopeHints = {
    1: 'Emissões diretas das operações da própria empresa.',
    2: 'Emissões da energia que a empresa compra.',
    3: 'Emissões da cadeia de valor (fornecedores, transporte, uso dos produtos).',
  };
}

const Map<String, String> kMethodLabels = {
  'medido': 'Medição direta',
  'calculado': 'Cálculo com fator de emissão',
  'estimado': 'Estimativa',
};

const Map<String, String> kVerificationLabels = {
  'declared': 'Informado pela empresa, sem verificação externa',
  'third_party': 'Verificado por terceiro (informe quem)',
};

class EmissionDeclaration {
  final String id;
  final int year;
  final int scope;
  final String category;
  final double tons;
  final String method;
  final String verification;
  final String verifier;
  final String notes;
  final String evidenceUrl;
  final String evidenceName;

  const EmissionDeclaration({
    required this.id,
    required this.year,
    required this.scope,
    required this.category,
    required this.tons,
    required this.method,
    required this.verification,
    required this.verifier,
    required this.notes,
    required this.evidenceUrl,
    required this.evidenceName,
  });

  factory EmissionDeclaration.fromDoc(
      QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    return EmissionDeclaration(
      id: doc.id,
      year: (d['year'] as num?)?.toInt() ?? 0,
      scope: (d['scope'] as num?)?.toInt() ?? 1,
      category: (d['category'] ?? '').toString(),
      tons: (d['tco2e'] as num?)?.toDouble() ?? 0,
      method: (d['method'] ?? 'estimado').toString(),
      verification: (d['verification'] ?? 'declared').toString(),
      verifier: (d['verifier'] ?? '').toString(),
      notes: (d['notes'] ?? '').toString(),
      evidenceUrl: (d['evidenceUrl'] ?? '').toString(),
      evidenceName: (d['evidenceName'] ?? '').toString(),
    );
  }
}
