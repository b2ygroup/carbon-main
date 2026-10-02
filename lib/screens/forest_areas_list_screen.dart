// lib/screens/forest_areas_list_screen.dart
import 'package:carbon/models/biome_carbon_factors.dart';
import 'package:carbon/screens/forest_area_create_screen.dart';
import 'package:carbon/services/forest_area_service.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';

class ForestAreasListScreen extends StatefulWidget {
  final String? companyId;
  final String? companyName;

  const ForestAreasListScreen({super.key, this.companyId, this.companyName});

  @override
  State<ForestAreasListScreen> createState() => _ForestAreasListScreenState();
}

class _ForestAreasListScreenState extends State<ForestAreasListScreen> {
  static const Color primaryColor = Color(0xFF00BFFF);
  final _service = ForestAreaService();
  final _numberFormatter = NumberFormat("#,##0.0", "pt_BR");
  final Set<String> _checkingIds = {};

  Future<void> _runCheck(String areaId) async {
    setState(() => _checkingIds.add(areaId));
    try {
      final result = await _service.checkSatellite(areaId);
      if (mounted) {
        final status = result['status'] as String?;
        final alerts = (result['alertsFound'] as num?)?.toInt() ?? 0;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(status == 'alert'
              ? '⚠ $alerts alerta(s) de desmatamento detectado(s) por satélite.'
              : 'Nenhum alerta de desmatamento detectado — área monitorada, tudo certo.'),
          backgroundColor: status == 'alert' ? Colors.redAccent : Colors.green,
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro na checagem: $e'),
            backgroundColor: Colors.redAccent));
      }
    } finally {
      if (mounted) setState(() => _checkingIds.remove(areaId));
    }
  }

  @override
  Widget build(BuildContext context) {
    final stream = widget.companyId != null
        ? _service.streamCompanyAreas(widget.companyId!)
        : _service.streamMyAreas();

    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text(
            widget.companyName != null
                ? 'Área de Mata — ${widget.companyName}'
                : 'Área de Mata',
            style: GoogleFonts.orbitron()),
        backgroundColor: Colors.black.withValues(alpha: 0.3),
        elevation: 0,
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: primaryColor,
        foregroundColor: Colors.black,
        icon: const Icon(Icons.add_location_alt_outlined),
        label: const Text('Nova Área'),
        onPressed: () async {
          final created = await Navigator.of(context).push<bool>(
              MaterialPageRoute(
                  builder: (ctx) => const ForestAreaCreateScreen()));
          if (created == true && mounted) setState(() {});
        },
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: stream,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
                child: SpinKitFadingCircle(color: primaryColor, size: 40));
          }
          if (snapshot.hasError) {
            return Center(
                child: Text('Erro ao carregar áreas: ${snapshot.error}',
                    style: const TextStyle(color: Colors.redAccent)));
          }
          final docs = snapshot.data?.docs ?? [];
          if (docs.isEmpty) {
            return const Center(
                child: Text('Nenhuma área registrada ainda.',
                    style: TextStyle(color: Colors.white70, fontSize: 16)));
          }
          return ListView.builder(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 90),
            itemCount: docs.length,
            itemBuilder: (context, index) {
              final data = docs[index].data() as Map<String, dynamic>;
              final areaId = docs[index].id;
              final bioma = biomaFromString(data['biome']);
              final status =
                  data['lastCheckStatus'] as String? ?? 'never_checked';
              final isChecking = _checkingIds.contains(areaId);

              Color statusColor;
              String statusText;
              switch (status) {
                case 'ok':
                  statusColor = Colors.greenAccent;
                  statusText = 'Sem alertas — área preservada';
                  break;
                case 'alert':
                  statusColor = Colors.redAccent;
                  statusText = 'Alerta de desmatamento detectado';
                  break;
                default:
                  statusColor = Colors.grey;
                  statusText = 'Ainda não verificada por satélite';
              }

              return Card(
                color: Colors.grey[850]?.withAlpha(200),
                margin: const EdgeInsets.symmetric(vertical: 6.0),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                  side: BorderSide(color: Colors.grey[700]!, width: 0.8),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(14.0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.satellite_alt_outlined,
                              color: primaryColor),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(data['name'] ?? 'Área sem nome',
                                style: const TextStyle(
                                    color: Colors.white,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 6),
                      Text(
                        '${bioma?.displayName ?? '?'} • ${_numberFormatter.format((data['areaHectares'] as num?)?.toDouble() ?? 0)} ha • ${_numberFormatter.format((data['co2EquivalentTons'] as num?)?.toDouble() ?? 0)} t CO2e',
                        style: const TextStyle(
                            color: Colors.white60, fontSize: 12.5),
                      ),
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          Icon(Icons.circle, color: statusColor, size: 10),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Text(statusText,
                                style: TextStyle(
                                    color: statusColor,
                                    fontSize: 12.5,
                                    fontWeight: FontWeight.w600)),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      Align(
                        alignment: Alignment.centerRight,
                        child: isChecking
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                            : TextButton.icon(
                                onPressed: () => _runCheck(areaId),
                                icon: const Icon(Icons.satellite_outlined,
                                    size: 18),
                                label: const Text('Verificar Agora'),
                                style: TextButton.styleFrom(
                                    foregroundColor: primaryColor),
                              ),
                      ),
                    ],
                  ),
                ),
              );
            },
          );
        },
      ),
    );
  }
}
