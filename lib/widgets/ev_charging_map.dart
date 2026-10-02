// lib/widgets/ev_charging_map.dart
//
// Mapa real de eletropostos próximos, via Open Charge Map — substitui o
// MinimapPlaceholder simulado que existia antes.
import 'package:carbon/services/ev_charging_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart' as ll;

class EvChargingMap extends StatefulWidget {
  final double height;
  const EvChargingMap({super.key, this.height = 220});

  @override
  State<EvChargingMap> createState() => _EvChargingMapState();
}

class _EvChargingMapState extends State<EvChargingMap> {
  static const Color accentColor = Color(0xFF00E6A8);

  bool _isLoading = true;
  String? _errorMessage;
  ll.LatLng? _center;
  List<ChargingStation> _stations = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      bool enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) {
        setState(() {
          _errorMessage = 'Ative o GPS pra ver eletropostos perto de você.';
          _isLoading = false;
        });
        return;
      }
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        setState(() {
          _errorMessage = 'Permissão de localização negada.';
          _isLoading = false;
        });
        return;
      }

      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.medium,
        timeLimit: const Duration(seconds: 10),
      );
      final center = ll.LatLng(position.latitude, position.longitude);

      final stations = await EvChargingService().getNearbyStations(
        latitude: position.latitude,
        longitude: position.longitude,
      );

      if (mounted) {
        setState(() {
          _center = center;
          _stations = stations;
          _isLoading = false;
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _errorMessage = 'Não foi possível carregar eletropostos: $e';
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        height: widget.height,
        child: _buildContent(),
      ),
    );
  }

  Widget _buildContent() {
    if (_isLoading) {
      return Container(
        color: Colors.grey[900],
        child:
            const Center(child: CircularProgressIndicator(color: accentColor)),
      );
    }
    if (_errorMessage != null || _center == null) {
      return Container(
        color: Colors.grey[900],
        padding: const EdgeInsets.all(16),
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.ev_station_outlined,
                  color: Colors.white38, size: 28),
              const SizedBox(height: 8),
              Text(
                _errorMessage ?? 'Não foi possível localizar eletropostos.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white54, fontSize: 12),
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: _load,
                child: const Text('Tentar de novo',
                    style: TextStyle(color: accentColor)),
              ),
            ],
          ),
        ),
      );
    }

    return Stack(
      children: [
        FlutterMap(
          options: MapOptions(
            initialCenter: _center!,
            initialZoom: 12,
          ),
          children: [
            TileLayer(
              urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
              userAgentPackageName: 'com.b2ygroup.carbonmain',
            ),
            MarkerLayer(
              markers: [
                Marker(
                  point: _center!,
                  width: 22,
                  height: 22,
                  child: const Icon(Icons.my_location,
                      color: Colors.cyanAccent, size: 22),
                ),
                for (final station in _stations)
                  Marker(
                    point: ll.LatLng(station.latitude, station.longitude),
                    width: 34,
                    height: 34,
                    child: GestureDetector(
                      onTap: () => _showStationInfo(station),
                      child: Container(
                        decoration: const BoxDecoration(
                          shape: BoxShape.circle,
                          color: accentColor,
                        ),
                        child: const Icon(Icons.ev_station,
                            color: Colors.black, size: 18),
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
        Positioned(
          top: 8,
          left: 8,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: Colors.black.withValues(alpha: 0.65),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Text(
              '${_stations.length} eletroposto(s) próximo(s)',
              style: const TextStyle(color: Colors.white, fontSize: 11),
            ),
          ),
        ),
      ],
    );
  }

  void _showStationInfo(ChargingStation station) {
    showModalBottomSheet(
      context: context,
      backgroundColor: Colors.grey[900],
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(16)),
      ),
      builder: (ctx) => Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                const Icon(Icons.ev_station, color: accentColor, size: 26),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    station.title,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 16,
                        fontWeight: FontWeight.bold),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 10),
            if (station.operatorName != null)
              Text('Operadora: ${station.operatorName}',
                  style: const TextStyle(color: Colors.white70, fontSize: 13)),
            if (station.addressLine != null)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text(station.addressLine!,
                    style:
                        const TextStyle(color: Colors.white54, fontSize: 12.5)),
              ),
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                  '${station.connectionsCount} conector(es) disponível(is)',
                  style:
                      const TextStyle(color: Colors.white54, fontSize: 12.5)),
            ),
          ],
        ),
      ),
    );
  }
}
