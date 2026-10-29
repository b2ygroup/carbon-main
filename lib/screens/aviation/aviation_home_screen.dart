// lib/screens/aviation/aviation_home_screen.dart
import 'package:carbon/screens/aviation/aviation_add_flight_screen.dart';
import 'package:carbon/services/aviation_service.dart';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

class AviationHomeScreen extends StatefulWidget {
  const AviationHomeScreen({super.key});

  @override
  State<AviationHomeScreen> createState() => _AviationHomeScreenState();
}

class _AviationHomeScreenState extends State<AviationHomeScreen> {
  late Future<Map<String, dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = AviationService.listMyFlights();
  }

  void _reload() {
    setState(() {
      _future = AviationService.listMyFlights();
    });
  }

  Future<void> _addFlight() async {
    final ok = await Navigator.of(context).push<bool>(
        MaterialPageRoute(builder: (_) => const AviationAddFlightScreen()));
    if (ok == true) _reload();
  }

  String _brDate(String? iso) {
    if (iso == null || iso.length < 10) return '';
    return '${iso.substring(8, 10)}/${iso.substring(5, 7)}/${iso.substring(0, 4)}';
  }

  Future<void> _compensate(Map<String, dynamic> flight) async {
    final kg = AviationService.asDouble(flight['co2Kg']);
    final confirm = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Compensar este voo?'),
        content: Text(
            '${flight['origin']} → ${flight['destination']}\n\nSerão usados ${kg.toStringAsFixed(2)} B2Y Coins (1 coin = 1 kg de CO₂). A compensação fica registrada na plataforma.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar')),
          ElevatedButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('Compensar')),
        ],
      ),
    );
    if (confirm != true || !mounted) return;
    try {
      await AviationService.compensate((flight['id'] ?? '').toString());
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Voo compensado e registrado.'),
          backgroundColor: Colors.green));
      _reload();
    } on AviationException catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(e.message), backgroundColor: Colors.redAccent));
    }
  }

  Widget _statusChip(Map<String, dynamic> flight) {
    String label;
    Color color;
    if (flight['offsetStatus'] == 'recorded') {
      label = 'Compensado';
      color = Colors.greenAccent;
    } else if (flight['flaggedForReview'] == true) {
      label = 'Em revisão';
      color = Colors.orangeAccent;
    } else {
      label = 'A compensar';
      color = Colors.lightBlueAccent;
    }
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: color.withAlpha(36),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: color.withAlpha(120)),
      ),
      child: Text(label,
          style: TextStyle(
              color: color, fontSize: 12, fontWeight: FontWeight.w600)),
    );
  }

  Widget _summary(Map<String, dynamic> totals) {
    final total = AviationService.asDouble(totals['totalKg']);
    final offset = AviationService.asDouble(totals['offsetKg']);
    final pending = AviationService.asDouble(totals['pendingKg']);
    Widget cell(String label, double value, Color color) => Expanded(
          child: Column(
            children: [
              Text(value.toStringAsFixed(1),
                  style: GoogleFonts.rajdhani(
                      fontSize: 26, fontWeight: FontWeight.bold, color: color)),
              Text(label,
                  style: const TextStyle(color: Colors.white60, fontSize: 12)),
            ],
          ),
        );
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: const Color(0xFF1E1C27),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('Emissões de voos (kg de CO₂)',
              style: GoogleFonts.rajdhani(
                  fontSize: 18, fontWeight: FontWeight.bold)),
          const SizedBox(height: 12),
          Row(children: [
            cell('Total', total, Colors.white),
            cell('Compensado', offset, Colors.greenAccent),
            cell('Pendente', pending, Colors.lightBlueAccent),
          ]),
          const SizedBox(height: 12),
          const Text(
              'Fatores de emissão iniciais, em validação. Cada cartão de embarque conta uma única vez.',
              style: TextStyle(color: Colors.white54, fontSize: 12)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text('Voos',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addFlight,
        icon: const Icon(Icons.add),
        label: const Text('Adicionar voo'),
      ),
      body: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState != ConnectionState.done) {
            return const Center(child: CircularProgressIndicator());
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(snapshot.error.toString(),
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white70)),
                    const SizedBox(height: 14),
                    ElevatedButton(
                        onPressed: _reload,
                        child: const Text('Tentar de novo')),
                  ],
                ),
              ),
            );
          }
          final data = snapshot.data ?? <String, dynamic>{};
          final flights = AviationService.asList(data['flights']);
          final totals = AviationService.asMap(data['totals']);

          if (flights.isEmpty) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(28),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.flight_takeoff,
                        size: 56, color: Colors.lightBlueAccent),
                    const SizedBox(height: 14),
                    Text('Nenhum voo registrado',
                        style: GoogleFonts.rajdhani(
                            fontSize: 22, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    const Text(
                        'Leia o cartão de embarque para medir a emissão do voo com comprovante e compensar com B2Y Coin.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: Colors.white70)),
                  ],
                ),
              ),
            );
          }

          return RefreshIndicator(
            onRefresh: () async => _reload(),
            child: ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 96),
              itemCount: flights.length + 1,
              separatorBuilder: (_, __) => const SizedBox(height: 10),
              itemBuilder: (context, index) {
                if (index == 0) return _summary(totals);
                final flight = flights[index - 1];
                final kg = AviationService.asDouble(flight['co2Kg']);
                final canCompensate = flight['offsetStatus'] != 'recorded' &&
                    flight['flaggedForReview'] != true;
                final evidence = flight['evidence'] == 'boarding_pass'
                    ? 'Com cartão de embarque'
                    : 'Sem comprovante';
                return Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E1C27),
                    borderRadius: BorderRadius.circular(16),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Expanded(
                            child: Text(
                                '${flight['origin']} → ${flight['destination']}',
                                style: GoogleFonts.rajdhani(
                                    fontSize: 22,
                                    fontWeight: FontWeight.bold)),
                          ),
                          _statusChip(flight),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                          '${flight['originCity']} → ${flight['destinationCity']}',
                          style: const TextStyle(
                              color: Colors.white60, fontSize: 13)),
                      const SizedBox(height: 8),
                      Text(
                          '${_brDate(flight['flightDate']?.toString())} · ${AviationService.asDouble(flight['distanceKm']).round()} km · $evidence',
                          style: const TextStyle(
                              color: Colors.white70, fontSize: 13)),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Text('${kg.toStringAsFixed(1)} kg CO₂',
                              style: GoogleFonts.rajdhani(
                                  fontSize: 20,
                                  fontWeight: FontWeight.bold,
                                  color: Colors.lightBlueAccent)),
                          const Spacer(),
                          if (canCompensate)
                            ElevatedButton(
                                onPressed: () => _compensate(flight),
                                child: const Text('Compensar')),
                        ],
                      ),
                    ],
                  ),
                );
              },
            ),
          );
        },
      ),
    );
  }
}
