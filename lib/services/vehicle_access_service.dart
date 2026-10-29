// lib/services/vehicle_access_service.dart
//
// Veículos que o usuário pode dirigir: os dele e, se for motorista de uma
// empresa (próprio ou terceiro), os veículos da frota da empresa. Marca/modelo/
// tipo vêm do cadastro do veículo; cadastros antigos completam pelo catálogo.
import 'dart:async';

import 'package:carbon/models/vehicle_type_enum.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';

class UsableVehicle {
  final String id;
  final Map<String, dynamic> data;
  final bool isCompanyFleet;
  final String displayName;
  final VehicleType? type;
  final String plate;
  final String? category;

  const UsableVehicle({
    required this.id,
    required this.data,
    required this.isCompanyFleet,
    required this.displayName,
    required this.type,
    required this.plate,
    required this.category,
  });
}

/// Situação de um veículo da frota para o motorista logado.
/// status: mine_in_use | assigned_to_me | available | reserved | in_use
class FleetVehicleStatus {
  final String id;
  final String name;
  final String plate;
  final String? type;
  final String? category;
  final String status;
  final String? busyWith;
  final String? reservedFor;

  const FleetVehicleStatus({
    required this.id,
    required this.name,
    required this.plate,
    required this.type,
    required this.category,
    required this.status,
    this.busyWith,
    this.reservedFor,
  });

  bool get isBlocked => status == 'in_use' || status == 'reserved';
  bool get isMine => status == 'assigned_to_me' || status == 'mine_in_use';

  /// Texto curto para o motorista entender por que não pode escolher.
  String? get blockedMessage {
    if (status == 'in_use') {
      return 'Este veículo está em viagem com ${busyWith ?? 'outro motorista'}. Escolha outro ou espere ele encerrar.';
    }
    if (status == 'reserved') {
      return 'Este veículo está reservado para ${reservedFor ?? 'outro motorista'} pelo gestor da frota.';
    }
    return null;
  }

  String get label {
    switch (status) {
      case 'mine_in_use':
        return 'Sua viagem em andamento';
      case 'assigned_to_me':
        return 'Atribuído a você';
      case 'available':
        return 'Disponível';
      case 'reserved':
        return 'Reservado para ${reservedFor ?? 'outro motorista'}';
      case 'in_use':
        return 'Em viagem com ${busyWith ?? 'outro motorista'}';
    }
    return '';
  }

  factory FleetVehicleStatus.fromMap(Map<dynamic, dynamic> m) => FleetVehicleStatus(
        id: (m['id'] ?? '').toString(),
        name: (m['name'] ?? 'Veículo').toString(),
        plate: (m['licensePlate'] ?? '').toString(),
        type: m['type']?.toString(),
        category: m['category']?.toString(),
        status: (m['status'] ?? 'available').toString(),
        busyWith: m['busyWith']?.toString(),
        reservedFor: m['reservedFor']?.toString(),
      );
}

class FleetStatusResult {
  final bool hasCompany;
  final bool active;
  final String? assignedVehicleId;
  final Map<String, FleetVehicleStatus> byId;
  final List<FleetVehicleStatus> ordered;

  const FleetStatusResult({
    required this.hasCompany,
    required this.active,
    required this.assignedVehicleId,
    required this.byId,
    required this.ordered,
  });
}

class VehicleAccessService {
  /// Frota da empresa do motorista com disponibilidade (callable getDriverVehicles).
  /// Devolve null se não foi possível consultar (o app segue sem os selos).
  static Future<FleetStatusResult?> fleetStatus() async {
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable('getDriverVehicles')
          .call<dynamic>();
      final data = Map<dynamic, dynamic>.from(res.data as Map);
      final list = ((data['vehicles'] as List?) ?? const [])
          .map((e) => FleetVehicleStatus.fromMap(Map<dynamic, dynamic>.from(e as Map)))
          .toList();
      return FleetStatusResult(
        hasCompany: data['hasCompany'] == true,
        active: data['active'] != false,
        assignedVehicleId: data['assignedVehicleId']?.toString(),
        byId: {for (final v in list) v.id: v},
        ordered: list,
      );
    } catch (e) {
      debugPrint('[VehicleAccess] disponibilidade da frota indisponível: $e');
      return null;
    }
  }

  static final Map<String, Map<String, dynamic>> _modelCache =
      <String, Map<String, dynamic>>{};

  /// Descobre o companyId do usuário (motorista de empresa). Null se não tiver.
  static Future<String?> companyIdOf(String uid) async {
    try {
      final snap =
          await FirebaseFirestore.instance.collection('users').doc(uid).get();
      final data = snap.data();
      final cid = data?['companyId'];
      if (cid is String && cid.isNotEmpty && cid != uid) return cid;
    } catch (e) {
      debugPrint('[VehicleAccess] erro ao ler empresa do usuário: $e');
    }
    return null;
  }

  static Future<void> _loadModels(Iterable<String> ids) async {
    final missing =
        ids.where((id) => id.isNotEmpty && !_modelCache.containsKey(id)).toSet().toList();
    // whereIn aceita no máximo 30 valores por consulta.
    for (var i = 0; i < missing.length; i += 30) {
      final chunk = missing.sublist(i, i + 30 > missing.length ? missing.length : i + 30);
      try {
        final snap = await FirebaseFirestore.instance
            .collection('vehicle_models')
            .where(FieldPath.documentId, whereIn: chunk)
            .get();
        for (final d in snap.docs) {
          _modelCache[d.id] = d.data();
        }
      } catch (e) {
        debugPrint('[VehicleAccess] erro ao ler catálogo: $e');
      }
    }
  }

  static Future<List<UsableVehicle>> _build(
      List<QueryDocumentSnapshot<Map<String, dynamic>>> docs,
      String uid) async {
    await _loadModels(docs
        .where((d) {
          final v = d.data();
          return v['make'] == null || v['type'] == null;
        })
        .map((d) => (d.data()['modelId'] ?? '').toString()));

    final out = <UsableVehicle>[];
    final seen = <String>{};
    for (final d in docs) {
      if (!seen.add(d.id)) continue;
      final v = d.data();
      final model = _modelCache[(v['modelId'] ?? '').toString()] ?? const {};
      final make = (v['make'] ?? model['make'] ?? '').toString();
      final name = (v['model'] ?? model['model'] ?? '').toString();
      final year = v['year'] ?? model['year'];
      final typeStr = (v['type'] ?? model['type'])?.toString();
      final plate = (v['licensePlate'] ?? '').toString();
      var display = '$make $name'.trim();
      if (display.isEmpty) display = (v['nickname'] ?? plate).toString();
      if (display.isEmpty) display = 'Veículo';
      if (year != null && make.isNotEmpty) display = '$display ($year)';
      final ownerId = v['userId']?.toString();
      out.add(UsableVehicle(
        id: d.id,
        data: v,
        isCompanyFleet: ownerId != null && ownerId != uid,
        displayName: display,
        type: vehicleTypeFromString(typeStr),
        plate: plate,
        category: v['category']?.toString(),
      ));
    }
    return out;
  }

  /// Lista única (uma leitura) dos veículos que o usuário pode dirigir.
  static Future<List<UsableVehicle>> load(String uid) async {
    final db = FirebaseFirestore.instance;
    final docs = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    final own = await db.collection('vehicles').where('userId', isEqualTo: uid).get();
    docs.addAll(own.docs);
    final cid = await companyIdOf(uid);
    if (cid != null) {
      try {
        final fleet =
            await db.collection('vehicles').where('userId', isEqualTo: cid).get();
        docs.addAll(fleet.docs);
      } catch (e) {
        debugPrint('[VehicleAccess] erro ao ler frota da empresa: $e');
      }
    }
    return _build(docs, uid);
  }

  /// Versão em tempo real: junta os veículos do usuário e os da empresa.
  static Stream<List<UsableVehicle>> watch(String uid) {
    final db = FirebaseFirestore.instance;
    late StreamController<List<UsableVehicle>> controller;
    StreamSubscription? subOwn;
    StreamSubscription? subFleet;
    var ownDocs = <QueryDocumentSnapshot<Map<String, dynamic>>>[];
    var fleetDocs = <QueryDocumentSnapshot<Map<String, dynamic>>>[];

    Future<void> emit() async {
      if (controller.isClosed || !controller.hasListener) return;
      final all = <QueryDocumentSnapshot<Map<String, dynamic>>>[
        ...ownDocs,
        ...fleetDocs,
      ];
      final built = await _build(all, uid);
      if (!controller.isClosed && controller.hasListener) controller.add(built);
    }

    controller = StreamController<List<UsableVehicle>>.broadcast(
      onListen: () async {
        subOwn = db
            .collection('vehicles')
            .where('userId', isEqualTo: uid)
            .snapshots()
            .listen((s) {
          ownDocs = s.docs;
          emit();
        }, onError: (Object e) {
          if (!controller.isClosed) controller.addError(e);
        });
        final cid = await companyIdOf(uid);
        if (cid != null && !controller.isClosed) {
          subFleet = db
              .collection('vehicles')
              .where('userId', isEqualTo: cid)
              .snapshots()
              .listen((s) {
            fleetDocs = s.docs;
            emit();
          }, onError: (Object e) {
            debugPrint('[VehicleAccess] frota da empresa indisponível: $e');
          });
        }
      },
      onCancel: () async {
        await subOwn?.cancel();
        await subFleet?.cancel();
      },
    );
    return controller.stream;
  }
}
