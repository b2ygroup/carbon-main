// lib/screens/signup/journey_selection_screen.dart
//
// Primeiro ponto de discovery — antes mesmo de PF/PJ, a pessoa vê os
// "produtos" do app e escolhe o que faz sentido pra ela. A escolha é
// guardada temporariamente (SharedPreferences) e recuperada na tela de
// Discovery de cada fluxo (PF ou PJ), sem precisar passar por parâmetro
// através de telas intermediárias que já existiam antes dessa mudança.

import 'package:carbon/screens/signup/account_type_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class JourneySelectionScreen extends StatefulWidget {
  const JourneySelectionScreen({super.key});

  @override
  State<JourneySelectionScreen> createState() => _JourneySelectionScreenState();
}

class _JourneySelectionScreenState extends State<JourneySelectionScreen> {
  static const Color primaryColor = Color(0xFF00BFFF);

  final Set<String> _selectedJourneys = {};
  bool _isContinuing = false;

  final List<Map<String, dynamic>> _journeys = [
    {
      'key': 'area_de_mata',
      'icon': Icons.satellite_alt_outlined,
      'title': 'Área de Mata',
      'description':
          'Registre uma área e compense CO2 com verificação por satélite.',
      'color': Colors.greenAccent[400]!,
    },
    {
      'key': 'dirigir_ganhar',
      'icon': Icons.directions_car_filled_outlined,
      'title': 'Dirigir, Ganhar e Contribuir',
      'description':
          'Rode com seu carro, ganhe ou compense B2Y Coin por viagem.',
      'color': Colors.cyanAccent[400]!,
    },
    {
      'key': 'empresas_frota',
      'icon': Icons.local_shipping_outlined,
      'title': 'Empresas, Caminhão e Frota',
      'description':
          'Gerencie frota, motoristas e emissões — inclusive parado, com motor ligado.',
      'color': Colors.deepOrangeAccent[100]!,
    },
    {
      'key': 'empresas_inventario',
      'icon': Icons.fact_check_outlined,
      'title': 'Empresa: Inventário e Compensação',
      'description':
          'Registre as emissões da empresa por escopo, anexe evidências, exporte o relatório e compense.',
      'color': Colors.tealAccent[200]!,
    },
    {
      'key': 'obras_construcao',
      'icon': Icons.apartment_outlined,
      'title': 'Obras e Construção',
      'description':
          'Meça o carbono dos materiais pelas notas fiscais da obra e registre reduções.',
      'color': Colors.purpleAccent[100]!,
    },
    {
      'key': 'viagens_aereas',
      'icon': Icons.flight_takeoff_outlined,
      'title': 'Voos e Viagens Aéreas',
      'description':
          'Leia o cartão de embarque, meça a emissão do voo e compense.',
      'color': Colors.lightBlueAccent,
    },
    {
      'key': 'reciclagem',
      'icon': Icons.recycling_outlined,
      'title': 'Reciclagem',
      'description': 'Financie o encaminhamento de material reciclável.',
      'color': Colors.amberAccent[400]!,
    },
  ];

  Future<void> _continue() async {
    setState(() => _isContinuing = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(
          'pendingJourneySelection', _selectedJourneys.toList());
    } catch (e) {
      debugPrint('Erro ao guardar seleção de jornada: $e');
      // Não bloqueia o fluxo por causa disso — o Discovery seguinte
      // simplesmente não terá essa lista pré-preenchida.
    }
    if (mounted) {
      Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => const AccountTypeScreen(),
      ));
    }
    if (mounted) setState(() => _isContinuing = false);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const SizedBox(height: 12),
              Text('O que você quer fazer primeiro?',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.orbitron(
                          color: Colors.white,
                          fontSize: 22,
                          fontWeight: FontWeight.bold))
                  .animate()
                  .fadeIn(),
              const SizedBox(height: 8),
              Text('Escolha um ou mais — isso ajuda a gente a te mostrar as telas certas primeiro.',
                      textAlign: TextAlign.center,
                      style: GoogleFonts.poppins(
                          color: Colors.white60, fontSize: 13))
                  .animate()
                  .fadeIn(delay: 100.ms),
              const SizedBox(height: 28),
              Expanded(
                child: ListView.separated(
                  itemCount: _journeys.length,
                  separatorBuilder: (_, __) => const SizedBox(height: 14),
                  itemBuilder: (context, index) {
                    final journey = _journeys[index];
                    final key = journey['key'] as String;
                    final isSelected = _selectedJourneys.contains(key);
                    final color = journey['color'] as Color;

                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        setState(() {
                          if (isSelected) {
                            _selectedJourneys.remove(key);
                          } else {
                            _selectedJourneys.add(key);
                          }
                        });
                      },
                      child: Container(
                        padding: const EdgeInsets.all(18),
                        decoration: BoxDecoration(
                          color: isSelected
                              ? color.withValues(alpha: 0.12)
                              : Colors.white.withValues(alpha: 0.04),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                              color: isSelected ? color : Colors.grey[800]!,
                              width: isSelected ? 2 : 1),
                        ),
                        child: Row(
                          children: [
                            Icon(journey['icon'] as IconData,
                                color: color, size: 32),
                            const SizedBox(width: 16),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(journey['title'] as String,
                                      style: GoogleFonts.rajdhani(
                                          color: Colors.white,
                                          fontSize: 17,
                                          fontWeight: FontWeight.bold)),
                                  const SizedBox(height: 4),
                                  Text(journey['description'] as String,
                                      style: GoogleFonts.poppins(
                                          color: Colors.white60,
                                          fontSize: 12.5)),
                                ],
                              ),
                            ),
                            Icon(
                              isSelected
                                  ? Icons.check_circle
                                  : Icons.circle_outlined,
                              color: isSelected ? color : Colors.grey[700],
                            ),
                          ],
                        ),
                      ),
                    ).animate().fadeIn(delay: (150 + index * 80).ms);
                  },
                ),
              ),
              const SizedBox(height: 16),
              _isContinuing
                  ? const Center(
                      child: CircularProgressIndicator(color: primaryColor))
                  : ElevatedButton(
                      onPressed: _selectedJourneys.isEmpty ? null : _continue,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: _selectedJourneys.isEmpty
                            ? Colors.grey[800]
                            : primaryColor,
                        foregroundColor: _selectedJourneys.isEmpty
                            ? Colors.grey[500]
                            : Colors.black87,
                        padding: const EdgeInsets.symmetric(vertical: 16),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12)),
                      ),
                      child: Text('Continuar',
                          style: GoogleFonts.poppins(
                              fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
            ],
          ),
        ),
      ),
    );
  }
}
