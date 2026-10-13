// lib/screens/signup/company_discovery_screen.dart
//
// Discovery da empresa. Também recupera a escolha feita na tela de
// Jornada (antes do PF/PJ), guardada temporariamente via SharedPreferences.
//
// Se a empresa escolheu jornadas e nenhuma delas envolve veículos (ex.: só
// Obras e Construção ou só Área de Mata), as perguntas de frota são puladas:
// a escolha é gravada e o app volta à raiz, onde o AuthGate abre a casca de
// navegação. Sem jornada escolhida, o comportamento antigo continua.

import 'package:carbon/screens/signup/company_vehicle_screen.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';

class CompanyDiscoveryScreen extends StatefulWidget {
  final User user;
  const CompanyDiscoveryScreen({super.key, required this.user});

  @override
  State<CompanyDiscoveryScreen> createState() => _CompanyDiscoveryScreenState();
}

class _CompanyDiscoveryScreenState extends State<CompanyDiscoveryScreen> {
  static const Color primaryColor = Color(0xFF00BFFF);
  static const Color secondaryColor = Color(0xFF00FFFF);
  static const List<String> _vehicleJourneys = [
    'dirigir_ganhar',
    'empresas_frota',
  ];

  bool _checking = true;
  bool _isSaving = false;
  String? _selectedFleetSize;

  final List<String> _fleetSizeOptions = [
    '1 a 5',
    '6 a 20',
    '21 a 100',
    'Mais de 100'
  ];

  final Map<String, String> _vehicleTypeOptions = {
    'Carro': 'Carro',
    'Moto': 'Moto',
    'Caminhao': 'Caminhão',
    'Onibus': 'Ônibus',
    'Barco': 'Barco',
    'Aviao': 'Avião',
  };
  final Set<String> _selectedVehicleTypes = {};

  bool get _canContinue =>
      _selectedFleetSize != null && _selectedVehicleTypes.isNotEmpty;

  @override
  void initState() {
    super.initState();
    _decideFlow();
  }

  Future<void> _decideFlow() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      final pending = prefs.getStringList('pendingJourneySelection') ?? [];
      final needsFleet = pending.isEmpty ||
          pending.any((journey) => _vehicleJourneys.contains(journey));
      if (!needsFleet) {
        await _finishWithoutFleet(prefs, pending);
        return;
      }
    } catch (e) {
      debugPrint('Erro ao decidir fluxo do discovery da empresa: $e');
    }
    if (mounted) setState(() => _checking = false);
  }

  Future<void> _finishWithoutFleet(
      SharedPreferences prefs, List<String> pending) async {
    try {
      await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.user.uid)
          .update({
        'discoveryData': {
          'initialJourneySelection': pending,
          'answeredAt': FieldValue.serverTimestamp(),
        },
      });
      await prefs.remove('pendingJourneySelection');
    } catch (e) {
      debugPrint('Erro ao salvar discovery da empresa sem frota: $e');
      // Não bloqueia o cadastro por causa disso.
    }
    if (mounted) {
      Navigator.of(context).popUntil((route) => route.isFirst);
    }
  }

  Future<void> _saveAndContinue() async {
    setState(() => _isSaving = true);
    try {
      final prefs = await SharedPreferences.getInstance();
      final pendingJourneys =
          prefs.getStringList('pendingJourneySelection') ?? [];

      await FirebaseFirestore.instance
          .collection('users')
          .doc(widget.user.uid)
          .update({
        'discoveryData': {
          'fleetSize': _selectedFleetSize,
          'vehicleTypes': _selectedVehicleTypes.toList(),
          'initialJourneySelection': pendingJourneys,
          'answeredAt': FieldValue.serverTimestamp(),
        },
      });

      await prefs.remove('pendingJourneySelection');
    } catch (e) {
      debugPrint('Erro ao salvar discovery da empresa: $e');
      // Não bloqueia o cadastro por causa disso — segue o fluxo mesmo se falhar.
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }

    if (mounted) {
      Navigator.of(context).pushReplacement(MaterialPageRoute(
        builder: (_) => CompanyVehicleScreen(user: widget.user),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return Scaffold(
        backgroundColor: Colors.grey[900],
        body: const Center(
          child: CircularProgressIndicator(color: primaryColor),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Conte sobre sua frota',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.w600)),
        backgroundColor: Colors.grey[900],
        automaticallyImplyLeading: false,
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20.0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Isso leva 10 segundos e ajuda a gente a te mostrar as funções certas primeiro.',
                textAlign: TextAlign.center,
                style: GoogleFonts.poppins(color: Colors.white70, fontSize: 14),
              ).animate().fadeIn(),
              const SizedBox(height: 32),
              Text('Quantos veículos sua empresa opera hoje?',
                  style: GoogleFonts.rajdhani(
                      color: primaryColor,
                      fontSize: 18,
                      fontWeight: FontWeight.w600)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _fleetSizeOptions.map((option) {
                  final isSelected = _selectedFleetSize == option;
                  return ChoiceChip(
                    label: Text(option),
                    selected: isSelected,
                    onSelected: (_) =>
                        setState(() => _selectedFleetSize = option),
                    backgroundColor: Colors.white.withValues(alpha: 0.05),
                    selectedColor: primaryColor,
                    labelStyle: TextStyle(
                        color: isSelected ? Colors.black : Colors.white70),
                    side: BorderSide(
                        color: isSelected ? primaryColor : Colors.grey[700]!),
                  );
                }).toList(),
              ).animate().fadeIn(delay: 100.ms),
              const SizedBox(height: 32),
              Text('Quais tipos de veículo vocês usam?',
                  style: GoogleFonts.rajdhani(
                      color: primaryColor,
                      fontSize: 18,
                      fontWeight: FontWeight.w600)),
              Text('(marque todos que se aplicam)',
                  style:
                      GoogleFonts.poppins(color: Colors.white54, fontSize: 12)),
              const SizedBox(height: 12),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: _vehicleTypeOptions.entries.map((entry) {
                  final isSelected = _selectedVehicleTypes.contains(entry.key);
                  return FilterChip(
                    label: Text(entry.value),
                    selected: isSelected,
                    onSelected: (selected) {
                      setState(() {
                        if (selected) {
                          _selectedVehicleTypes.add(entry.key);
                        } else {
                          _selectedVehicleTypes.remove(entry.key);
                        }
                      });
                    },
                    backgroundColor: Colors.white.withValues(alpha: 0.05),
                    selectedColor: secondaryColor,
                    checkmarkColor: Colors.black,
                    labelStyle: TextStyle(
                        color: isSelected ? Colors.black : Colors.white70),
                    side: BorderSide(
                        color: isSelected ? secondaryColor : Colors.grey[700]!),
                  );
                }).toList(),
              ).animate().fadeIn(delay: 200.ms),
              const SizedBox(height: 48),
              _isSaving
                  ? const Center(
                      child: CircularProgressIndicator(color: primaryColor))
                  : ElevatedButton(
                      onPressed: _canContinue ? _saveAndContinue : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor:
                            _canContinue ? primaryColor : Colors.grey[800],
                        foregroundColor:
                            _canContinue ? Colors.black87 : Colors.grey[500],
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
