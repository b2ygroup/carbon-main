// lib/services/company_totals_service.dart
//
// Totais da empresa em tempo real, a partir do que já está no Firestore:
//   - viagens da conta (userId) e dos motoristas (companyId), só as APROVADAS
//     entram no total; as aguardando ficam separadas (fila do gestor);
//   - compensações feitas pela conta ou em nome da empresa.
// "A compensar" = emissão aprovada de todo o histórico menos o já compensado.
// Mesma regra do servidor (fleet_core.buildCockpit -> balance).

import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';

class CompanyTotals {
  final int trips;
  final double km;
  final double co2Kg;
  final double co2SavedKg;
  final double offsetKg;
  final int pendingTrips;
  final double pendingKm;
  final double pendingCo2Kg;
  final int rejectedTrips;

  /// Compensações, da mais recente para a mais antiga.
  final List<Map<String, dynamic>> offsets;
  final bool loaded;

  const CompanyTotals({
    this.trips = 0,
    this.km = 0,
    this.co2Kg = 0,
    this.co2SavedKg = 0,
    this.offsetKg = 0,
    this.pendingTrips = 0,
    this.pendingKm = 0,
    this.pendingCo2Kg = 0,
    this.rejectedTrips = 0,
    this.offsets = const [],
    this.loaded = false,
  });

  double get toOffsetKg {
    final v = co2Kg - offsetKg;
    return v > 0 ? v : 0;
  }

  /// Calcula os totais a partir dos documentos já juntados por id.
  static CompanyTotals compute(
    Map<String, Map<String, dynamic>> trips,
    Map<String, Map<String, dynamic>> offsets, {
    bool loaded = true,
  }) {
    int n = 0, pending = 0, rejected = 0;
    double km = 0, co2 = 0, saved = 0, pKm = 0, pCo2 = 0;
    for (final t in trips.values) {
      final status = (t['approvalStatus'] ?? 'approved').toString();
      final d = (t['distanceKm'] as num?)?.toDouble() ?? 0;
      final e = (t['co2EmittedKg'] as num?)?.toDouble() ?? 0;
      final s = (t['co2SavedKg'] as num?)?.toDouble() ?? 0;
      if (status == 'pending') {
        pending++;
        pKm += d;
        pCo2 += e;
      } else if (status == 'rejected') {
        rejected++;
      } else {
        n++;
        km += d;
        co2 += e;
        saved += s;
      }
    }
    double off = 0;
    for (final o in offsets.values) {
      off += (o['offsetAmountKg'] as num?)?.toDouble() ?? 0;
    }
    final list = offsets.values.toList()
      ..sort((a, b) => _ms(b['createdAt']).compareTo(_ms(a['createdAt'])));
    return CompanyTotals(
      trips: n,
      km: km,
      co2Kg: co2,
      co2SavedKg: saved,
      offsetKg: off,
      pendingTrips: pending,
      pendingKm: pKm,
      pendingCo2Kg: pCo2,
      rejectedTrips: rejected,
      offsets: list,
      loaded: loaded,
    );
  }

  static int _ms(dynamic v) {
    if (v is Timestamp) return v.millisecondsSinceEpoch;
    if (v is DateTime) return v.millisecondsSinceEpoch;
    if (v is num) return v.toInt();
    return 0;
  }
}

class CompanyTotalsService {
  /// Fluxo ao vivo dos totais da empresa [companyId] (uid da conta PJ).
  /// Pode ser ouvido mais de uma vez (broadcast); as consultas só ficam
  /// abertas enquanto houver quem ouça.
  static Stream<CompanyTotals> watch(String companyId) {
    final db = FirebaseFirestore.instance;
    final subs = <StreamSubscription<dynamic>>[];
    final tripsMine = <String, Map<String, dynamic>>{};
    final tripsFleet = <String, Map<String, dynamic>>{};
    final offsMine = <String, Map<String, dynamic>>{};
    final offsFleet = <String, Map<String, dynamic>>{};
    final ready = <String>{};
    late final StreamController<CompanyTotals> ctrl;

    void emit() {
      if (ctrl.isClosed) return;
      // Junta pelo id para não contar duas vezes a mesma viagem/compensação.
      final trips = <String, Map<String, dynamic>>{...tripsFleet, ...tripsMine};
      final offs = <String, Map<String, dynamic>>{...offsFleet, ...offsMine};
      ctrl.add(CompanyTotals.compute(trips, offs, loaded: ready.length >= 4));
    }

    void listen(String key, Query<Map<String, dynamic>> q,
        Map<String, Map<String, dynamic>> into) {
      subs.add(q.snapshots().listen((s) {
        into
          ..clear()
          ..addEntries(s.docs.map((d) => MapEntry(d.id, d.data())));
        ready.add(key);
        emit();
      }, onError: (_) {
        // Sem permissão/índice em uma das consultas: segue com as outras.
        ready.add(key);
        emit();
      }));
    }

    ctrl = StreamController<CompanyTotals>.broadcast(
      onListen: () {
        ready.clear();
        listen('tm', db.collection('trips').where('userId', isEqualTo: companyId),
            tripsMine);
        listen('tf',
            db.collection('trips').where('companyId', isEqualTo: companyId),
            tripsFleet);
        listen('om',
            db.collection('carbon_offsets').where('userId', isEqualTo: companyId),
            offsMine);
        listen(
            'of',
            db
                .collection('carbon_offsets')
                .where('companyId', isEqualTo: companyId),
            offsFleet);
      },
      onCancel: () async {
        for (final s in subs) {
          await s.cancel();
        }
        subs.clear();
      },
    );
    return ctrl.stream;
  }
}
