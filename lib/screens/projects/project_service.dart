// lib/screens/projects/project_service.dart
//
// Jornada "Projetos de carbono": modelos, textos e chamadas ao servidor.
// O app só LÊ o Firestore (carbon_projects). Toda gravação passa pelas funções do servidor.
//
// O que NÃO é: validação, registro ou emissão de crédito. A B2Y organiza o projeto e confere
// se a pasta está completa. Quem valida é o organismo acreditado (VVB); quem registra e emite
// é o padrão (Verra, Gold Standard etc.).

import 'dart:typed_data';

import 'package:carbon/config/store_build.dart';
import 'package:carbon/screens/company/incentives/incentives_common.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

const Color kPrjBg = Color(0xFF0B0F14);
const Color kPrjSurface = Color(0xFF141A21);
const Color kPrjSurface2 = Color(0xFF1B232C);
const Color kPrjMint = Color(0xFF3DF5A8);
const Color kPrjCyan = Color(0xFF35D0FF);
const Color kPrjAmber = Color(0xFFFFC857);
const Color kPrjViolet = Color(0xFFB69CFF);
const Color kPrjRed = Color(0xFFFF7A7A);

const String kPrjDisclaimer =
    'A B2Y Carbon organiza o projeto e confere se a pasta está completa. Não valida, não verifica, '
    'não registra e não emite créditos. Quem valida e verifica é um organismo acreditado pelo padrão '
    'escolhido, e quem registra e emite é o próprio padrão.';

// ---------------------------------------------------------------------------- tipos e papéis

class PrjKind {
  final String key;
  final String title;
  final String hint;
  final IconData icon;
  final Color color;
  const PrjKind(this.key, this.title, this.hint, this.icon, this.color);
}

const List<PrjKind> kPrjKinds = <PrjKind>[
  PrjKind('redd', 'Conservação de floresta (REDD+)',
      'Evita desmatamento em área de floresta nativa.', Icons.forest, Color(0xFF3DF5A8)),
  PrjKind('arr', 'Reflorestamento (ARR)',
      'Planta e restaura floresta nativa ou comercial.', Icons.park, Color(0xFF7CF29A)),
  PrjKind('agro', 'Agricultura de baixo carbono',
      'ILPF, pastagem recuperada, plantio direto, carbono no solo.', Icons.agriculture, Color(0xFFFFC857)),
  PrjKind('energy', 'Energia renovável',
      'Solar, eólica, biomassa, pequena central hidrelétrica.', Icons.bolt, Color(0xFF35D0FF)),
  PrjKind('waste', 'Resíduos e metano',
      'Aterro, biogás, compostagem, tratamento de efluentes.', Icons.recycling, Color(0xFFFFB86B)),
  PrjKind('transport', 'Transporte e frota',
      'Eletrificação, combustíveis limpos, eficiência da frota.', Icons.local_shipping, Color(0xFF6FD3FF)),
  PrjKind('industry', 'Indústria e eficiência',
      'Eficiência energética e redução de emissões no processo.', Icons.factory, Color(0xFFB69CFF)),
  PrjKind('buy', 'Comprar créditos de carbono',
      'Diligência, contrato, pagamento e aposentadoria com segurança.', Icons.shopping_cart_checkout, Color(0xFF3DF5A8)),
];

PrjKind prjKind(String key) =>
    kPrjKinds.firstWhere((k) => k.key == key, orElse: () => kPrjKinds.first);

class PrjRole {
  final String key;
  final String title;
  final String hint;
  final IconData icon;
  const PrjRole(this.key, this.title, this.hint, this.icon);
}

const List<PrjRole> kPrjRoles = <PrjRole>[
  PrjRole('owner', 'Sou dono da terra ou da operação',
      'Tenho o ativo (fazenda, usina, frota) e quero gerar créditos.', Icons.badge_outlined),
  PrjRole('company', 'Sou uma empresa estruturando o projeto',
      'Minha equipe cuida do projeto e precisa de controle e prova.', Icons.business_outlined),
  PrjRole('consultancy', 'Sou consultoria ou desenvolvedor',
      'Estruturo projetos para clientes e preciso pedir e organizar documentos.', Icons.handshake_outlined),
  PrjRole('buyer', 'Quero comprar créditos',
      'Compro créditos e preciso conferir a qualidade antes de pagar.', Icons.shopping_bag_outlined),
];

PrjRole prjRole(String key) =>
    kPrjRoles.firstWhere((r) => r.key == key, orElse: () => kPrjRoles.first);

const List<String> kPrjLandKinds = <String>['redd', 'arr', 'agro'];

const List<String> kPrjStandards = <String>[
  'Verra VCS',
  'Gold Standard',
  'Ainda não escolhi',
  'Outro',
];

// ---------------------------------------------------------------------------- situação dos itens

class PrjStatusMeta {
  final String label;
  final Color color;
  final IconData icon;
  const PrjStatusMeta(this.label, this.color, this.icon);
}

PrjStatusMeta prjStatus(String s) {
  switch (s) {
    case 'requested':
      return const PrjStatusMeta('Solicitado', kPrjCyan, Icons.send_rounded);
    case 'received':
      return const PrjStatusMeta('Recebido', kPrjAmber, Icons.inbox_rounded);
    case 'validated':
      return const PrjStatusMeta('Conferido', kPrjMint, Icons.verified_rounded);
    case 'rejected':
      return const PrjStatusMeta('Devolvido', kPrjRed, Icons.undo_rounded);
    case 'na':
      return const PrjStatusMeta('Não se aplica', Colors.white38, Icons.block_rounded);
    default:
      return const PrjStatusMeta('Pendente', Colors.white54, Icons.radio_button_unchecked);
  }
}

String prjWho(String who) {
  switch (who) {
    case 'consultor':
      return 'Consultoria';
    case 'vvb':
      return 'Validador (VVB)';
    case 'registro':
      return 'Registro';
    case 'comprador':
      return 'Comprador';
    case 'vendedor':
      return 'Vendedor';
    default:
      return 'Titular';
  }
}

// ---------------------------------------------------------------------------- modelos

double? _d(dynamic v) => v is num ? v.toDouble() : null;
int _i(dynamic v) => v is num ? v.toInt() : 0;
String _s(dynamic v) => v == null ? '' : v.toString();

class PrjStage {
  final String id;
  final String label;
  const PrjStage(this.id, this.label);
}

class PrjItem {
  final String id;
  final String title;
  final String help;
  final String stage;
  final String group;
  final bool critical;
  final String who;
  final int order;
  final String status;
  final String note;
  final String assignee;
  final int dueMs;
  final int validUntilMs;
  final int docCount;
  final String docName;
  final String sha256;
  final String valueLabel; // não vazio = item de informação (texto)
  final String valueText;
  final String detect; // forest, trips, inventory, recycling, offset
  final String segment;
  final String requestedTo;
  final int requestedMs;

  const PrjItem({
    required this.id,
    required this.title,
    required this.help,
    required this.stage,
    required this.group,
    required this.critical,
    required this.who,
    required this.order,
    required this.status,
    required this.note,
    required this.assignee,
    required this.dueMs,
    required this.validUntilMs,
    required this.docCount,
    required this.docName,
    required this.sha256,
    required this.valueLabel,
    required this.valueText,
    required this.detect,
    required this.segment,
    required this.requestedTo,
    required this.requestedMs,
  });

  factory PrjItem.fromMap(String id, Map<String, dynamic> m) => PrjItem(
        id: id,
        title: _s(m['title']),
        help: _s(m['help']),
        stage: _s(m['stage']),
        group: _s(m['group']),
        critical: m['critical'] == true,
        who: _s(m['who']),
        order: _i(m['order']),
        status: _s(m['status']).isEmpty ? 'pending' : _s(m['status']),
        note: _s(m['note']),
        assignee: _s(m['assignee']),
        dueMs: _i(m['dueMs']),
        validUntilMs: _i(m['validUntilMs']),
        docCount: _i(m['docCount']),
        docName: _s(m['docName']),
        sha256: _s(m['sha256']),
        valueLabel: _s(m['value']),
        valueText: _s(m['valueText']),
        detect: _s(m['detect']),
        segment: _s(m['segment']),
        requestedTo: _s(m['requestedTo']),
        requestedMs: _i(m['requestedMs']),
      );

  bool get done => status == 'received' || status == 'validated' || status == 'na';
  bool get isValueItem => valueLabel.isNotEmpty;

  bool overdue(int nowMs) => !done && dueMs > 0 && nowMs > dueMs;

  /// Documento que vence nos próximos 30 dias (ou já venceu).
  bool expiring(int nowMs) =>
      validUntilMs > 0 && validUntilMs < nowMs + 30 * 24 * 3600 * 1000;
}

class PrjPlan {
  final String status; // trial, requested, active
  final int trialEndsMs;
  final int requestedMs;
  final int activeUntilMs;
  const PrjPlan(this.status, this.trialEndsMs, this.requestedMs, this.activeUntilMs);

  factory PrjPlan.fromMap(Map<String, dynamic> m) => PrjPlan(
        _s(m['status']).isEmpty ? 'trial' : _s(m['status']),
        _i(m['trialEndsMs']),
        _i(m['requestedMs']),
        _i(m['activeUntilMs']),
      );

  /// Espelha planState do servidor.
  PrjPlanState state(int nowMs) {
    const day = 24 * 3600 * 1000;
    if (status == 'active') {
      if (activeUntilMs == 0 || nowMs <= activeUntilMs) {
        return PrjPlanState('active', activeUntilMs == 0 ? -1 : ((activeUntilMs - nowMs) / day).ceil(), true);
      }
      return const PrjPlanState('expired', 0, false);
    }
    var until = trialEndsMs;
    if (status == 'requested' && requestedMs > 0) {
      final grace = requestedMs + 7 * day;
      if (grace > until) until = grace;
    }
    if (nowMs <= until) {
      final left = ((until - nowMs) / day).ceil();
      return PrjPlanState('trial', left < 0 ? 0 : left, true);
    }
    return const PrjPlanState('expired', 0, false);
  }
}

class PrjPlanState {
  final String state; // trial, active, expired
  final int daysLeft;
  final bool writable;
  const PrjPlanState(this.state, this.daysLeft, this.writable);
}

class PrjProject {
  final String id;
  final String name;
  final String role;
  final String kind;
  final String standard;
  final String location;
  final String holderName;
  final String counterpart;
  final String notes;
  final String vintage;
  final double? areaHa;
  final double? estimatedTco2e;
  final double? pricePerTUsd;
  final double? volumeT;
  final List<PrjStage> stages;
  final String stage;
  final int stageIndex;
  final String status; // active, completed, archived
  final int progress;
  final int itemCount;
  final int doneCount;
  final int criticalOpen;
  final int stageProgress;
  final PrjPlan plan;
  final Map<String, PrjItem> items;
  final int createdMs;
  final int updatedMs;
  final int chainSeq;

  const PrjProject({
    required this.id,
    required this.name,
    required this.role,
    required this.kind,
    required this.standard,
    required this.location,
    required this.holderName,
    required this.counterpart,
    required this.notes,
    required this.vintage,
    required this.areaHa,
    required this.estimatedTco2e,
    required this.pricePerTUsd,
    required this.volumeT,
    required this.stages,
    required this.stage,
    required this.stageIndex,
    required this.status,
    required this.progress,
    required this.itemCount,
    required this.doneCount,
    required this.criticalOpen,
    required this.stageProgress,
    required this.plan,
    required this.items,
    required this.createdMs,
    required this.updatedMs,
    required this.chainSeq,
  });

  factory PrjProject.fromDoc(String id, Map<String, dynamic> m) {
    final rawItems = m['items'];
    final items = <String, PrjItem>{};
    if (rawItems is Map) {
      rawItems.forEach((k, v) {
        if (v is Map) {
          items[k.toString()] = PrjItem.fromMap(k.toString(), Map<String, dynamic>.from(v));
        }
      });
    }
    final rawStages = m['stages'];
    final stages = <PrjStage>[];
    if (rawStages is List) {
      for (final s in rawStages) {
        if (s is Map) stages.add(PrjStage(_s(s['id']), _s(s['label'])));
      }
    }
    return PrjProject(
      id: id,
      name: _s(m['name']),
      role: _s(m['role']),
      kind: _s(m['kind']),
      standard: _s(m['standard']),
      location: _s(m['location']),
      holderName: _s(m['holderName']),
      counterpart: _s(m['counterpart']),
      notes: _s(m['notes']),
      vintage: _s(m['vintage']),
      areaHa: _d(m['areaHa']),
      estimatedTco2e: _d(m['estimatedTco2e']),
      pricePerTUsd: _d(m['pricePerTUsd']),
      volumeT: _d(m['volumeT']),
      stages: stages,
      stage: _s(m['stage']),
      stageIndex: _i(m['stageIndex']),
      status: _s(m['status']).isEmpty ? 'active' : _s(m['status']),
      progress: _i(m['progress']),
      itemCount: _i(m['itemCount']),
      doneCount: _i(m['doneCount']),
      criticalOpen: _i(m['criticalOpen']),
      stageProgress: _i(m['stageProgress']),
      plan: PrjPlan.fromMap(m['plan'] is Map ? Map<String, dynamic>.from(m['plan'] as Map) : <String, dynamic>{}),
      items: items,
      createdMs: _i(m['createdMs']),
      updatedMs: _i(m['updatedMs']),
      chainSeq: _i(m['chainSeq']),
    );
  }

  bool get isBuy => kind == 'buy';
  bool get isLand => kPrjLandKinds.contains(kind);
  bool get completed => status == 'completed';
  bool get archived => status == 'archived';

  String get stageLabel {
    for (final s in stages) {
      if (s.id == stage) return s.label;
    }
    return stage;
  }

  List<PrjItem> get sortedItems {
    final l = items.values.toList();
    l.sort((a, b) => a.order.compareTo(b.order));
    return l;
  }

  List<PrjItem> itemsOf(String stageId) => sortedItems.where((i) => i.stage == stageId).toList();

  /// Itens críticos da etapa que ainda não estão prontos.
  List<PrjItem> missingCritical(String stageId) =>
      itemsOf(stageId).where((i) => i.critical && !i.done).toList();

  double stageRatio(String stageId) {
    final l = itemsOf(stageId);
    if (l.isEmpty) return 0;
    return l.where((i) => i.done).length / l.length;
  }
}

class PrjDoc {
  final String id;
  final String itemId;
  final String fileName;
  final String sha256;
  final int size;
  final int version;
  final int uploadedMs;
  const PrjDoc(this.id, this.itemId, this.fileName, this.sha256, this.size, this.version, this.uploadedMs);

  factory PrjDoc.fromDoc(String id, Map<String, dynamic> m) => PrjDoc(
        id,
        _s(m['itemId']),
        _s(m['fileName']),
        _s(m['sha256']),
        _i(m['size']),
        _i(m['version']),
        _i(m['uploadedMs']),
      );
}

class PrjEvent {
  final int seq;
  final String type;
  final String summary;
  final String hash;
  final int atMs;
  const PrjEvent(this.seq, this.type, this.summary, this.hash, this.atMs);

  factory PrjEvent.fromDoc(Map<String, dynamic> m) =>
      PrjEvent(_i(m['seq']), _s(m['type']), _s(m['summary']), _s(m['hash']), _i(m['atMs']));
}

// ---------------------------------------------------------------------------- formatação

String prjDate(int ms) =>
    ms <= 0 ? '' : DateFormat('dd/MM/yyyy').format(DateTime.fromMillisecondsSinceEpoch(ms));

String prjDateTime(int ms) =>
    ms <= 0 ? '' : DateFormat('dd/MM/yyyy HH:mm').format(DateTime.fromMillisecondsSinceEpoch(ms));

String prjSize(int bytes) {
  if (bytes >= 1024 * 1024) return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  if (bytes >= 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
  return '$bytes B';
}

String prjShortHash(String h) => h.length >= 12 ? '${h.substring(0, 8)}…${h.substring(h.length - 4)}' : h;

String prjNum(num? v, {int decimals = 0}) {
  if (v == null) return '';
  return NumberFormat.decimalPatternDigits(locale: 'pt_BR', decimalDigits: decimals).format(v);
}

// ---------------------------------------------------------------------------- servidor

class PrjService {
  static FirebaseFirestore get _db => FirebaseFirestore.instance;
  static String? get uid => FirebaseAuth.instance.currentUser?.uid;

  static Stream<List<PrjProject>> watchMine() {
    final u = uid;
    if (u == null) return Stream<List<PrjProject>>.value(const <PrjProject>[]);
    return _db.collection('carbon_projects').where('ownerId', isEqualTo: u).snapshots().map((s) {
      final l = s.docs.map((d) => PrjProject.fromDoc(d.id, d.data())).toList();
      l.sort((a, b) => b.updatedMs.compareTo(a.updatedMs));
      return l;
    });
  }

  /// Equipe B2Y: quem tem a permissão de administrador no login.
  static Future<bool> isAdmin() async {
    try {
      final r = await FirebaseAuth.instance.currentUser?.getIdTokenResult();
      return r?.claims?['admin'] == true;
    } catch (_) {
      return false;
    }
  }

  /// Só administrador: projetos com assinatura pedida e ainda não ativada.
  static Stream<List<PrjProject>> watchRequestedPlans() {
    return _db
        .collection('carbon_projects')
        .where('plan.status', isEqualTo: 'requested')
        .snapshots()
        .map((s) {
      final l = s.docs.map((d) => PrjProject.fromDoc(d.id, d.data())).toList();
      l.sort((a, b) => a.plan.requestedMs.compareTo(b.plan.requestedMs));
      return l;
    });
  }

  static Future<void> activatePlan(String projectId, int months) =>
      call('activateProjectPlan', <String, dynamic>{'projectId': projectId, 'months': months});

  static Stream<PrjProject?> watchOne(String id) {
    return _db.collection('carbon_projects').doc(id).snapshots().map((d) {
      final data = d.data();
      if (!d.exists || data == null) return null;
      return PrjProject.fromDoc(d.id, data);
    });
  }

  static Stream<List<PrjDoc>> watchDocs(String id) {
    return _db.collection('carbon_projects').doc(id).collection('documents').snapshots().map((s) {
      final l = s.docs.map((d) => PrjDoc.fromDoc(d.id, d.data())).toList();
      l.sort((a, b) => b.uploadedMs.compareTo(a.uploadedMs));
      return l;
    });
  }

  static Stream<List<PrjEvent>> watchActivity(String id) {
    return _db
        .collection('carbon_projects')
        .doc(id)
        .collection('activity')
        .orderBy('seq', descending: true)
        .limit(150)
        .snapshots()
        .map((s) => s.docs.map((d) => PrjEvent.fromDoc(d.data())).toList());
  }

  static Future<Map<String, dynamic>> call(String name, Map<String, dynamic> data) =>
      incCall(name, data);

  static bool isPlanExpired(Object e) =>
      e is FirebaseFunctionsException && (e.message ?? '').startsWith('plan_expired');

  static String errorText(Object e) {
    if (isPlanExpired(e)) {
      return kStoreBuild
          ? 'O período de teste deste projeto terminou. A leitura e a pasta continuam disponíveis.'
          : 'O teste grátis deste projeto terminou. Peça a assinatura do projeto para voltar a editar. A leitura e a pasta continuam disponíveis.';
    }
    return incError(e);
  }

  static Future<String> create(Map<String, dynamic> data) async {
    final r = await call('createCarbonProject', data);
    return (r['id'] ?? '').toString();
  }

  static Future<void> updateInfo(String projectId, Map<String, dynamic> fields) =>
      call('updateProjectInfo', <String, dynamic>{'projectId': projectId, ...fields});

  static Future<void> setStatus(String projectId, String status) =>
      call('setProjectStatus', <String, dynamic>{'projectId': projectId, 'status': status});

  static Future<void> updateItem(String projectId, String itemId, Map<String, dynamic> fields) =>
      call('updateProjectItem', <String, dynamic>{'projectId': projectId, 'itemId': itemId, ...fields});

  static Future<int> requestDocs({
    required String projectId,
    required List<String> itemIds,
    required String to,
    required String channel,
  }) async {
    final r = await call('requestProjectDocuments', <String, dynamic>{
      'projectId': projectId,
      'itemIds': itemIds,
      'to': to,
      'channel': channel,
    });
    return (r['count'] as num?)?.toInt() ?? 0;
  }

  static Future<void> advance(String projectId, String toStage, {String reason = ''}) =>
      call('advanceProjectStage', <String, dynamic>{
        'projectId': projectId,
        'toStage': toStage,
        'reason': reason,
      });

  static Future<void> requestPlan(String projectId, String contact) =>
      call('requestProjectPlan', <String, dynamic>{'projectId': projectId, 'contact': contact});

  static Future<void> removeDoc(String projectId, String docId) =>
      call('removeProjectDocument', <String, dynamic>{'projectId': projectId, 'docId': docId});

  static Future<Map<String, dynamic>> package(String projectId) =>
      call('getProjectPackage', <String, dynamic>{'projectId': projectId});

  static String _contentType(String name) {
    final n = name.toLowerCase();
    if (n.endsWith('.pdf')) return 'application/pdf';
    if (n.endsWith('.png')) return 'image/png';
    if (n.endsWith('.jpg') || n.endsWith('.jpeg')) return 'image/jpeg';
    if (n.endsWith('.webp')) return 'image/webp';
    if (n.endsWith('.heic')) return 'image/heic';
    if (n.endsWith('.csv')) return 'text/csv';
    if (n.endsWith('.txt')) return 'text/plain';
    if (n.endsWith('.zip')) return 'application/zip';
    if (n.endsWith('.json') || n.endsWith('.geojson')) return 'application/json';
    if (n.endsWith('.kml')) return 'application/vnd.google-earth.kml+xml';
    if (n.endsWith('.doc')) return 'application/msword';
    if (n.endsWith('.docx')) {
      return 'application/vnd.openxmlformats-officedocument.wordprocessingml.document';
    }
    if (n.endsWith('.xls')) return 'application/vnd.ms-excel';
    if (n.endsWith('.xlsx')) {
      return 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet';
    }
    return 'application/octet-stream';
  }

  /// Envia o arquivo ao Storage e pede ao servidor para registrar (hash SHA-256).
  static Future<Map<String, dynamic>> uploadDocument({
    required String projectId,
    required String itemId,
    required String fileName,
    required Uint8List bytes,
    String description = '',
  }) async {
    final u = uid;
    if (u == null) throw StateError('Faça login para continuar.');
    if (bytes.length > 25 * 1024 * 1024) {
      throw StateError('O arquivo passa de 25 MB. Comprima ou divida o arquivo.');
    }
    final safe = fileName.replaceAll(RegExp(r'[^A-Za-z0-9._-]'), '_');
    final path = 'carbon_project_docs/$u/${projectId}_${itemId}_${DateTime.now().millisecondsSinceEpoch}_$safe';
    await FirebaseStorage.instance
        .ref(path)
        .putData(bytes, SettableMetadata(contentType: _contentType(fileName)));
    return call('registerProjectDocument', <String, dynamic>{
      'projectId': projectId,
      'itemId': itemId,
      'storagePath': path,
      'fileName': fileName,
      'description': description,
    });
  }

  // ------------------------------------------------------------------ detecção nas outras jornadas

  static Future<bool?> _exists(Query<Map<String, dynamic>> q) async {
    try {
      final r = await q.count().get();
      return (r.count ?? 0) > 0;
    } catch (_) {
      return null;
    }
  }

  static bool? _or(bool? a, bool? b) {
    if (a == true || b == true) return true;
    if (a == null && b == null) return null;
    return false;
  }

  /// Confere o que já existe nas outras jornadas do app. Chaves: forest, trips, inventory,
  /// recycling, offset. Valor nulo = não deu para conferir.
  static Future<Map<String, bool?>> detect() async {
    final u = uid;
    if (u == null) return <String, bool?>{};
    final year = DateTime.now().year;
    Future<bool?> inventory() async {
      bool? res;
      for (final y in <int>[year, year - 1]) {
        try {
          final s = await _db.collection('inventory_cycles').doc('${u}_$y').get();
          if (s.exists) return true;
          res = false;
        } catch (_) {}
      }
      return res;
    }

    final r = await Future.wait<bool?>(<Future<bool?>>[
      _exists(_db.collection('forest_areas').where('userId', isEqualTo: u)),
      _exists(_db.collection('trips').where('userId', isEqualTo: u)),
      _exists(_db.collection('trips').where('companyId', isEqualTo: u)),
      _exists(_db
          .collection('recycling_registrations')
          .where('userId', isEqualTo: u)
          .where('status', isEqualTo: 'approved')),
      inventory(),
      _exists(_db.collection('carbon_offsets').where('userId', isEqualTo: u)),
      _exists(_db.collection('certified_offset_orders').where('companyId', isEqualTo: u)),
    ]);
    return <String, bool?>{
      'forest': r[0],
      'trips': _or(r[1], r[2]),
      'recycling': r[3],
      'inventory': r[4],
      'offset': _or(r[5], r[6]),
    };
  }

  // ------------------------------------------------------------------ pedido de documentos

  /// Texto do pedido, pronto para WhatsApp ou e-mail.
  static String requestMessage(PrjProject p, List<PrjItem> items, String to) {
    final b = StringBuffer();
    final greet = to.trim().isEmpty ? 'Olá!' : 'Olá, ${to.trim()}!';
    b.writeln(greet);
    b.writeln();
    b.writeln(
        'Estou organizando o projeto "${p.name}" no B2Y Carbon e preciso dos documentos abaixo para a etapa "${p.stageLabel}":');
    b.writeln();
    var n = 1;
    for (final i in items) {
      final due = i.dueMs > 0 ? ' (até ${prjDate(i.dueMs)})' : '';
      b.writeln('$n. ${i.title}$due');
      n++;
    }
    b.writeln();
    b.writeln('Pode enviar em PDF ou em foto bem legível (sem corte e sem reflexo). Obrigado!');
    return b.toString();
  }
}
