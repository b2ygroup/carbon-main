// lib/services/ev_charging_service.dart
//
// Cliente pra Open Charge Map — banco global de eletropostos, gratuito,
// sem precisar de Cloud Function (a OCM aceita chamada direta do app).
import 'dart:convert';
import 'package:http/http.dart' as http;

class ChargingStation {
  final String title;
  final double latitude;
  final double longitude;
  final String? operatorName;
  final String? addressLine;
  final int connectionsCount;

  ChargingStation({
    required this.title,
    required this.latitude,
    required this.longitude,
    this.operatorName,
    this.addressLine,
    this.connectionsCount = 0,
  });

  factory ChargingStation.fromJson(Map<String, dynamic> json) {
    final addressInfo = json['AddressInfo'] as Map<String, dynamic>?;
    final connections = json['Connections'] as List?;
    return ChargingStation(
      title: (addressInfo?['Title'] as String?)?.trim().isNotEmpty == true
          ? addressInfo!['Title'] as String
          : 'Eletroposto',
      latitude: (addressInfo?['Latitude'] as num?)?.toDouble() ?? 0.0,
      longitude: (addressInfo?['Longitude'] as num?)?.toDouble() ?? 0.0,
      operatorName:
          (json['OperatorInfo'] as Map<String, dynamic>?)?['Title'] as String?,
      addressLine: addressInfo?['AddressLine1'] as String?,
      connectionsCount: connections?.length ?? 0,
    );
  }
}

class EvChargingService {
  static const _apiKey = 'dd088051-bf67-4914-883a-9b03dcff8d22';
  static const _baseUrl = 'https://api.openchargemap.io/v3/poi';

  Future<List<ChargingStation>> getNearbyStations({
    required double latitude,
    required double longitude,
    double distanceKm = 15,
    int maxResults = 40,
  }) async {
    final url = Uri.parse(
        '$_baseUrl/?output=json&latitude=$latitude&longitude=$longitude&distance=$distanceKm&distanceunit=km&maxresults=$maxResults&compact=true&verbose=false&key=$_apiKey');

    final response = await http.get(url, headers: {
      'User-Agent': 'B2YCarbon/1.0',
    });

    if (response.statusCode != 200) {
      throw Exception(
          'Não foi possível carregar eletropostos (${response.statusCode}).');
    }

    final List data = json.decode(response.body);
    return data
        .map((item) => ChargingStation.fromJson(item as Map<String, dynamic>))
        .where((s) => s.latitude != 0.0 && s.longitude != 0.0)
        .toList();
  }
}
