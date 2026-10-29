// lib/services/pending_trip_queue.dart
//
// Fila de viagens que não puderam ser enviadas por falta de sinal (caminhão
// em rodovia, túnel, zona rural). A viagem fica guardada no celular e é
// reenviada sozinha quando houver conexão. Cada viagem tem um clientTripId, e
// o servidor ignora repetições, então reenviar nunca duplica nada.
import 'dart:convert';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

class PendingTripQueue {
  static const String _key = 'pending_trips_v1';

  /// Erros que valem nova tentativa depois (rede, servidor indisponível).
  static bool isRetryable(Object e) {
    if (e is FirebaseFunctionsException) {
      return const {'unavailable', 'deadline-exceeded', 'internal', 'unknown', 'resource-exhausted', 'aborted'}
          .contains(e.code);
    }
    return true; // erro de rede/sem resposta
  }

  static Future<List<Map<String, dynamic>>> _readAll() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final raw = prefs.getString(_key);
      if (raw == null || raw.isEmpty) return <Map<String, dynamic>>[];
      final decoded = jsonDecode(raw);
      if (decoded is! List) return <Map<String, dynamic>>[];
      return decoded
          .whereType<Map>()
          .map((m) => Map<String, dynamic>.from(m))
          .toList();
    } catch (e) {
      debugPrint('[PendingTripQueue] erro ao ler fila: $e');
      return <Map<String, dynamic>>[];
    }
  }

  static Future<void> _writeAll(List<Map<String, dynamic>> items) async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(_key, jsonEncode(items));
    } catch (e) {
      debugPrint('[PendingTripQueue] erro ao gravar fila: $e');
    }
  }

  /// Guarda a viagem para envio posterior.
  static Future<void> add(String uid, Map<String, dynamic> payload) async {
    final items = await _readAll();
    final id = payload['clientTripId']?.toString();
    items.removeWhere((i) => i['uid'] == uid && i['payload']?['clientTripId']?.toString() == id);
    items.add({'uid': uid, 'payload': payload, 'savedAt': DateTime.now().toIso8601String()});
    await _writeAll(items);
  }

  static Future<int> pendingCount() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return 0;
    final items = await _readAll();
    return items.where((i) => i['uid'] == uid).length;
  }

  /// Tenta enviar as viagens guardadas do usuário logado. Devolve quantas foram enviadas.
  static Future<int> flush() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return 0;
    final items = await _readAll();
    if (items.isEmpty) return 0;

    final callable = FirebaseFunctions.instanceFor(region: 'southamerica-east1')
        .httpsCallable('finalizeTrip');
    final keep = <Map<String, dynamic>>[];
    var sent = 0;
    for (final item in items) {
      if (item['uid'] != uid) {
        keep.add(item); // viagem de outro usuário deste aparelho: espera o login dele
        continue;
      }
      try {
        final payload = Map<String, dynamic>.from(item['payload'] as Map);
        await callable.call<Map<String, dynamic>>(payload);
        sent++;
      } catch (e) {
        if (isRetryable(e)) {
          keep.add(item);
        } else {
          // Recusada pelo servidor (ex.: veículo desativado): não adianta tentar de novo.
          debugPrint('[PendingTripQueue] viagem descartada pelo servidor: $e');
        }
      }
    }
    await _writeAll(keep);
    return sent;
  }
}
