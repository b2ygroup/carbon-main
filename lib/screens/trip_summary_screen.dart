// lib/screens/trip_summary_screen.dart
//
// Tela de fechamento de viagem — mostra o trajeto completo no mapa, o
// resultado de CO2, e o veículo usado. Chamada assim que a viagem é
// finalizada com sucesso.
import 'package:carbon/providers/trip_provider.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';

class TripSummaryScreen extends StatelessWidget {
  final List<LatLng> routePoints;
  final String vehicleDisplayName;
  final String? licensePlate;
  final double distanceKm;
  final TripFinalizationResult result;
  final VoidCallback? onCompensate;

  /// Quando o motorista não compensa (empresa contabiliza), explica no lugar do botão.
  final String? accountingNote;

  const TripSummaryScreen({
    super.key,
    required this.routePoints,
    required this.vehicleDisplayName,
    required this.licensePlate,
    required this.distanceKm,
    required this.result,
    this.onCompensate,
    this.accountingNote,
  });

  @override
  Widget build(BuildContext context) {
    final bool isEmission = result.isEmission;
    final Color resultColor =
        isEmission ? Colors.orangeAccent : Colors.greenAccent[400]!;

    LatLngBounds? bounds;
    if (routePoints.length > 1) {
      bounds = LatLngBounds.fromPoints(routePoints);
    }

    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title:
            Text('Viagem Concluída', style: GoogleFonts.orbitron(fontSize: 16)),
        backgroundColor: const Color(0xFF1A1A1A),
        elevation: 0,
        automaticallyImplyLeading: false,
      ),
      body: Column(
        children: [
          Expanded(
            flex: 5,
            child: routePoints.length > 1
                ? FlutterMap(
                    options: MapOptions(
                      initialCameraFit: bounds != null
                          ? CameraFit.bounds(
                              bounds: bounds, padding: const EdgeInsets.all(40))
                          : null,
                      initialCenter: routePoints.first,
                      initialZoom: 15,
                    ),
                    children: [
                      TileLayer(
                        urlTemplate:
                            'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.b2ygroup.carbonmain',
                      ),
                      PolylineLayer(polylines: [
                        Polyline(
                            points: routePoints,
                            strokeWidth: 5,
                            color: resultColor),
                      ]),
                      MarkerLayer(markers: [
                        Marker(
                          point: routePoints.first,
                          width: 30,
                          height: 30,
                          child: const Icon(Icons.trip_origin,
                              color: Colors.white, size: 26),
                        ),
                        Marker(
                          point: routePoints.last,
                          width: 34,
                          height: 34,
                          child: Icon(Icons.flag, color: resultColor, size: 30),
                        ),
                      ]),
                    ],
                  )
                : const Center(
                    child: Text('Trajeto não disponível pra desenhar no mapa.',
                        style: TextStyle(color: Colors.white54))),
          ),
          Expanded(
            flex: 4,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(20),
              decoration: const BoxDecoration(
                color: Color(0xFF1A1A1A),
                borderRadius: BorderRadius.only(
                    topLeft: Radius.circular(24),
                    topRight: Radius.circular(24)),
              ),
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.directions_car,
                            color: Colors.white70, size: 22),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(licensePlate ?? '—',
                                  style: GoogleFonts.orbitron(
                                      color: Colors.white,
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold)),
                              Text(vehicleDisplayName,
                                  style: const TextStyle(
                                      color: Colors.white54, fontSize: 12)),
                            ],
                          ),
                        ),
                        Text('${distanceKm.toStringAsFixed(1)} km',
                            style: GoogleFonts.orbitron(
                                color: Colors.white,
                                fontSize: 18,
                                fontWeight: FontWeight.bold)),
                      ],
                    ),
                    const Divider(color: Colors.white24, height: 28),
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          isEmission ? 'CO₂ Emitido' : 'CO₂ Sequestrado',
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 14),
                        ),
                        Text(
                          '${isEmission ? result.co2EmittedKg.toStringAsFixed(2) : result.co2SavedKg.toStringAsFixed(2)} kg',
                          style: GoogleFonts.orbitron(
                              color: resultColor,
                              fontSize: 18,
                              fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    if (!isEmission && result.creditsEarned > 0) ...[
                      const SizedBox(height: 10),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          const Text('B2Y Coins Ganhos',
                              style: TextStyle(
                                  color: Colors.white70, fontSize: 14)),
                          Text('+${result.creditsEarned.toStringAsFixed(4)}',
                              style: GoogleFonts.orbitron(
                                  color: Colors.amberAccent,
                                  fontSize: 16,
                                  fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ],
                    const SizedBox(height: 24),
                    if (accountingNote != null)
                      Container(
                        padding: const EdgeInsets.all(14),
                        margin: const EdgeInsets.only(bottom: 4),
                        decoration: BoxDecoration(
                          color: Colors.white.withAlpha(12),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.white24),
                        ),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Icon(Icons.business_outlined,
                                color: Colors.cyanAccent, size: 20),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Text(accountingNote!,
                                  style: const TextStyle(
                                      color: Colors.white70,
                                      fontSize: 13,
                                      height: 1.4)),
                            ),
                          ],
                        ),
                      ),
                    if (onCompensate != null)
                      ElevatedButton.icon(
                        icon: const Icon(Icons.shield),
                        label: const Text('Compensar Agora'),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: Colors.green[700],
                          foregroundColor: Colors.white,
                          minimumSize: const Size(double.infinity, 50),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(14)),
                        ),
                        onPressed: () {
                          Navigator.of(context).pop();
                          onCompensate?.call();
                        },
                      ),
                    const SizedBox(height: 10),
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.white70,
                        minimumSize: const Size(double.infinity, 46),
                        side: const BorderSide(color: Colors.white24),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: () => Navigator.of(context).pop(),
                      child: const Text('Fechar'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
