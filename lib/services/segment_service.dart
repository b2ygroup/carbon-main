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
    SegmentInfo(
      key: 'flight',
      title: 'Voos e viagens aéreas',
      navLabel: 'Voos',
      description:
          'Leia o cartão de embarque, meça a emissão do voo e compense com B2Y Coin.',
      icon: Icons.flight_takeoff_outlined,
      selectedIcon: Icons.flight_takeoff,
      color: Colors.lightBlueAccent,
    ),
    SegmentInfo(
      key: 'recycling',
      title: 'Reciclagem',
      navLabel: 'Reciclagem',
      description:
          'Envie o comprovante de destinação (MTR, CDF ou nota fiscal) e acompanhe a análise.',
      icon: Icons.recycling_outlined,
      selectedIcon: Icons.recycling,
      color: Color(0xFFFFC107),
    ),
    SegmentInfo(
      key: 'inventory',
      title: 'Inventário e compensação',
      navLabel: 'Inventário',
      description:
          'Registre as emissões da empresa por escopo, exporte o relatório e compense com B2Y Coin.',
      icon: Icons.fact_check_outlined,
      selectedIcon: Icons.fact_check,
      color: Colors.tealAccent,
    ),
    SegmentInfo(
      key: 'finance',
      title: 'Financiamento sustentável',
      navLabel: 'Crédito',
      description:
          'Monte o dossiê de provas, laudos e satélite que o banco pede para liberar crédito verde: mata, frota, indústria e ESG.',
      icon: Icons.request_quote_outlined,
      selectedIcon: Icons.request_quote,
      color: Color(0xFF3DF5A8),
    ),
    SegmentInfo(
      key: 'project',
      title: 'Projetos de carbono',
      navLabel: 'Projetos',
      description:
          'Estruture o projeto, peça e organize os documentos, controle cada etapa até o registro e monte a pasta de entrega para o validador ou o comprador.',
      icon: Icons.folder_special_outlined,
      selectedIcon: Icons.folder_special,
      color: Color(0xFF7CF29A),
    ),
    SegmentInfo(
      key: 'bank',
      title: 'Banco: extrato de carbono',
      navLabel: 'Banco',
      description:
          'Demonstração para bancos: a pegada das compras e de todas as frentes (veículos, obras, mata, voos, indústria), meta, PIX e certificado.',
      icon: Icons.account_balance_outlined,
      selectedIcon: Icons.account_balance,
      color: Colors.lightGreenAccent,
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
