// lib/widgets/live_trip_map.dart
//
// Mapa ao vivo durante a viagem — reaproveita a rota já rastreada pelo
// TripProvider (mesmo GPS, sem rastreamento duplicado), com um marcador
// se movendo e um card com placa + modelo, no estilo de apps de corrida.
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';

class LiveTripMap extends StatefulWidget {
  final List<LatLng> routePoints;
  final LatLng? currentPosition;
  final String vehicleDisplayName;
  final String? licensePlate;
  final IconData vehicleIcon;
  final Color accentColor;

  const LiveTripMap({
    super.key,
    required this.routePoints,
    required this.currentPosition,
    required this.vehicleDisplayName,
    required this.licensePlate,
    this.vehicleIcon = Icons.directions_car,
    this.accentColor = Colors.cyanAccent,
  });

  @override
  State<LiveTripMap> createState() => _LiveTripMapState();
}

class _LiveTripMapState extends State<LiveTripMap> {
  final MapController _mapController = MapController();

  @override
  void didUpdateWidget(covariant LiveTripMap oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.currentPosition != null &&
        widget.currentPosition != oldWidget.currentPosition) {
      try {
        _mapController.move(
            widget.currentPosition!, _mapController.camera.zoom);
      } catch (_) {
        // Mapa ainda não terminou de inicializar — a próxima atualização
        // de posição tenta de novo, sem quebrar a tela.
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final center = widget.currentPosition ??
        (widget.routePoints.isNotEmpty
            ? widget.routePoints.last
            : const LatLng(-1.4558, -48.4902));

    return ClipRRect(
      borderRadius: BorderRadius.circular(16),
      child: SizedBox(
        height: 220,
        child: Stack(
          children: [
            FlutterMap(
              mapController: _mapController,
              options: MapOptions(
                initialCenter: center,
                initialZoom: 16,
                interactionOptions: const InteractionOptions(
                    flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag),
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.b2ygroup.carbonmain',
                ),
                if (widget.routePoints.length > 1)
                  PolylineLayer(
                    polylines: [
                      Polyline(
                        points: widget.routePoints,
                        strokeWidth: 5,
                        color: widget.accentColor,
                      ),
                    ],
                  ),
                if (widget.currentPosition != null)
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: widget.currentPosition!,
                        width: 40,
                        height: 40,
                        child: Container(
                          decoration: BoxDecoration(
                            color: widget.accentColor,
                            shape: BoxShape.circle,
                            border: Border.all(color: Colors.white, width: 2),
                            boxShadow: [
                              BoxShadow(
                                  color:
                                      widget.accentColor.withValues(alpha: 0.5),
                                  blurRadius: 8)
                            ],
                          ),
                          child: Icon(widget.vehicleIcon,
                              color: Colors.black87, size: 20),
                        ),
                      ),
                    ],
                  ),
              ],
            ),
            Positioned(
              left: 10,
              right: 10,
              bottom: 10,
              child: Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.75),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Row(
                  children: [
                    Icon(widget.vehicleIcon,
                        color: widget.accentColor, size: 22),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            widget.licensePlate ?? '—',
                            style: GoogleFonts.orbitron(
                                color: Colors.white,
                                fontSize: 14,
                                fontWeight: FontWeight.bold),
                          ),
                          Text(
                            widget.vehicleDisplayName,
                            style: const TextStyle(
                                color: Colors.white70, fontSize: 11.5),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
