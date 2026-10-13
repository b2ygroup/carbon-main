// lib/services/segment_service.dart
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';

class SegmentException implements Exception {
  final String message;
  SegmentException(this.message);

  @override
  String toString() => message;
}

class SegmentInfo {
  final String key;
  final String title;
  final String navLabel;
  final String description;
  final IconData icon;
  final IconData selectedIcon;
  final Color color;

  const SegmentInfo({
    required this.key,
    required this.title,
    required this.navLabel,
    required this.description,
    required this.icon,
    required this.selectedIcon,
    required this.color,
  });
}

class SegmentCatalog {
  /// A ordem aqui é a ordem das abas na barra de navegação.
  static const List<SegmentInfo> all = [
    SegmentInfo(
      key: 'vehicle',
      title: 'Veículos e frota',
      navLabel: 'Veículos',
      description:
          'Monitore viagens por GPS, acompanhe a frota e compense as emissões.',
      icon: Icons.directions_car_outlined,
      selectedIcon: Icons.directions_car,
      color: Colors.cyanAccent,
    ),
    SegmentInfo(
      key: 'construction',
      title: 'Obras e construção',
      navLabel: 'Obras',
      description:
          'Meça o carbono dos materiais pelas notas fiscais e registre reduções da obra.',
      icon: Icons.apartment_outlined,
      selectedIcon: Icons.apartment,
      color: Colors.amberAccent,
    ),
    SegmentInfo(
      key: 'forest',
      title: 'Área de mata',
      navLabel: 'Mata',
      description:
          'Cadastre áreas de mata preservada e acompanhe o monitoramento por satélite.',
      icon: Icons.forest_outlined,
      selectedIcon: Icons.forest,
      color: Colors.greenAccent,
    ),
  ];

  static SegmentInfo byKey(String key) => all.firstWhere((s) => s.key == key);

  /// Remove valores desconhecidos e duplicados e devolve na ordem do catálogo.
  static List<String> normalize(Iterable<dynamic> raw) {
    final wanted = raw.map((e) => e.toString()).toSet();
    return all.where((s) => wanted.contains(s.key)).map((s) => s.key).toList();
  }
}

class SegmentService {
  static final FirebaseFunctions _functions =
      FirebaseFunctions.instanceFor(region: 'southamerica-east1');

  static List<String> _parse(dynamic data) {
    final raw = data is Map ? data['segments'] : null;
    return SegmentCatalog.normalize(raw is List ? raw : const <dynamic>[]);
  }

  static Future<List<String>> load() async {
    try {
      final result =
          await _functions.httpsCallable('getUserSegments').call<dynamic>();
      return _parse(result.data);
    } on FirebaseFunctionsException catch (e) {
      throw SegmentException(
          e.message ?? 'Erro ao falar com o servidor (${e.code}).');
    } catch (_) {
      throw SegmentException(
          'Não foi possível carregar. Verifique a conexão e tente de novo.');
    }
  }

  static Future<List<String>> save(List<String> segments) async {
    try {
      final result = await _functions
          .httpsCallable('setUserSegments')
          .call<dynamic>({'segments': segments});
      return _parse(result.data);
    } on FirebaseFunctionsException catch (e) {
      throw SegmentException(
          e.message ?? 'Erro ao falar com o servidor (${e.code}).');
    } catch (_) {
      throw SegmentException(
          'Não foi possível salvar. Verifique a conexão e tente de novo.');
    }
  }
}
