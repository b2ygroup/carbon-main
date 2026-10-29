// lib/widgets/trip_calculator_widget.dart (COMPLETO E CORRIGIDO)
import 'package:flutter/material.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:carbon/models/vehicle_type_enum.dart';
import 'package:carbon/services/carbon_service.dart';
import 'package:carbon/widgets/indicator_card.dart';
import 'package:google_fonts/google_fonts.dart';

class TripCalculatorWidget extends StatefulWidget {
  const TripCalculatorWidget({super.key});
  @override
  State<TripCalculatorWidget> createState() => _TripCalculatorWidgetState();
}

class _TripCalculatorWidgetState extends State<TripCalculatorWidget> {
  final _formKey = GlobalKey<FormState>();
  final _originController = TextEditingController();
  final _destinationController = TextEditingController();
  String? _selectedVehicleDataString;
  bool _isLoading = false;
  bool _isCalculating = false;
  Map<String, dynamic>? _results;
  List<DropdownMenuItem<String>> _vehicleDropdownItems = [];
  bool _vehiclesLoading = true;
  final CarbonService _carbonService = CarbonService();
  final User? _currentUser = FirebaseAuth.instance.currentUser;

  // Cores Consistentes
  static const Color primaryColor = Color(0xFF00BFFF);
  static const Color secondaryColor = Color(0xFF00FFFF);
  static final Color errorColor = Colors.redAccent[100]!;
  static final Color inputFillColor = Colors.white.withAlpha(13);
  static final Color inputBorderColor = Colors.grey[700]!;
  static final Color labelColor = Colors.grey[400]!;
  static const Color textColor = Colors.white;
  static const Color iconColor = primaryColor;

  @override
  void initState() {
    super.initState();
    if (_currentUser != null) {
      _fetchUserVehicles(_currentUser.uid);
    } else {
      if (mounted) setState(() => _vehiclesLoading = false);
    }
  }

  @override
  void dispose() {
    _originController.dispose();
    _destinationController.dispose();
    super.dispose();
  }

  TextStyle _getValueTextStyle() {
    return GoogleFonts.orbitron(
      color: Colors.white,
      fontSize: 20,
      fontWeight: FontWeight.bold,
      shadows: [
        const Shadow(
          blurRadius: 4.0,
          color: Color.fromARGB(128, 0, 0, 0),
          offset: Offset(1.0, 1.0),
        ),
      ],
    );
  }

  Future<void> _fetchUserVehicles(String userId) async {
    if (!mounted) return;
    setState(() => _vehiclesLoading = true);
    try {
      final snapshot = await FirebaseFirestore.instance
          .collection('vehicles')
          .where('userId', isEqualTo: userId)
          .orderBy('createdAt', descending: true)
          .get();
      final items = snapshot.docs.map((doc) {
        final data = doc.data();
        final type = vehicleTypeFromString(data['type'] as String?);
        final label =
            '${data['make'] ?? '?'} ${data['model'] ?? '?'} (${type?.displayName ?? data['type'] ?? 'Tipo Desconhecido'})';
        final valueString = '${doc.id}|${type?.name ?? ''}';
        return DropdownMenuItem<String>(
            value: valueString,
            child: Text(label, overflow: TextOverflow.ellipsis));
      }).toList();
      if (mounted) {
        setState(() {
          _vehicleDropdownItems = items;
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Erro ao carregar veículos.'),
              backgroundColor: Colors.red),
        );
      }
    } finally {
      if (mounted) setState(() => _vehiclesLoading = false);
    }
  }

  Future<void> _calculateTrip() async {
    final isValid = _formKey.currentState?.validate() ?? false;
    FocusScope.of(context).unfocus();
    if (!isValid) return;

    if (_selectedVehicleDataString == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Selecione um veículo.'),
              backgroundColor: Colors.orange),
        );
      }
      return;
    }

    if (_isCalculating) return;

    setState(() {
      _isCalculating = true;
      _results = null;
    });

    final originText = _originController.text.trim();
    final destinationText = _destinationController.text.trim();
    final parts = _selectedVehicleDataString!.split('|');
    final vehicleId = parts[0];
    final vehicleType =
        vehicleTypeFromString(parts.length > 1 ? parts[1] : null);

    if (vehicleType == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Erro interno: tipo de veículo inválido.'),
              backgroundColor: Colors.red),
        );
        setState(() => _isCalculating = false);
      }
      return;
    }

    double? distanceKm;

    try {
      final res = await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable('getRouteDistance')
          .call<dynamic>({'origin': originText, 'destination': destinationText});
      final m = Map<String, dynamic>.from(res.data as Map);
      if (m['ok'] == true && m['distanceKm'] is num) {
        distanceKm = (m['distanceKm'] as num).toDouble();
      } else if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(m['reason'] == 'not_found'
                  ? 'Não achamos uma rota de carro entre "$originText" e "$destinationText". Escolha as cidades na lista que aparece ao digitar (ex.: Campinas, SP).'
                  : 'O serviço de rotas está indisponível agora. Tente de novo em instantes.'),
              backgroundColor: Colors.orange),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Sem conexão com o serviço de rotas. Verifique a internet e tente de novo.'),
              backgroundColor: Colors.redAccent),
        );
      }
    }

    if (distanceKm == null) {
      if (mounted) setState(() => _isCalculating = false);
      return;
    }

    try {
      final TripCalculationResult impactResults =
          await _carbonService.getTripCalculationResults(
        distanceKm: distanceKm,
        vehicleType: vehicleType,
      );

      if (mounted) {
        setState(() {
          _results = {
            'distance': distanceKm,
            'co2SavedKg': impactResults.co2SavedKg,
            // Rota calculada (sem GPS) não gera moedas: o servidor registra 0.
            'creditsEarned': 0.0,
            'co2EmittedKg': impactResults.co2EmittedKg,
            'compensationCostBRL': impactResults.compensationCostBRL,
            'isEmission': impactResults.isEmission,
            'origin': originText,
            'destination': destinationText,
            'vehicleId': vehicleId,
            'vehicleType': vehicleType,
          };
        });
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Erro ao calcular impacto da rota.'),
              backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isCalculating = false;
        });
      }
    }
  }

  Future<void> _saveManualTrip() async {
    if (_results == null || _currentUser == null) return;

    if (!mounted) return;
    setState(() {
      _isLoading = true;
    });
    await Future.delayed(200.ms);
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable('saveManualTrip')
          .call<dynamic>({
        'vehicleId': _results!['vehicleId'],
        'distanceKm': _results!['distance'],
        'origin': _results!['origin'],
        'destination': _results!['destination'],
      });
      final saved = Map<String, dynamic>.from(res.data as Map);
      final pending = saved['approvalStatus'] == 'pending';

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(pending
                  ? 'Viagem registrada e enviada para aprovação do gestor. Rota calculada não gera B2Y Coins.'
                  : 'Viagem registrada nos seus relatórios. Rota calculada não gera B2Y Coins; para ganhar moedas, use o rastreio por GPS.'),
              duration: const Duration(seconds: 6),
              backgroundColor: Colors.green),
        );
        _originController.clear();
        _destinationController.clear();
        setState(() {
          _results = null;
          _selectedVehicleDataString = null;
        });
      }
    } on FirebaseFunctionsException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
              content: Text(e.message ?? 'Não foi possível salvar o registro.'),
              backgroundColor: Colors.redAccent),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
              content: Text('Erro ao salvar registro. Verifique a conexão.'),
              backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final Color kmColor = Colors.blueAccent[100]!;
    final Color co2Color = Colors.greenAccent[400]!;
    final Color creditsColor = Colors.lightGreenAccent[400]!;
    final Color valueColorPositive = Colors.greenAccent[400]!;
    final Color valueColorNegative = Colors.redAccent[100]!;

    return Card(
      elevation: 4,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      color: Colors.grey[900]?.withAlpha(128),
      child: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Form(
          key: _formKey,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text('Calcular Rota e Impacto',
                  style: GoogleFonts.orbitron(
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                      color: Colors.white)),
              const SizedBox(height: 25),
              if (_vehiclesLoading)
                const Center(
                    child: Padding(
                        padding: EdgeInsets.symmetric(vertical: 16.0),
                        child: CircularProgressIndicator(
                            strokeWidth: 2, color: secondaryColor)))
              else if (_vehicleDropdownItems.isEmpty)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8.0),
                  child: Text(
                    _currentUser == null
                        ? 'Faça login para carregar veículos.'
                        : 'Nenhum veículo cadastrado.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: labelColor),
                  ),
                )
              else
                DropdownButtonFormField<String>(
                  initialValue: _selectedVehicleDataString,
                  items: _vehicleDropdownItems,
                  onChanged: _isCalculating
                      ? null
                      : (String? newValue) {
                          if (newValue != _selectedVehicleDataString &&
                              _results != null) {
                            setState(() => _results = null);
                          }
                          setState(() => _selectedVehicleDataString = newValue);
                        },
                  isExpanded: true,
                  decoration: _inputDecoration(
                    labelText: 'Selecione o Veículo *',
                    prefixIcon: Icons.directions_car_outlined,
                  ),
                  dropdownColor: Colors.grey[850],
                  style: GoogleFonts.poppins(color: textColor, fontSize: 15),
                  validator: (v) =>
                      v == null || v.isEmpty ? 'Selecione um veículo' : null,
                ).animate().fadeIn(),
              const SizedBox(height: 15),
              TextFormField(
                controller: _originController,
                enabled: !_isCalculating,
                style: const TextStyle(color: textColor, fontSize: 15),
                decoration: _inputDecoration(
                    labelText: 'Origem (Ex: São Paulo, SP) *',
                    prefixIcon: Icons.trip_origin),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
              ).animate().fadeIn(delay: 100.ms),
              const SizedBox(height: 12),
              TextFormField(
                controller: _destinationController,
                enabled: !_isCalculating,
                style: const TextStyle(color: textColor, fontSize: 15),
                decoration: _inputDecoration(
                    labelText: 'Destino (Ex: Rio de Janeiro, RJ) *',
                    prefixIcon: Icons.flag_outlined),
                validator: (v) =>
                    (v == null || v.trim().isEmpty) ? 'Obrigatório' : null,
              ).animate().fadeIn(delay: 150.ms),
              const SizedBox(height: 25),
              _isCalculating
                  ? const Center(
                      child: Padding(
                          padding: EdgeInsets.all(8.0),
                          child: SpinKitPulse(color: primaryColor, size: 30.0)))
                  : ElevatedButton.icon(
                      onPressed: _calculateTrip,
                      icon: const Icon(Icons.route_outlined, size: 20),
                      label: const Text('Calcular Rota Real'),
                      style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          backgroundColor: primaryColor,
                          foregroundColor: Colors.black87,
                          textStyle: GoogleFonts.rajdhani(
                              fontSize: 16, fontWeight: FontWeight.bold),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12)),
                          elevation: 4),
                    ).animate().fadeIn(delay: 200.ms).scale(),
              AnimatedSize(
                duration: 300.ms,
                curve: Curves.easeInOut,
                child: _results != null
                    ? Column(
                        children: [
                          const Divider(
                              height: 40,
                              thickness: 0.5,
                              indent: 20,
                              endIndent: 20,
                              color: Colors.grey),
                          Text('Resultados Estimados para a Rota:',
                              style: GoogleFonts.orbitron(
                                  fontSize: 15, color: textColor)),
                          const SizedBox(height: 18),
                          Wrap(
                            spacing: 10,
                            runSpacing: 10,
                            alignment: WrapAlignment.center,
                            children: [
                              IndicatorCard(
                                isLoading: _isCalculating,
                                title: 'DISTÂNCIA REAL',
                                valueWidget: Text(
                                  '${_results!['distance']?.toStringAsFixed(1) ?? 'N/A'} km',
                                  style: _getValueTextStyle(),
                                ),
                                icon: Icons.social_distance_outlined,
                                accentColor: kmColor,
                              ),
                              IndicatorCard(
                                isLoading: _isCalculating,
                                title: _results!['isEmission']
                                    ? 'EMISSÃO CO₂'
                                    : 'CO₂ EVITADO',
                                valueWidget: Text(
                                  '${(_results!['isEmission'] ? _results!['co2EmittedKg'] : _results!['co2SavedKg'])?.toStringAsFixed(2) ?? 'N/A'} kg',
                                  style: _getValueTextStyle(),
                                ),
                                icon: _results!['isEmission']
                                    ? Icons.cloud_upload_outlined
                                    : Icons.shield_moon_outlined,
                                accentColor: _results!['isEmission']
                                    ? valueColorNegative
                                    : co2Color,
                              ),
                              IndicatorCard(
                                isLoading: _isCalculating,
                                title: 'MOEDAS (só no GPS)',
                                valueWidget: Text(
                                  '${_results!['creditsEarned']?.toStringAsFixed(4) ?? 'N/A'}',
                                  style: _getValueTextStyle(),
                                ),
                                icon: Icons.paid_outlined,
                                accentColor: creditsColor,
                              ),
                              IndicatorCard(
                                isLoading: _isCalculating,
                                title: 'CUSTO P/ COMPENSAR',
                                valueWidget: Text(
                                  'R\$ ${_results!['compensationCostBRL']?.toStringAsFixed(2) ?? 'N/A'}',
                                  style: _getValueTextStyle(),
                                ),
                                icon: Icons.attach_money_outlined,
                                accentColor:
                                    (_results!['compensationCostBRL'] ?? 0) > 0
                                        ? valueColorNegative
                                        : valueColorPositive,
                              ),
                            ],
                          ),
                          const SizedBox(height: 25),
                          if (!_isLoading && !_isCalculating)
                            Center(
                                child: TextButton.icon(
                              onPressed: _saveManualTrip,
                              icon:
                                  const Icon(Icons.save_alt_rounded, size: 18),
                              label: const Text('Registrar Viagem Calculada'),
                              style: TextButton.styleFrom(
                                  foregroundColor: secondaryColor,
                                  textStyle: GoogleFonts.rajdhani(
                                      fontWeight: FontWeight.w600)),
                            ))
                          else if (_isLoading)
                            const Center(
                                child: Padding(
                                    padding: EdgeInsets.all(8.0),
                                    child: SizedBox(
                                        height: 24,
                                        width: 24,
                                        child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                            color: secondaryColor)))),
                        ],
                      )
                    : const SizedBox.shrink(),
              ).animate().fadeIn(delay: 200.ms)
            ],
          ),
        ),
      ),
    );
  }

  InputDecoration _inputDecoration(
      {required String labelText, required IconData prefixIcon}) {
    return InputDecoration(
        labelText: labelText,
        labelStyle: GoogleFonts.poppins(
            textStyle: TextStyle(color: labelColor, fontSize: 14)),
        prefixIcon: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12.0),
            child: Icon(prefixIcon, color: iconColor.withAlpha(204), size: 20)),
        prefixIconConstraints:
            const BoxConstraints(minWidth: 20, minHeight: 20),
        filled: true,
        fillColor: inputFillColor,
        contentPadding:
            const EdgeInsets.symmetric(vertical: 16.0, horizontal: 16.0),
        border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12.0),
            borderSide: BorderSide(color: inputBorderColor.withAlpha(128))),
        enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12.0),
            borderSide: BorderSide(color: inputBorderColor.withAlpha(128))),
        focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12.0),
            borderSide: const BorderSide(color: secondaryColor, width: 1.5)),
        errorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12.0),
            borderSide: BorderSide(color: errorColor)),
        focusedErrorBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12.0),
            borderSide: BorderSide(color: errorColor, width: 1.5)),
        counterText: "",
        errorStyle: TextStyle(color: errorColor.withAlpha(242), fontSize: 12));
  }
}
