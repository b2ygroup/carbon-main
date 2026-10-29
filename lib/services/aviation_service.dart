// lib/services/aviation_service.dart
import 'package:cloud_functions/cloud_functions.dart';

class AviationException implements Exception {
  final String message;
  final String? code;
  AviationException(this.message, {this.code});

  @override
  String toString() => message;
}

class AviationService {
  static final FirebaseFunctions _functions =
      FirebaseFunctions.instanceFor(region: 'southamerica-east1');

  static Map<String, dynamic> asMap(dynamic v) =>
      v is Map ? Map<String, dynamic>.from(v) : <String, dynamic>{};

  static List<Map<String, dynamic>> asList(dynamic v) =>
      v is List ? v.map((e) => asMap(e)).toList() : <Map<String, dynamic>>[];

  static double asDouble(dynamic v) => v is num ? v.toDouble() : 0;

  static Future<Map<String, dynamic>> _call(String name,
      [Map<String, dynamic>? data]) async {
    try {
      final result = await _functions
          .httpsCallable(name)
          .call<dynamic>(data ?? <String, dynamic>{});
      return asMap(result.data);
    } on FirebaseFunctionsException catch (e) {
      throw AviationException(
          e.message ?? 'Erro ao falar com o servidor (${e.code}).',
          code: e.code);
    } catch (_) {
      throw AviationException(
          'Não foi possível concluir. Verifique a conexão e tente de novo.');
    }
  }

  /// Lista os voos do usuário e os totais (total, compensado, pendente).
  static Future<Map<String, dynamic>> listMyFlights() => _call('listMyFlights');

  /// Registra um voo a partir do texto do código de barras do cartão de embarque.
  static Future<Map<String, dynamic>> submitBoardingPass(String raw,
          {String? cabin}) =>
      _call('submitFlight', {'raw': raw, if (cabin != null) 'cabin': cabin});

  /// Registra um voo informado manualmente (sem comprovante).
  static Future<Map<String, dynamic>> submitManual({
    required String origin,
    required String destination,
    required String date,
    String? flightNumber,
    String? cabin,
  }) =>
      _call('submitFlight', {
        'manual': {
          'origin': origin,
          'destination': destination,
          'date': date,
          if (flightNumber != null && flightNumber.isNotEmpty)
            'flightNumber': flightNumber,
          if (cabin != null) 'cabin': cabin,
        }
      });

  /// Compensa o voo com B2Y Coin (1 coin = 1 kg de CO2).
  static Future<Map<String, dynamic>> compensate(String flightId) =>
      _call('compensateFlight', {'flightId': flightId});
}
