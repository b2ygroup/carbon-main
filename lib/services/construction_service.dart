// lib/services/construction_service.dart
import 'package:cloud_functions/cloud_functions.dart';

class ConstructionException implements Exception {
  final String message;
  ConstructionException(this.message);

  @override
  String toString() => message;
}

class ConstructionService {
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
      throw ConstructionException(
          e.message ?? 'Erro ao falar com o servidor (${e.code}).');
    } catch (_) {
      throw ConstructionException(
          'Não foi possível concluir. Verifique a conexão e tente de novo.');
    }
  }

  static Future<Map<String, dynamic>> overview() =>
      _call('getConstructionOverview');

  static Future<void> registerCompany(Map<String, dynamic> data) =>
      _call('registerConstructionCompany', data);

  static Future<String> createSite(Map<String, dynamic> data) async {
    final r = await _call('createConstructionSite', data);
    return (r['siteId'] ?? '').toString();
  }

  static Future<Map<String, dynamic>> summary(String siteId) =>
      _call('getConstructionSummary', {'siteId': siteId});

  static Future<Map<String, dynamic>> importInvoice(
          String siteId, String xml) =>
      _call('importConstructionInvoice', {'siteId': siteId, 'xml': xml});

  static Future<void> setItemWeight(
          String chave, int nItem, double kgPorUnidade) =>
      _call('setConstructionItemWeight',
          {'chave': chave, 'nItem': nItem, 'kgPorUnidade': kgPorUnidade});

  static Future<void> submitClaim(Map<String, dynamic> data) =>
      _call('submitConstructionClaim', data);
}
