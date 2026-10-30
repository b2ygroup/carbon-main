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
  final double? activityQty;
  final String activityUnit;
  final double? factor;
  final String factorSource;
  final String facility;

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
    this.activityQty,
    this.activityUnit = '',
    this.factor,
    this.factorSource = '',
    this.facility = '',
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
      activityQty: (d['activityQty'] as num?)?.toDouble(),
      activityUnit: (d['activityUnit'] ?? '').toString(),
      factor: (d['factor'] as num?)?.toDouble(),
      factorSource: (d['factorSource'] ?? '').toString(),
      facility: (d['facility'] ?? '').toString(),
    );
  }
}

// ---------------------------------------------------------------------------
// Auditoria: documentos, achados da pré-validação e eventos da trilha.
// ---------------------------------------------------------------------------

const Map<String, String> kDocTypeLabels = {
  'nota_fiscal': 'Nota fiscal',
  'fatura_energia': 'Fatura de energia',
  'abastecimento': 'Controle de abastecimento',
  'mtr': 'MTR (manifesto de resíduos)',
  'laudo': 'Laudo ou relatório técnico',
  'relatorio': 'Relatório interno',
  'planilha': 'Planilha de cálculo',
  'contrato': 'Contrato',
  'outros': 'Outro documento',
};

const Map<String, String> kEventLabels = {
  'declaration_created': 'Lançamento criado',
  'declaration_updated': 'Lançamento alterado',
  'declaration_deleted': 'Lançamento removido',
  'declarations_imported': 'Planilha importada',
  'document_added': 'Documento enviado',
  'document_removed': 'Documento removido',
  'validation_run': 'Pré-validação executada',
  'dossier_generated': 'Dossiê gerado',
  'submitted_for_verification': 'Enviado para verificação',
  'cycle_reopened': 'Inventário reaberto após alteração',
  'member_invited': 'Convite enviado à equipe',
  'member_joined': 'Pessoa entrou na equipe',
  'member_role_changed': 'Perfil de acesso alterado',
  'member_removed': 'Pessoa removida da equipe',
  'invite_revoked': 'Convite revogado',
  'role_created': 'Perfil de acesso criado',
  'role_updated': 'Perfil de acesso alterado',
  'role_deleted': 'Perfil de acesso apagado',
  'offset_retired': 'Compensação certificada aposentada',
};

class AuditDocument {
  final String id;
  final int year;
  final String docType;
  final String declarationId;
  final String description;
  final String fileName;
  final String storagePath;
  final String sha256;
  final int size;
  final DateTime? uploadedAt;

  const AuditDocument({
    required this.id,
    required this.year,
    required this.docType,
    required this.declarationId,
    required this.description,
    required this.fileName,
    required this.storagePath,
    required this.sha256,
    required this.size,
    required this.uploadedAt,
  });

  factory AuditDocument.fromDoc(
      QueryDocumentSnapshot<Map<String, dynamic>> doc) {
    final d = doc.data();
    final ts = d['uploadedAt'];
    return AuditDocument(
      id: doc.id,
      year: (d['year'] as num?)?.toInt() ?? 0,
      docType: (d['docType'] ?? 'outros').toString(),
      declarationId: (d['declarationId'] ?? '').toString(),
      description: (d['description'] ?? '').toString(),
      fileName: (d['fileName'] ?? '').toString(),
      storagePath: (d['storagePath'] ?? '').toString(),
      sha256: (d['sha256'] ?? '').toString(),
      size: (d['size'] as num?)?.toInt() ?? 0,
      uploadedAt: ts is Timestamp ? ts.toDate() : null,
    );
  }
}

class AuditFinding {
  final String severity;
  final String code;
  final String message;
  final String refId;

  const AuditFinding({
    required this.severity,
    required this.code,
    required this.message,
    required this.refId,
  });

  factory AuditFinding.fromMap(Map<dynamic, dynamic> m) => AuditFinding(
        severity: (m['severity'] ?? 'info').toString(),
        code: (m['code'] ?? '').toString(),
        message: (m['message'] ?? '').toString(),
        refId: (m['refId'] ?? '').toString(),
      );
}

class AuditEventView {
  final int seq;
  final String type;
  final DateTime? at;
  final int? year;
  final String summary;
  final String hash;
  final String prevHash;
  final String actorName;
  final String actorRole;
  final String actorTitle;
  final String actorRoleLabel;

  const AuditEventView({
    required this.seq,
    required this.type,
    required this.at,
    required this.year,
    required this.summary,
    required this.hash,
    required this.prevHash,
    this.actorName = '',
    this.actorRole = '',
    this.actorTitle = '',
    this.actorRoleLabel = '',
  });

  factory AuditEventView.fromMap(Map<dynamic, dynamic> m) => AuditEventView(
        seq: (m['seq'] as num?)?.toInt() ?? 0,
        type: (m['type'] ?? '').toString(),
        at: DateTime.tryParse((m['atIso'] ?? '').toString())?.toLocal(),
        year: (m['year'] as num?)?.toInt(),
        summary: (m['summary'] ?? '').toString(),
        hash: (m['hash'] ?? '').toString(),
        prevHash: (m['prevHash'] ?? '').toString(),
        actorName: (m['actorName'] ?? '').toString(),
        actorRole: (m['actorRole'] ?? '').toString(),
        actorTitle: (m['actorTitle'] ?? '').toString(),
        actorRoleLabel: (m['actorRoleLabel'] ?? '').toString(),
      );
}

String formatBytes(int bytes) {
  if (bytes < 1024) return '$bytes B';
  if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
}
