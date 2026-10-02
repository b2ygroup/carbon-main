// lib/screens/company/deforestation_screen.dart
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:carbon/models/biome_carbon_factors.dart';

class DeforestationScreen extends StatefulWidget {
  final String companyId;
  final String companyName;

  const DeforestationScreen({
    super.key,
    required this.companyId,
    required this.companyName,
  });

  @override
  State<DeforestationScreen> createState() => _DeforestationScreenState();
}

class _DeforestationScreenState extends State<DeforestationScreen> {
  static const Color primaryColor = Color(0xFF00BFFF);
  static const Color secondaryColor = Color(0xFF00FFFF);
  static final Color errorColor = Colors.redAccent[100]!;
  final NumberFormat _numberFormatter = NumberFormat("#,##0.0", "pt_BR");

  Future<void> _showAddRecordDialog() async {
    final formKey = GlobalKey<FormState>();
    final areaController = TextEditingController();
    final locationController = TextEditingController();
    Bioma? selectedBioma;
    bool isSaving = false;

    await showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setDialogState) {
            final double? preview = (selectedBioma != null &&
                    areaController.text.trim().isNotEmpty)
                ? (double.tryParse(
                            areaController.text.trim().replaceAll(',', '.')) ??
                        0) *
                    selectedBioma!.toneladasCO2PorHectare
                : null;

            return AlertDialog(
              backgroundColor: Colors.grey[900],
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
              title: Text('Registrar Área Desmatada',
                  style: GoogleFonts.orbitron(color: primaryColor)),
              content: Form(
                key: formKey,
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      DropdownButtonFormField<Bioma>(
                        initialValue: selectedBioma,
                        dropdownColor: Colors.grey[850],
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                            labelText: 'Bioma',
                            labelStyle: TextStyle(color: Colors.grey)),
                        items: Bioma.values
                            .map((b) => DropdownMenuItem(
                                value: b, child: Text(b.displayName)))
                            .toList(),
                        onChanged: (v) =>
                            setDialogState(() => selectedBioma = v),
                        validator: (v) => v == null ? 'Obrigatório' : null,
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: areaController,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                            labelText: 'Área desmatada (hectares)',
                            labelStyle: TextStyle(color: Colors.grey)),
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        onChanged: (_) => setDialogState(() {}),
                        validator: (v) {
                          final n = double.tryParse(
                              (v ?? '').trim().replaceAll(',', '.'));
                          if (n == null || n <= 0) {
                            return 'Informe um número válido';
                          }
                          return null;
                        },
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: locationController,
                        style: const TextStyle(color: Colors.white),
                        decoration: const InputDecoration(
                            labelText: 'Localização / referência',
                            labelStyle: TextStyle(color: Colors.grey)),
                        validator: (v) => (v == null || v.trim().isEmpty)
                            ? 'Obrigatório'
                            : null,
                      ),
                      if (preview != null) ...[
                        const SizedBox(height: 16),
                        Container(
                          padding: const EdgeInsets.all(12),
                          decoration: BoxDecoration(
                              color: Colors.black26,
                              borderRadius: BorderRadius.circular(10)),
                          child: Text(
                            '≈ ${_numberFormatter.format(preview)} toneladas de CO2e (estimativa)',
                            style: const TextStyle(
                                color: secondaryColor,
                                fontWeight: FontWeight.bold),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              actions: [
                TextButton(
                  onPressed: isSaving ? null : () => Navigator.of(ctx).pop(),
                  child: const Text('Cancelar',
                      style: TextStyle(color: Colors.white70)),
                ),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                      backgroundColor: primaryColor,
                      foregroundColor: Colors.black),
                  onPressed: isSaving
                      ? null
                      : () async {
                          if (!(formKey.currentState?.validate() ?? false) ||
                              selectedBioma == null) {
                            return;
                          }
                          setDialogState(() => isSaving = true);
                          try {
                            final area = double.parse(areaController.text
                                .trim()
                                .replaceAll(',', '.'));
                            await _saveRecord(
                              bioma: selectedBioma!,
                              areaHectares: area,
                              location: locationController.text.trim(),
                            );
                            if (ctx.mounted) Navigator.of(ctx).pop();
                          } catch (e) {
                            setDialogState(() => isSaving = false);
                            if (mounted) {
                              ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                      content: Text('Erro ao salvar: $e'),
                                      backgroundColor: errorColor));
                            }
                          }
                        },
                  child: isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              strokeWidth: 2, color: Colors.black))
                      : const Text('Salvar'),
                ),
              ],
            );
          },
        );
      },
    );
  }

  Future<void> _saveRecord({
    required Bioma bioma,
    required double areaHectares,
    required String location,
  }) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) throw Exception('Usuário não autenticado.');

    final double co2EquivalentTons =
        areaHectares * bioma.toneladasCO2PorHectare;

    await FirebaseFirestore.instance.collection('deforestation_records').add({
      'companyId': widget.companyId,
      'createdByUserId': user.uid,
      'bioma': bioma.name,
      'areaHectares': areaHectares,
      'co2EquivalentTons': co2EquivalentTons,
      'location': location,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Desmatamento — ${widget.companyName}',
            style: GoogleFonts.orbitron()),
        backgroundColor: Colors.black.withValues(alpha: 0.3),
        elevation: 0,
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: primaryColor,
        foregroundColor: Colors.black,
        icon: const Icon(Icons.add_location_alt_outlined),
        label: const Text('Registrar Área'),
        onPressed: _showAddRecordDialog,
      ),
      body: StreamBuilder<QuerySnapshot>(
        stream: FirebaseFirestore.instance
            .collection('deforestation_records')
            .where('companyId', isEqualTo: widget.companyId)
            .orderBy('createdAt', descending: true)
            .snapshots(),
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Center(
                child: SpinKitFadingCircle(color: primaryColor, size: 40));
          }
          if (snapshot.hasError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24.0),
                child: Text('Erro ao carregar registros: ${snapshot.error}',
                    style: const TextStyle(color: Colors.redAccent),
                    textAlign: TextAlign.center),
              ),
            );
          }
          final docs = snapshot.data?.docs ?? [];
          double totalTons = 0;
          double totalHectares = 0;
          for (final d in docs) {
            final data = d.data() as Map<String, dynamic>;
            totalTons += (data['co2EquivalentTons'] as num?)?.toDouble() ?? 0;
            totalHectares += (data['areaHectares'] as num?)?.toDouble() ?? 0;
          }

          return Column(
            children: [
              Container(
                margin: const EdgeInsets.all(12),
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: Colors.grey[850],
                  borderRadius: BorderRadius.circular(14),
                  border:
                      Border.all(color: primaryColor.withValues(alpha: 0.4)),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Total a compensar',
                              style: TextStyle(
                                  color: Colors.white70, fontSize: 13)),
                          const SizedBox(height: 4),
                          Text('${_numberFormatter.format(totalTons)} t CO2e',
                              style: const TextStyle(
                                  color: secondaryColor,
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text('Área total',
                              style: TextStyle(
                                  color: Colors.white70, fontSize: 13)),
                          const SizedBox(height: 4),
                          Text('${_numberFormatter.format(totalHectares)} ha',
                              style: const TextStyle(
                                  color: Colors.white,
                                  fontSize: 22,
                                  fontWeight: FontWeight.bold)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: docs.isEmpty
                    ? const Center(
                        child: Text('Nenhum registro de área ainda.',
                            style:
                                TextStyle(color: Colors.white70, fontSize: 16)))
                    : ListView.builder(
                        padding: const EdgeInsets.fromLTRB(12, 0, 12, 90),
                        itemCount: docs.length,
                        itemBuilder: (context, index) {
                          final data =
                              docs[index].data() as Map<String, dynamic>;
                          final bioma = biomaFromString(data['bioma']);
                          return Card(
                            color: Colors.grey[850]?.withAlpha(200),
                            margin: const EdgeInsets.symmetric(vertical: 6.0),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                              side: BorderSide(
                                  color: Colors.grey[700]!, width: 0.8),
                            ),
                            child: ListTile(
                              leading: const Icon(Icons.forest_outlined,
                                  color: primaryColor),
                              title: Text(
                                  '${_numberFormatter.format((data['areaHectares'] as num?)?.toDouble() ?? 0)} ha — ${bioma?.displayName ?? '?'}',
                                  style: const TextStyle(
                                      color: Colors.white,
                                      fontWeight: FontWeight.bold)),
                              subtitle: Text(
                                  '${data['location'] ?? ''} • ${_numberFormatter.format((data['co2EquivalentTons'] as num?)?.toDouble() ?? 0)} t CO2e',
                                  style:
                                      const TextStyle(color: Colors.white70)),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}
