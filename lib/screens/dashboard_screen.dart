// lib/screens/dashboard_screen.dart (VERSÃO CORRIGIDA COM PACOTE ANIMATED_DIGIT)

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';
import 'package:geocoding/geocoding.dart';
import 'package:latlong2/latlong.dart';

import 'package:animated_digit/animated_digit.dart'; // <<< NOVO IMPORT CORRIGIDO
import 'package:carbon/models/vehicle_type_enum.dart';
import 'package:carbon/providers/trip_provider.dart';
import 'package:carbon/providers/user_provider.dart';
import 'package:carbon/providers/wallet_provider.dart';
import 'package:carbon/screens/admin_hub_screen.dart';
import 'package:carbon/screens/badges_screen.dart';
import 'package:carbon/screens/buy_coins_screen.dart';
import 'package:carbon/screens/fleet_management_screen.dart';
import 'package:carbon/screens/forest_areas_list_screen.dart';
import 'package:carbon/screens/idle_session_screen.dart';
import 'package:carbon/screens/marketplace_screen.dart';
import 'package:carbon/screens/premium_screen.dart';
import 'package:carbon/screens/registration_screen.dart';
import 'package:carbon/screens/reports_screen.dart';
import 'package:carbon/screens/trade_b2y_screen.dart';
import 'package:carbon/screens/transaction_history_screen.dart';
import 'package:carbon/screens/trip_history_screen.dart';
import 'package:carbon/screens/trip_summary_screen.dart';
import 'package:carbon/services/carbon_service.dart';
import 'package:carbon/services/wallet_service.dart';
import 'package:carbon/widgets/ad_banner_placeholder.dart';
import 'package:carbon/widgets/indicator_card.dart';
import 'package:carbon/widgets/ev_charging_map.dart';
import 'package:carbon/widgets/green_journey_card.dart';
import 'package:carbon/widgets/live_trip_map.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:http/http.dart' as http;
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:carbon/screens/global_dashboard_screen.dart';
import 'package:package_info_plus/package_info_plus.dart';

// Verificação real ativa — Blaze reativado, upload de fotos e OCR de
// placa/hodômetro passam a ser de verdade em toda viagem e sessão de
// Espera/Bombeamento.
const bool kBypassCloudTripVerification = false;
// ==========================================

class DigitalWalletCard extends StatelessWidget {
  const DigitalWalletCard({super.key});

  @override
  Widget build(BuildContext context) {
    final userProvider = context.watch<UserProvider>();
    final walletProvider = context.watch<WalletProvider>();
    final currentUserId = FirebaseAuth.instance.currentUser?.uid;

    final userName = userProvider.userName ?? 'Usuário';
    final balance = walletProvider.balance;
    final isLoading = walletProvider.isLoading;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20.0, vertical: 15.0),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(16.0),
        gradient: const LinearGradient(
          colors: [Color(0xFF2D2F41), Color(0xFF1E1C27)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withAlpha(102),
            blurRadius: 15,
            offset: const Offset(0, 5),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'B2Y WALLET',
                style: GoogleFonts.orbitron(
                  color: Colors.white.withAlpha(178),
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
              Icon(
                Icons.memory,
                color: Colors.cyanAccent.withAlpha(204),
                size: 30,
              ),
            ],
          ),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'SALDO DISPONÍVEL',
                style: GoogleFonts.rajdhani(
                  color: Colors.white.withAlpha(128),
                  fontSize: 12,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              if (isLoading)
                const SpinKitFadingCircle(color: Colors.white, size: 28)
              else
                Text(
                  'B2Y ${balance.toStringAsFixed(4)}',
                  style: GoogleFonts.orbitron(
                    color: Colors.white,
                    fontSize: 26,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                userName.toUpperCase(),
                style: GoogleFonts.rajdhani(
                  color: Colors.white.withAlpha(204),
                  fontWeight: FontWeight.bold,
                  fontSize: 14,
                ),
              ),
            ],
          ),
          if (currentUserId != null)
            StreamBuilder<QuerySnapshot>(
              stream: FirebaseFirestore.instance
                  .collection('pix_purchase_requests')
                  .where('userId', isEqualTo: currentUserId)
                  .where('status', isEqualTo: 'pendente')
                  .snapshots(),
              builder: (context, snapshot) {
                final count = snapshot.data?.docs.length ?? 0;
                if (count == 0) return const SizedBox.shrink();
                double totalPending = 0;
                for (final doc in snapshot.data!.docs) {
                  totalPending +=
                      (doc.data() as Map<String, dynamic>)['amountBRL']
                          as num? ??
                      0;
                }
                return Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 6,
                    ),
                    decoration: BoxDecoration(
                      color: Colors.amberAccent.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Row(
                      children: [
                        Icon(
                          Icons.hourglass_top,
                          color: Colors.amberAccent[100],
                          size: 14,
                        ),
                        const SizedBox(width: 6),
                        Expanded(
                          child: Text(
                            count == 1
                                ? '1 compra de R\$ ${totalPending.toStringAsFixed(2)} pendente de confirmação'
                                : '$count compras (R\$ ${totalPending.toStringAsFixed(2)}) pendentes de confirmação',
                            style: TextStyle(
                              color: Colors.amberAccent[100],
                              fontSize: 11.5,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                );
              },
            ),
          Column(
            children: [
              Divider(color: Colors.white.withAlpha(51), height: 1),
              const SizedBox(height: 5),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  _buildWalletAction(
                    icon: Icons.arrow_downward,
                    label: 'Depositar',
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (ctx) => const BuyCoinsScreen(),
                        ),
                      );
                    },
                  ),
                  ElevatedButton.icon(
                    onPressed: () {
                      Navigator.of(context).push(
                        MaterialPageRoute(
                          builder: (ctx) => const TradeB2YScreen(),
                        ),
                      );
                    },
                    icon: const Icon(Icons.storefront_outlined, size: 16),
                    label: const Text('Trade B2Y'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.cyanAccent[400],
                      foregroundColor: Colors.black,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(20),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 8,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  _buildWalletAction(
                    icon: Icons.arrow_upward,
                    label: 'Sacar',
                    onTap: () {
                      // Lógica para saque
                    },
                  ),
                ],
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildWalletAction({
    required IconData icon,
    required String label,
    required VoidCallback onTap,
  }) {
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
        child: Column(
          children: [
            Icon(icon, color: Colors.white70, size: 20),
            const SizedBox(height: 4),
            Text(
              label,
              style: TextStyle(
                color: Colors.white.withAlpha(229),
                fontSize: 12,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InfoRowSimulator extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color iconColor;

  const _InfoRowSimulator({
    required this.icon,
    required this.label,
    required this.value,
    required this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4.0),
      child: Row(
        children: [
          Icon(icon, color: iconColor, size: 22),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              label,
              style: TextStyle(
                color: Colors.white.withAlpha(200),
                fontSize: 14.5,
              ),
            ),
          ),
          Text(
            value,
            style: GoogleFonts.orbitron(
              color: Colors.white,
              fontSize: 15,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

class DashboardScreen extends StatefulWidget {
  const DashboardScreen({super.key});
  @override
  State<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends State<DashboardScreen>
    with TickerProviderStateMixin {
  final _originController = TextEditingController();
  final _destinationController = TextEditingController();

  final CarbonService _carbonService = CarbonService();
  final User? _currentUser = FirebaseAuth.instance.currentUser;
  final ImagePicker _picker = ImagePicker();

  late final TabController _tabController;
  final _simulatedDistanceKmController = TextEditingController();
  final _simulatedOriginController = TextEditingController();
  final _simulatedDestinationController = TextEditingController();
  String? _selectedVehicleIdForSimulator;
  VehicleType? _selectedVehicleTypeForSimulator;
  String? _simulatedVehicleDisplayName;
  TripCalculationResult? _simulationResult;
  bool _isCalculatingSimulation = false;
  bool _isFetchingDistance = false;
  bool _isFetchingGpsTabOrigin = false;
  bool _isFetchingCurrentLocationCity = false;

  StreamSubscription? _totalCo2OffsetStreamSubscription;
  double _totalCo2Offset = 0.0;
  bool _isCo2OffsetLoading = true;

  PackageInfo? _packageInfo;

  final FocusNode _simulatedOriginFocusNode = FocusNode();
  final FocusNode _simulatedDestinationFocusNode = FocusNode();

  final ScrollController _gpsTabScrollController = ScrollController();
  final ScrollController _simulatorTabScrollController = ScrollController();

  @override
  void initState() {
    super.initState();

    PackageInfo.fromPlatform().then((info) {
      if (mounted) setState(() => _packageInfo = info);
    });

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        _fetchAndSetGpsTabOriginCity();
      }
    });

    _tabController = TabController(length: 2, vsync: this);
    final user = _currentUser;
    if (user != null) {
      _totalCo2OffsetStreamSubscription = FirebaseFirestore.instance
          .collection('carbon_offsets')
          .where('userId', isEqualTo: user.uid)
          .snapshots()
          .listen(
            (snapshot) {
              if (FirebaseAuth.instance.currentUser == null) return;

              final sum = snapshot.docs.fold(
                0.0,
                (prev, doc) =>
                    prev +
                    ((doc.data()['offsetAmountKg'] as num?)?.toDouble() ?? 0.0),
              );
              if (mounted) {
                setState(() {
                  _totalCo2Offset = sum;
                  _isCo2OffsetLoading = false;
                });
              }
            },
            onError: (error) {
              debugPrint("Erro ao ouvir CO2 compensado: $error");
              if (mounted) {
                setState(() {
                  _isCo2OffsetLoading = false;
                });
              }
            },
          );
    } else {
      _isCo2OffsetLoading = false;
    }
    _simulatedDestinationFocusNode.addListener(_onDestinationFocusChange);
  }

  @override
  void dispose() {
    _gpsTabScrollController.dispose();
    _simulatorTabScrollController.dispose();

    _originController.dispose();
    _destinationController.dispose();
    _tabController.dispose();
    _simulatedDistanceKmController.dispose();
    _simulatedOriginController.dispose();
    _simulatedDestinationController.dispose();
    _simulatedOriginFocusNode.dispose();
    _simulatedDestinationFocusNode.removeListener(_onDestinationFocusChange);
    _simulatedDestinationFocusNode.dispose();

    _totalCo2OffsetStreamSubscription?.cancel();

    super.dispose();
  }

  void _onDestinationFocusChange() {
    if (!_simulatedDestinationFocusNode.hasFocus &&
        _simulatedOriginController.text.trim().isNotEmpty &&
        _simulatedDestinationController.text.trim().isNotEmpty) {
      _fetchAndSetDistance();
    }
  }

  // =================================================================
  // AUDITORIA — cada tentativa de verificação por foto (sucesso, placa
  // não confere, ou foto ilegível) gera um registro imutável, pra
  // debug em tempo real (console) e pra investigação depois (Firestore).
  // =================================================================

  Future<void> _logVerificationAttempt({
    required String step, // 'plate' | 'odometer_start' | 'odometer_end'
    required String
    outcome, // 'success' | 'mismatch' | 'unreadable' | 'cancelled'
    String? ocrResult,
    String? expectedPlate,
  }) async {
    final user = _currentUser;
    if (user == null) return;
    try {
      await FirebaseFirestore.instance.collection('verification_logs').add({
        'userId': user.uid,
        'vehicleId': context.read<TripProvider>().selectedVehicle?.vehicleId,
        'step': step,
        'outcome': outcome,
        'ocrResult': ocrResult,
        'expectedPlate': expectedPlate,
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (e) {
      // Falha ao gravar auditoria não deve travar o fluxo da viagem —
      // só registra no console pra investigação depois.
      debugPrint('[AUDITORIA] Falha ao gravar log: $e');
    }
  }

  Future<bool> _showVerificationRetryDialog({
    required String title,
    required String message,
  }) async {
    if (!mounted) return false;
    final result = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF2c2c2e),
        title: Text(title, style: const TextStyle(color: Colors.white)),
        content: Text(message, style: const TextStyle(color: Colors.white70)),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: const Text('Cancelar', style: TextStyle(color: Colors.grey)),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: Colors.cyanAccent[400],
              foregroundColor: Colors.black,
            ),
            child: const Text('Tentar Novamente'),
          ),
        ],
      ),
    );
    return result ?? false;
  }

  Future<void> _showCompensationDialog({
    required double co2ToOffset,
    required String tripId,
  }) async {
    final user = _currentUser;
    if (user == null || !mounted) return;

    final dialogContext = context;
    final navigator = Navigator.of(dialogContext);
    final scaffoldMessenger = ScaffoldMessenger.of(dialogContext);

    final walletService = WalletService();
    final currentBalance = Provider.of<WalletProvider>(
      dialogContext,
      listen: false,
    ).balance;

    final double coinsNeeded = co2ToOffset;
    final bool hasEnoughBalance = currentBalance >= coinsNeeded;

    await showDialog(
      context: dialogContext,
      barrierDismissible: false,
      builder: (BuildContext dialogBuildContext) {
        return AlertDialog(
          backgroundColor: const Color(0xFF2c2c2e),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Text(
            'Compensar Emissão de CO₂',
            style: GoogleFonts.orbitron(
              color: Colors.greenAccent[400],
              fontWeight: FontWeight.bold,
            ),
            textAlign: TextAlign.center,
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                'Sua viagem emitiu ${co2ToOffset.toStringAsFixed(2)} kg de CO₂.',
                textAlign: TextAlign.center,
                style: TextStyle(color: Colors.white.withAlpha(204)),
              ),
              const SizedBox(height: 16),
              Text(
                'B2Y Coins necessários: ${coinsNeeded.toStringAsFixed(4)}',
                style: GoogleFonts.rajdhani(
                  color: Colors.white70,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                'Seu saldo atual: ${currentBalance.toStringAsFixed(4)}',
                style: GoogleFonts.rajdhani(
                  color: hasEnoughBalance
                      ? Colors.greenAccent
                      : Colors.redAccent,
                  fontWeight: FontWeight.bold,
                  fontSize: 16,
                ),
              ),
            ],
          ),
          actionsAlignment: MainAxisAlignment.center,
          actionsPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          actions: [
            if (hasEnoughBalance)
              ElevatedButton.icon(
                icon: const Icon(Icons.shield),
                label: const Text('Compensar com meu Saldo'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.green[700],
                  foregroundColor: Colors.white,
                  minimumSize: const Size(double.infinity, 44),
                ),
                onPressed: () async {
                  Navigator.of(dialogBuildContext).pop();
                  final success = await walletService.compensateWithCoins(
                    userId: user.uid,
                    co2ToOffset: co2ToOffset,
                    tripId: tripId,
                  );

                  if (!mounted) return;
                  if (success) {
                    scaffoldMessenger.showSnackBar(
                      const SnackBar(
                        content: Text('Compensação realizada com sucesso!'),
                        backgroundColor: Colors.green,
                      ),
                    );
                  } else {
                    scaffoldMessenger.showSnackBar(
                      const SnackBar(
                        content: Text(
                          'Falha ao tentar compensar. Verifique seu saldo e tente novamente.',
                        ),
                        backgroundColor: Colors.redAccent,
                      ),
                    );
                  }
                },
              )
            else
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    'Você não possui B2Y Coins suficientes.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.redAccent[100]),
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.pix),
                    label: const Text('Comprar B2Y Coins via PIX'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.cyanAccent[400],
                      foregroundColor: Colors.black,
                      minimumSize: const Size(double.infinity, 44),
                    ),
                    onPressed: () {
                      Navigator.of(dialogBuildContext).pop();
                      navigator.push(
                        MaterialPageRoute(
                          builder: (ctx) => const BuyCoinsScreen(),
                        ),
                      );
                    },
                  ),
                ],
              ),
            const SizedBox(height: 8),
            TextButton(
              onPressed: () => Navigator.of(dialogBuildContext).pop(),
              child: const Text(
                'Fechar',
                style: TextStyle(color: Colors.white70),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<String> _getCityFromCoordinates(Position position) async {
    // Duas tentativas — reverse geocoding falha às vezes por instabilidade
    // momentânea de rede, não porque o dado não existe.
    for (int attempt = 0; attempt < 2; attempt++) {
      try {
        final List<Placemark> placemarks = await placemarkFromCoordinates(
          position.latitude,
          position.longitude,
        );
        if (placemarks.isNotEmpty) {
          final Placemark place = placemarks.first;
          final String? city =
              (place.locality != null && place.locality!.isNotEmpty)
              ? place.locality
              : ((place.subAdministrativeArea != null &&
                        place.subAdministrativeArea!.isNotEmpty)
                    ? place.subAdministrativeArea
                    : place.administrativeArea);
          if (city != null && city.isNotEmpty) return city;
        }
      } catch (e) {
        debugPrint("Erro ao buscar cidade (tentativa ${attempt + 1}): $e");
        if (attempt == 0) await Future.delayed(const Duration(seconds: 1));
      }
    }
    return 'Local Desconhecido';
  }

  Future<void> _fetchAndSetGpsTabOriginCity() async {
    if (!mounted) return;
    setState(() => _isFetchingGpsTabOrigin = true);

    final scaffoldMessenger = ScaffoldMessenger.of(context);

    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();

      if (!serviceEnabled) {
        if (!mounted) return;
        scaffoldMessenger.showSnackBar(
          const SnackBar(
            content: Text(
              'GPS desativado. Não foi possível detectar a origem.',
            ),
          ),
        );
        _originController.text = '';
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (!mounted) return;
        if (permission == LocationPermission.denied) {
          scaffoldMessenger.showSnackBar(
            const SnackBar(
              content: Text(
                'Permissão de localização negada para detectar origem.',
              ),
            ),
          );
          _originController.text = '';
          return;
        }
      }
      if (permission == LocationPermission.deniedForever) {
        if (!mounted) return;
        await _showPermissionDeniedPermanentlyDialog(
          "localização para cidade origem",
        );
        _originController.text = '';
        return;
      }

      Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.medium,
      );
      final String city = await _getCityFromCoordinates(position);

      if (mounted) {
        if (city != 'Local Desconhecido') {
          setState(() {
            _originController.text = city;
            // Reaproveita a mesma localização buscada aqui também na aba
            // de Simular Viagem, sem precisar de uma segunda chamada de GPS.
            _simulatedOriginController.text = city;
          });
        } else {
          scaffoldMessenger.showSnackBar(
            const SnackBar(
              content: Text(
                'Não foi possível determinar a cidade de origem automaticamente.',
              ),
              backgroundColor: Colors.orangeAccent,
            ),
          );
          _originController.text = '';
        }
      }
    } catch (e) {
      if (mounted) {
        scaffoldMessenger.showSnackBar(
          SnackBar(
            content: Text('Erro ao obter localização/cidade para origem: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
      _originController.text = '';
    } finally {
      if (mounted) setState(() => _isFetchingGpsTabOrigin = false);
    }
  }

  Future<void> _showPermissionDeniedPermanentlyDialog(
    String permissionType,
  ) async {
    if (!mounted) return;

    await showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Permissão Necessária'),
        content: Text(
          kIsWeb
              ? 'A permissão para $permissionType foi negada. Por favor, habilite a permissão de localização para este site nas configurações do seu navegador (Safari, Chrome, etc.).'
              : 'A permissão para $permissionType foi negada permanentemente. Você será levado às Configurações do app — procure por "$permissionType" na lista e ative o acesso.',
        ),
        actions: <Widget>[
          TextButton(
            child: const Text(kIsWeb ? 'Fechar' : 'Cancelar'),
            onPressed: () {
              Navigator.of(ctx).pop();
            },
          ),
          if (!kIsWeb)
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
                openAppSettings();
              },
              child: const Text('Abrir Configurações'),
            ),
        ],
      ),
    );
  }

  void _navigateToAddVehicle() {
    if (mounted) {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (ctx) => const RegistrationScreen()));
    }
  }

  void _navigateToFleetManagement() {
    if (mounted) {
      Navigator.of(context).push(
        MaterialPageRoute(builder: (ctx) => const FleetManagementScreen()),
      );
    }
  }

  void _navigateToTripHistory() {
    if (mounted) {
      Navigator.of(
        context,
      ).push(MaterialPageRoute(builder: (ctx) => const TripHistoryScreen()));
    }
  }

  void _navigateToIdleSession(SelectedVehicleInfo vehicle) {
    if (vehicle.licensePlate == null || vehicle.licensePlate!.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Esse veículo não tem placa cadastrada.'),
          backgroundColor: Colors.orangeAccent,
        ),
      );
      return;
    }
    Navigator.of(context).push(
      MaterialPageRoute(
        builder: (ctx) => IdleSessionScreen(
          vehicleId: vehicle.vehicleId,
          licensePlate: vehicle.licensePlate!,
          vehicleDisplayName: vehicle.displayName,
        ),
      ),
    );
  }

  Future<void> _logout() async {
    _totalCo2OffsetStreamSubscription?.cancel();

    try {
      if (mounted) {
        context.read<UserProvider>().clearUserDataOnLogout();
        context.read<TripProvider>().resetTripState();
        context.read<WalletProvider>().resetWalletState();
      }

      await FirebaseAuth.instance.signOut();
    } catch (e) {
      debugPrint("Um erro ocorreu durante o processo de logout: $e");
      if (FirebaseAuth.instance.currentUser != null) {
        await FirebaseAuth.instance.signOut();
      }
    }
  }

  Future<XFile?> _pickImageWithCamera(String imagePurpose) async {
    if (!mounted) return null;
    final scaffoldMessenger = ScaffoldMessenger.of(context);
    if (!kIsWeb) {
      PermissionStatus cameraStatus = await Permission.camera.request();
      if (!cameraStatus.isGranted) {
        if (cameraStatus.isPermanentlyDenied) {
          if (!mounted) return null;
          await _showPermissionDeniedPermanentlyDialog("câmera");
        } else {
          scaffoldMessenger.showSnackBar(
            SnackBar(
              content: Text(
                'Permissão para câmera não concedida para $imagePurpose.',
              ),
              backgroundColor: Colors.orangeAccent,
            ),
          );
        }
        return null;
      }
    }
    try {
      final XFile? pickedFile = await _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 60,
        maxWidth: 1280,
        maxHeight: 1280,
      );
      return pickedFile;
    } catch (e) {
      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: Text('Erro ao usar a câmera para $imagePurpose: $e'),
          backgroundColor: Colors.redAccent,
        ),
      );
      return null;
    }
  }

  Future<String?> _uploadImageToFirebaseStorage(
    XFile imageFile,
    String imageTypeForPath,
  ) async {
    final user = _currentUser;
    if (user == null) return null;

    if (kBypassCloudTripVerification) {
      debugPrint(
        '[BYPASS] Pulando upload real para "$imageTypeForPath" (Storage bloqueado no Spark).',
      );
      return 'https://bypass.local/fake/$imageTypeForPath.jpg';
    }

    debugPrint('[UPLOAD] Enviando "$imageTypeForPath" pro Storage...');
    final String fileName =
        '${user.uid}/${DateTime.now().millisecondsSinceEpoch}_$imageTypeForPath.jpg';
    final Reference storageReference = FirebaseStorage.instance
        .ref()
        .child('trip_verification_images')
        .child(fileName);
    try {
      Uint8List imageBytes = await imageFile.readAsBytes();
      final SettableMetadata metadata = SettableMetadata(
        contentType: 'image/jpeg',
      );
      UploadTask uploadTask = storageReference.putData(imageBytes, metadata);
      TaskSnapshot taskSnapshot = await uploadTask;
      final url = await taskSnapshot.ref.getDownloadURL();
      debugPrint('[UPLOAD] Sucesso: $imageTypeForPath');
      return url;
    } catch (e) {
      debugPrint('[UPLOAD] Falha em "$imageTypeForPath": $e');
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Falha no upload ($imageTypeForPath). Detalhes: $e'),
            backgroundColor: Colors.redAccent,
          ),
        );
      }
      return null;
    }
  }

  Future<String?> _processImageWithOCR(
    XFile imageFile,
    String imageType,
  ) async {
    if (!mounted) return null;
    final scaffoldMessenger = ScaffoldMessenger.of(context);

    if (kBypassCloudTripVerification) {
      debugPrint(
        '[BYPASS] Pulando OCR real para "$imageType" (Vision API bloqueada por billing).',
      );
      if (imageType == 'plate') {
        final vehicle = context.read<TripProvider>().selectedVehicle;
        return vehicle?.licensePlate ?? 'TEST1234';
      }
      return imageType == 'odometer_end' ? '012350' : '012300';
    }

    debugPrint('[OCR] Chamando Cloud Function recognizeText ($imageType)...');
    String? processedTextResult;
    try {
      final Uint8List imageBytes = await imageFile.readAsBytes();
      final String base64Image = base64Encode(imageBytes);

      final callable = FirebaseFunctions.instanceFor(
        region: 'southamerica-east1',
      ).httpsCallable('recognizeText');
      final response = await callable.call<Map<Object?, Object?>>({
        'imageBase64': base64Image,
      });
      final String fullText = (response.data['fullText'] as String?) ?? '';
      debugPrint(
        '[OCR] Texto bruto recebido ($imageType, ${fullText.length} caracteres):\n$fullText',
      );

      if (fullText.isEmpty) {
        scaffoldMessenger.showSnackBar(
          const SnackBar(
            content: Text('OCR (Nuvem): Nenhum texto detectado.'),
            backgroundColor: Colors.orangeAccent,
          ),
        );
        return null;
      }

      List<String> lines = fullText.split('\n');
      List<String> plateCandidates = [];
      String? foundOdometerInLines;

      if (imageType == 'odometer_start' || imageType == 'odometer_end') {
        // Estratégia 1: linha inteira que, sem os caracteres não-numéricos,
        // sobra com exatamente 6 dígitos — caso mais comum quando o Vision
        // lê o hodômetro como um bloco de texto só.
        for (String lineContent in lines) {
          String trimmedLine = lineContent.trim();
          if (trimmedLine.isEmpty) continue;
          String numbersFromLine = trimmedLine.replaceAll(
            RegExp(r'[^0-9]'),
            '',
          );
          if (numbersFromLine.length == 6) {
            foundOdometerInLines = numbersFromLine;
            debugPrint(
              '[OCR] Hodômetro (estratégia 1 - linha 6 dígitos): $foundOdometerInLines',
            );
            break;
          }
        }

        // Estratégia 2: mesma ideia, aceitando 5 ou 7 dígitos.
        if (foundOdometerInLines == null) {
          for (String lineContent in lines) {
            String trimmedLine = lineContent.trim();
            if (trimmedLine.isEmpty) continue;
            String numbersFromLine = trimmedLine.replaceAll(
              RegExp(r'[^0-9]'),
              '',
            );
            if (numbersFromLine.length == 5 || numbersFromLine.length == 7) {
              foundOdometerInLines = numbersFromLine;
              debugPrint(
                '[OCR] Hodômetro (estratégia 2 - linha 5/7 dígitos): $foundOdometerInLines',
              );
              break;
            }
          }
        }

        // Estratégia 3: procura, dentro de cada linha (sem exigir que a
        // linha inteira seja só números), o maior trecho contíguo de
        // dígitos — cobre casos onde sobra algum caractere estranho
        // grudado no número na mesma linha (ícone mal lido, unidade colada
        // sem espaço, etc.), sem misturar dígitos de linhas diferentes.
        if (foundOdometerInLines == null) {
          String? bestEmbeddedRun;
          for (String lineContent in lines) {
            final digitRuns = RegExp(r'\d+').allMatches(lineContent);
            for (final m in digitRuns) {
              final run = m.group(0)!;
              if (run.length >= 5 && run.length <= 7) {
                if (bestEmbeddedRun == null || run.length == 6) {
                  bestEmbeddedRun = run;
                }
              }
            }
          }
          if (bestEmbeddedRun != null) {
            foundOdometerInLines = bestEmbeddedRun;
            debugPrint(
              '[OCR] Hodômetro (estratégia 3 - dígitos embutidos na linha): $foundOdometerInLines',
            );
          }
        }

        // Estratégia 4: mostradores tipo LED segmentado costumam fazer o
        // Vision devolver cada dígito como um "token" separado, não como
        // uma linha só. Aqui ignora quebra de linha e procura, em
        // qualquer lugar do texto, um token de 5 a 7 dígitos.
        if (foundOdometerInLines == null) {
          final digitTokens = fullText
              .split(RegExp(r'[^0-9]+'))
              .where((t) => t.isNotEmpty)
              .toList();
          debugPrint('[OCR] Tokens numéricos no texto inteiro: $digitTokens');

          final sixDigitToken = digitTokens.firstWhere(
            (t) => t.length == 6,
            orElse: () => '',
          );
          if (sixDigitToken.isNotEmpty) {
            foundOdometerInLines = sixDigitToken;
            debugPrint(
              '[OCR] Hodômetro (estratégia 3a - token solto 6 dígitos): $foundOdometerInLines',
            );
          } else {
            final fallbackToken = digitTokens.firstWhere(
              (t) => t.length == 5 || t.length == 7,
              orElse: () => '',
            );
            if (fallbackToken.isNotEmpty) {
              foundOdometerInLines = fallbackToken;
              debugPrint(
                '[OCR] Hodômetro (estratégia 3b - token solto 5/7 dígitos): $foundOdometerInLines',
              );
            }
          }
        }

        // Removida de propósito: a antiga "estratégia 5" juntava dígitos
        // soltos de tokens curtos e, num teste real, produziu um número de
        // 6 dígitos plausível só que ERRADO — costurando marcação do
        // velocímetro junto com o hodômetro. Prefere-se falhar e pedir
        // nova foto a aceitar um número fabricado com confiança falsa.
        if (foundOdometerInLines == null) {
          debugPrint(
            '[OCR] Nenhuma estratégia conseguiu extrair um hodômetro plausível com confiança suficiente.',
          );
        }
      }

      if (imageType == 'plate') {
        for (String lineContent in lines) {
          String trimmedLine = lineContent.trim();
          if (trimmedLine.isEmpty) continue;
          String cleanedLineAlphanumeric = trimmedLine
              .replaceAll(RegExp(r'[^A-Z0-9]'), '')
              .toUpperCase();
          if (cleanedLineAlphanumeric.length >= 6 &&
              cleanedLineAlphanumeric.length <= 7) {
            plateCandidates.add(cleanedLineAlphanumeric);
          }
        }
      }

      if (imageType == 'plate') {
        if (plateCandidates.isNotEmpty) {
          RegExp mercosulPattern = RegExp(r'^[A-Z]{3}[0-9][A-Z][0-9]{2}$');
          RegExp antigaPattern = RegExp(r'^[A-Z]{3}[0-9]{4}$');
          String? bestPlateCandidate;
          for (String candidate in plateCandidates.reversed) {
            if (mercosulPattern.hasMatch(candidate) ||
                antigaPattern.hasMatch(candidate)) {
              bestPlateCandidate = candidate;
              break;
            }
          }
          if (bestPlateCandidate == null && plateCandidates.isNotEmpty) {
            bestPlateCandidate = plateCandidates.lastWhere(
              (p) => p.length == 7,
              orElse: () => plateCandidates.lastWhere(
                (p) => p.length == 6,
                orElse: () => plateCandidates.last,
              ),
            );
          }
          processedTextResult = bestPlateCandidate;
        }
      } else if (imageType == 'odometer_start' || imageType == 'odometer_end') {
        processedTextResult = foundOdometerInLines;
      }
    } catch (e) {
      debugPrint('[OCR] Erro ao processar: $e');
      scaffoldMessenger.showSnackBar(
        SnackBar(
          content: Text('Erro ao processar OCR (Nuvem): $e'),
          backgroundColor: Colors.orangeAccent,
        ),
      );
    }
    debugPrint('[OCR] Resultado extraído ($imageType): $processedTextResult');
    return processedTextResult;
  }

  /// Fotografa e confirma a placa, com retry na hora se não bater com o
  /// veículo selecionado — nunca avança pro hodômetro com placa errada,
  /// e nunca perde o processo por causa de uma foto ruim.
  Future<Map<String, String>?> _captureAndVerifyPlateLoop() async {
    final tripProvider = context.read<TripProvider>();
    final registeredPlate =
        tripProvider.selectedVehicle?.licensePlate
            ?.replaceAll(RegExp(r'[^A-Z0-9]'), '')
            .toUpperCase() ??
        '';

    while (true) {
      if (!mounted) return null;
      debugPrint('[VERIFICAÇÃO] Aguardando foto da placa...');

      bool? ready = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('Foto da Placa'),
          content: const Text('Tire uma foto nítida da placa.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      if (ready != true) {
        debugPrint('[VERIFICAÇÃO] Captura da placa cancelada pelo usuário.');
        await _logVerificationAttempt(step: 'plate', outcome: 'cancelled');
        return null;
      }

      XFile? plateImage = await _pickImageWithCamera('Placa');
      if (plateImage == null) continue;

      String? ocrResult = await _processImageWithOCR(plateImage, 'plate');
      if (ocrResult == null || ocrResult.isEmpty) {
        await _logVerificationAttempt(step: 'plate', outcome: 'unreadable');
        final retry = await _showVerificationRetryDialog(
          title: 'Não foi possível ler a placa',
          message:
              'Tente de novo, com boa iluminação e sem reflexo direto no vidro/placa.',
        );
        if (!retry) return null;
        continue;
      }

      final cleaned = ocrResult
          .replaceAll(RegExp(r'[^A-Z0-9]'), '')
          .toUpperCase();

      if (registeredPlate.isNotEmpty && cleaned != registeredPlate) {
        debugPrint(
          '[VERIFICAÇÃO] Placa não confere: lida=$cleaned, esperada=$registeredPlate',
        );
        await _logVerificationAttempt(
          step: 'plate',
          outcome: 'mismatch',
          ocrResult: cleaned,
          expectedPlate: registeredPlate,
        );
        final retry = await _showVerificationRetryDialog(
          title: 'Placa não corresponde',
          message:
              'Foto lida: $cleaned\nEsperada: $registeredPlate\n\nFotografe a placa do veículo que você selecionou.',
        );
        if (!retry) return null;
        continue;
      }

      debugPrint('[VERIFICAÇÃO] Placa confirmada com sucesso.');
      await _logVerificationAttempt(
        step: 'plate',
        outcome: 'success',
        ocrResult: cleaned,
        expectedPlate: registeredPlate,
      );

      final url = await _uploadImageToFirebaseStorage(plateImage, 'plate');
      if (url == null) return null;

      return {'url': url, 'ocrResult': cleaned};
    }
  }

  /// Fotografa o hodômetro (inicial ou final), com retry na hora se a
  /// leitura falhar — nunca segue adiante sem um número lido de verdade.
  Future<Map<String, String?>?> _captureAndVerifyOdometerLoop({
    required String label,
    required String odometerStepKey, // 'odometer_start' | 'odometer_end'
  }) async {
    while (true) {
      if (!mounted) return null;
      debugPrint('[VERIFICAÇÃO] Aguardando foto do hodômetro ($label)...');

      bool? ready = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text('Hodômetro $label'),
          content: Text('Tire uma foto do hodômetro $label.'),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancelar'),
            ),
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(true),
              child: const Text('OK'),
            ),
          ],
        ),
      );
      if (ready != true) {
        await _logVerificationAttempt(
          step: odometerStepKey,
          outcome: 'cancelled',
        );
        return null;
      }

      final XFile? odoImage = await _pickImageWithCamera('Hodômetro $label');
      if (odoImage == null) continue;

      String? ocrResult = await _processImageWithOCR(odoImage, odometerStepKey);

      if (ocrResult == null || ocrResult.isEmpty) {
        await _logVerificationAttempt(
          step: odometerStepKey,
          outcome: 'unreadable',
        );
        if (!mounted) return null;
        final choice = await showDialog<String>(
          context: context,
          barrierDismissible: false,
          builder: (ctx) => AlertDialog(
            backgroundColor: const Color(0xFF2c2c2e),
            title: const Text(
              'Hodômetro não lido',
              style: TextStyle(color: Colors.white),
            ),
            content: const Text(
              'Não conseguimos ler os números do hodômetro nessa foto.\n\n'
              'Dicas: aproxime bem a câmera do painel, evite reflexo de luz direta no vidro, '
              'e espere o carro parado (números fixos, sem tremer).',
              style: TextStyle(color: Colors.white70),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop('cancel'),
                child: const Text(
                  'Cancelar',
                  style: TextStyle(color: Colors.grey),
                ),
              ),
              ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop('retry'),
                style: ElevatedButton.styleFrom(
                  backgroundColor: Colors.cyanAccent[400],
                  foregroundColor: Colors.black,
                ),
                child: const Text('Tentar Novamente'),
              ),
            ],
          ),
        );
        if (choice == 'retry') continue;
        return null; // 'cancel' ou fechado sem escolha — nunca segue sem o número.
      } else {
        await _logVerificationAttempt(
          step: odometerStepKey,
          outcome: 'success',
          ocrResult: ocrResult,
        );
      }

      final url = await _uploadImageToFirebaseStorage(
        odoImage,
        odometerStepKey,
      );
      if (url == null) return null;

      return {'url': url, 'ocrResult': ocrResult};
    }
  }

  Future<Map<String, dynamic>?> _captureAndUploadStartImages() async {
    if (!mounted) return null;
    final tripProvider = context.read<TripProvider>();

    final plateResult = await _captureAndVerifyPlateLoop();
    if (plateResult == null) return null;

    final odoResult = await _captureAndVerifyOdometerLoop(
      label: 'Inicial',
      odometerStepKey: 'odometer_start',
    );
    if (odoResult == null) return null;

    tripProvider.setStartImagesData(
      plateImageURL: plateResult['url'],
      ocrPlateResult: plateResult['ocrResult'],
      odometerStartImageURL: odoResult['url'],
      ocrOdometerResult: odoResult['ocrResult'],
    );

    debugPrint(
      '[VERIFICAÇÃO] Captura inicial completa — pronto pra iniciar a viagem.',
    );
    return {'status': 'success'};
  }

  Future<Map<String, String?>?> _captureAndUploadEndOdometerImage() async {
    if (!mounted) return null;
    final tripProvider = context.read<TripProvider>();
    tripProvider.setProcessingEndImage(true);

    try {
      final odoResult = await _captureAndVerifyOdometerLoop(
        label: 'Final',
        odometerStepKey: 'odometer_end',
      );
      if (odoResult == null) return null;

      return {
        'odometerEndImageURL': odoResult['url'],
        'odometerEndText': odoResult['ocrResult'],
      };
    } finally {
      if (mounted) tripProvider.setProcessingEndImage(false);
    }
  }

  Future<SelectedVehicleInfo?> _fetchAndShowVehicleSelectionDialog({
    String? currentSelectedVehicleId,
  }) async {
    final user = _currentUser;
    if (user == null || !mounted) return null;

    final scaffoldMessenger = ScaffoldMessenger.of(context);
    final vehiclesSnapshot = await FirebaseFirestore.instance
        .collection('vehicles')
        .where('userId', isEqualTo: user.uid)
        .get();

    if (!mounted) return null;
    if (vehiclesSnapshot.docs.isEmpty) {
      scaffoldMessenger.showSnackBar(
        const SnackBar(content: Text('Nenhum veículo cadastrado.')),
      );
      return null;
    }
    final modelIds = vehiclesSnapshot.docs
        .map((doc) => doc.data()['modelId'] as String?)
        .where((id) => id != null)
        .toList();
    if (modelIds.isEmpty) {
      if (mounted) {
        scaffoldMessenger.showSnackBar(
          const SnackBar(
            content: Text('Veículos com formato antigo. Cadastre novamente.'),
            backgroundColor: Colors.orange,
          ),
        );
      }
      return null;
    }
    final modelsSnapshot = await FirebaseFirestore.instance
        .collection('vehicle_models')
        .where(FieldPath.documentId, whereIn: modelIds)
        .get();
    final modelsDataMap = {
      for (var doc in modelsSnapshot.docs) doc.id: doc.data(),
    };

    final userVehicles = vehiclesSnapshot.docs
        .map((vehicleDoc) {
          final vehicleInfo = vehicleDoc.data();
          final modelId = vehicleInfo['modelId'] as String?;
          final modelData = modelsDataMap[modelId];
          if (modelData == null) return null;

          return SelectedVehicleInfo(
            vehicleId: vehicleDoc.id,
            displayName:
                '${modelData['make'] ?? '?'} ${modelData['model'] ?? '?'} (${modelData['year']})',
            vehicleType: vehicleTypeFromString(modelData['type'] as String?),
            licensePlate: vehicleInfo['licensePlate'] as String?,
            category: vehicleInfo['category'] as String?,
          );
        })
        .whereType<SelectedVehicleInfo>()
        .toList();

    if (!mounted) return null;
    return await showDialog<SelectedVehicleInfo>(
      context: context,
      builder: (BuildContext dialogContext) {
        return AlertDialog(
          backgroundColor: Colors.grey[900],
          title: Text(
            'Selecione um Veículo',
            style: GoogleFonts.orbitron(color: Colors.cyanAccent[400]),
          ),
          content: SizedBox(
            width: double.maxFinite,
            child: ListView.builder(
              shrinkWrap: true,
              itemCount: userVehicles.length,
              itemBuilder: (context, index) {
                final vehicle = userVehicles[index];
                final isCurrentlySelected =
                    vehicle.vehicleId == currentSelectedVehicleId;
                return ListTile(
                  leading: Icon(
                    vehicle.vehicleType?.icon ?? Icons.car_rental,
                    color: vehicle.vehicleType?.displayColor ?? Colors.white70,
                  ),
                  title: Text(
                    vehicle.displayName,
                    style: const TextStyle(color: Colors.white),
                  ),
                  trailing: Icon(
                    isCurrentlySelected
                        ? Icons.check_circle
                        : Icons.radio_button_unchecked,
                    color: isCurrentlySelected
                        ? Colors.cyanAccent[400]
                        : Colors.white38,
                    size: 22,
                  ),
                  onTap: () => Navigator.of(dialogContext).pop(vehicle),
                );
              },
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(null),
              child: const Text(
                'Cancelar',
                style: TextStyle(color: Colors.grey),
              ),
            ),
          ],
        );
      },
    );
  }

  Future<void> _showVehicleSelectionDialogForTracking() async {
    final tripProvider = context.read<TripProvider>();
    if (tripProvider.isTracking) return;

    final selectedVehicleInfo = await _fetchAndShowVehicleSelectionDialog(
      currentSelectedVehicleId: tripProvider.selectedVehicle?.vehicleId,
    );
    if (selectedVehicleInfo != null) {
      tripProvider.selectVehicleForTrip(selectedVehicleInfo);
    }
  }

  Future<void> _showVehicleSelectionDialogForSimulator() async {
    final selectedVehicleInfoMap = await _fetchAndShowVehicleSelectionDialog(
      currentSelectedVehicleId: _selectedVehicleIdForSimulator,
    );
    if (selectedVehicleInfoMap != null && mounted) {
      setState(() {
        _selectedVehicleIdForSimulator = selectedVehicleInfoMap.vehicleId;
        _selectedVehicleTypeForSimulator = selectedVehicleInfoMap.vehicleType;
        _simulatedVehicleDisplayName = selectedVehicleInfoMap.displayName;
        _simulationResult = null;
      });
    }
  }

  Future<void> _toggleTracking() async {
    if (!mounted) return;
    final tripProvider = context.read<TripProvider>();
    final scaffoldMessenger = ScaffoldMessenger.of(context);

    if (tripProvider.isTracking) {
      // Viagem sem deslocamento real (GPS registrou menos de 50m) — não
      // faz sentido exigir foto do hodômetro final nem tentar salvar como
      // viagem de verdade. Descarta na hora, sem pedir foto, sem erro.
      const double kMinimumTripDistanceKm = 0.05;
      if (tripProvider.currentDistanceKm < kMinimumTripDistanceKm) {
        tripProvider.resetTripState();
        _originController.clear();
        _destinationController.clear();
        await _fetchAndSetGpsTabOriginCity();
        if (mounted) {
          scaffoldMessenger.showSnackBar(
            const SnackBar(
              content: Text(
                'Viagem descartada — nenhum deslocamento detectado.',
              ),
              backgroundColor: Colors.blueGrey,
            ),
          );
        }
        return;
      }

      try {
        String finalDestinationCity = 'Local Desconhecido';

        try {
          Position endPosition = await Geolocator.getCurrentPosition(
            desiredAccuracy: LocationAccuracy.medium,
          );
          finalDestinationCity = await _getCityFromCoordinates(endPosition);
        } catch (e) {
          debugPrint("Erro ao obter localização final: $e");
          if (mounted) {
            scaffoldMessenger.showSnackBar(
              SnackBar(
                content: Text('Não foi possível obter a localização final: $e'),
                backgroundColor: Colors.orangeAccent,
              ),
            );
          }
        }

        final resultData = await tripProvider.stopAndSaveTracking(
          context: context,
          origin: _originController.text,
          destination: _destinationController.text,
          endCity: finalDestinationCity,
          captureEndImage: _captureAndUploadEndOdometerImage(),
        );

        if (mounted && resultData != null) {
          final results = resultData['tripResult'] as TripFinalizationResult;
          final tripId = resultData['tripId'] as String;

          // Captura o trajeto e os dados do veículo antes do reset, pra
          // usar na tela de resumo — o mesmo GPS que já rastreava, sem
          // depender de nenhuma segunda fonte.
          final routePointsSnapshot = List<LatLng>.from(
            tripProvider.routePoints,
          );
          final vehicleDisplayNameSnapshot =
              tripProvider.selectedVehicle?.displayName ?? 'Veículo';
          final vehiclePlateSnapshot =
              tripProvider.selectedVehicle?.licensePlate;
          final distanceKmSnapshot = tripProvider.currentDistanceKm;

          if (!mounted) return;
          await Navigator.of(context).push(
            MaterialPageRoute(
              builder: (ctx) => TripSummaryScreen(
                routePoints: routePointsSnapshot,
                vehicleDisplayName: vehicleDisplayNameSnapshot,
                licensePlate: vehiclePlateSnapshot,
                distanceKm: distanceKmSnapshot,
                result: results,
                onCompensate: results.isEmission
                    ? () => _showCompensationDialog(
                        co2ToOffset: results.co2EmittedKg,
                        tripId: tripId,
                      )
                    : null,
              ),
            ),
          );

          if (mounted && !results.isEmission && results.creditsEarned > 0) {
            scaffoldMessenger.showSnackBar(
              SnackBar(
                content: Text(
                  '+ ${results.creditsEarned.toStringAsFixed(4)} B2Y Coins na sua carteira!',
                ),
                backgroundColor: Colors.amber[800],
              ),
            );
          }
        }
      } catch (e) {
        if (mounted) {
          scaffoldMessenger.showSnackBar(
            SnackBar(
              content: Text('Erro ao parar viagem: $e'),
              backgroundColor: Colors.redAccent,
            ),
          );
        }
      } finally {
        if (mounted) {
          _originController.clear();
          _destinationController.clear();
          await _fetchAndSetGpsTabOriginCity();
          tripProvider.resetTripState();
        }
      }
    } else {
      if (tripProvider.selectedVehicle == null) {
        scaffoldMessenger.showSnackBar(
          const SnackBar(
            content: Text('Selecione um veículo.'),
            backgroundColor: Colors.orangeAccent,
          ),
        );
        return;
      }
      try {
        bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
        if (!mounted) return;
        if (!serviceEnabled) {
          scaffoldMessenger.showSnackBar(
            const SnackBar(content: Text('GPS desativado.')),
          );
          return;
        }
        LocationPermission permission = await Geolocator.checkPermission();
        if (permission == LocationPermission.denied) {
          permission = await Geolocator.requestPermission();
          if (!mounted) return;
          if (permission == LocationPermission.denied) {
            scaffoldMessenger.showSnackBar(
              const SnackBar(content: Text('Permissão negada.')),
            );
            return;
          }
        }
        if (permission == LocationPermission.deniedForever) {
          if (!mounted) return;
          await _showPermissionDeniedPermanentlyDialog("localização");
          return;
        }

        await tripProvider.startTracking(
          captureStartImages: _captureAndUploadStartImages(),
        );
      } catch (e) {
        if (mounted) {
          scaffoldMessenger.showSnackBar(
            SnackBar(
              content: Text('Erro ao iniciar viagem: $e'),
              backgroundColor: Colors.redAccent,
            ),
          );
          tripProvider.resetTripState();
        }
      }
    }
  }

  Future<void> _fetchAndSetDistance() async {
    final String origin = _simulatedOriginController.text.trim();
    final String destination = _simulatedDestinationController.text.trim();
    if (origin.isEmpty || destination.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Preencha a cidade de origem e destino para buscar a distância.',
            ),
            backgroundColor: Colors.orangeAccent,
          ),
        );
      }
      return;
    }
    setState(() => _isFetchingDistance = true);
    try {
      final List<Location> originLocations = await locationFromAddress(origin);
      if (originLocations.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Não foi possível localizar a cidade de origem: $origin',
              ),
              backgroundColor: Colors.orangeAccent,
            ),
          );
        }
        return;
      }
      final List<Location> destinationLocations = await locationFromAddress(
        destination,
      );
      if (destinationLocations.isEmpty) {
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                'Não foi possível localizar a cidade de destino: $destination',
              ),
              backgroundColor: Colors.orangeAccent,
            ),
          );
        }
        return;
      }

      final Location originLocation = originLocations.first;
      final Location destinationLocation = destinationLocations.first;

      // Distância real via Cloud Function getDirections (proxy seguro, sem
      // chave exposta no app). Se falhar por qualquer motivo, cai no
      // cálculo de linha reta como plano B — a simulação nunca trava.
      double? routeDistanceKm;
      try {
        final directionsCloudFunctionUrl = Uri.parse(
          'https://getdirections-h666d3kl7a-uc.a.run.app'
          '?origin=${Uri.encodeComponent('${originLocation.latitude},${originLocation.longitude}')}'
          '&destination=${Uri.encodeComponent('${destinationLocation.latitude},${destinationLocation.longitude}')}',
        );
        final directionsResponse = await http.get(directionsCloudFunctionUrl);
        if (directionsResponse.statusCode == 200) {
          final directionsData = json.decode(directionsResponse.body);
          if (directionsData['status'] == 'OK' &&
              (directionsData['routes'] as List).isNotEmpty) {
            final int meters =
                directionsData['routes'][0]['legs'][0]['distance']['value']
                    as int;
            routeDistanceKm = meters / 1000.0;
          }
        }
      } catch (_) {
        // Falha silenciosa: segue para o fallback de linha reta abaixo.
      }

      final bool isRealRoute = routeDistanceKm != null;
      final double distanceInKm =
          routeDistanceKm ??
          (Geolocator.distanceBetween(
                originLocation.latitude,
                originLocation.longitude,
                destinationLocation.latitude,
                destinationLocation.longitude,
              ) /
              1000.0);

      if (!mounted) return;
      setState(
        () => _simulatedDistanceKmController.text = distanceInKm
            .toStringAsFixed(1),
      );
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            isRealRoute
                ? 'Distância pela rota: ${distanceInKm.toStringAsFixed(1)} KM.'
                : 'Distância aproximada (linha reta): ${distanceInKm.toStringAsFixed(1)} KM.',
          ),
          backgroundColor: isRealRoute ? Colors.green : Colors.orangeAccent,
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Erro ao calcular distância entre as cidades.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isFetchingDistance = false);
    }
  }

  Future<Iterable<String>> _fetchCityAutocompleteSuggestions(
    TextEditingValue textEditingValue,
  ) async {
    if (textEditingValue.text.isEmpty) return const Iterable<String>.empty();
    const String cloudFunctionUrl =
        'https://getplaceautocomplete-h666d3kl7a-uc.a.run.app';
    final String requestUrl =
        '$cloudFunctionUrl?input=${Uri.encodeComponent(textEditingValue.text)}';
    try {
      final response = await http.get(Uri.parse(requestUrl));
      if (mounted && response.statusCode == 200) {
        final data = json.decode(response.body);
        if (data['predictions'] != null && data['status'] == 'OK') {
          final predictions = data['predictions'] as List;
          return predictions.map((p) => p['description'] as String).toList();
        }
      }
    } catch (e) {
      /* Silently fail or log */
    }
    return const Iterable<String>.empty();
  }

  Future<void> _getCurrentLocationForOrigin() async {
    setState(() => _isFetchingCurrentLocationCity = true);
    try {
      bool serviceEnabled = await Geolocator.isLocationServiceEnabled();
      if (!mounted) return;
      final scaffoldMessenger = ScaffoldMessenger.of(context);
      if (!serviceEnabled) {
        scaffoldMessenger.showSnackBar(
          const SnackBar(content: Text('Serviço de GPS desativado.')),
        );
        return;
      }

      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
        if (!mounted) return;
        if (permission == LocationPermission.denied) {
          scaffoldMessenger.showSnackBar(
            const SnackBar(content: Text('Permissão de localização negada.')),
          );
          return;
        }
      }
      if (permission == LocationPermission.deniedForever) {
        if (!mounted) return;
        await _showPermissionDeniedPermanentlyDialog(
          "localização para cidade origem",
        );
        return;
      }

      Position position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.medium,
      );
      final String city = await _getCityFromCoordinates(position);

      if (mounted) {
        if (city != 'Local Desconhecido') {
          setState(() => _simulatedOriginController.text = city);
          scaffoldMessenger.showSnackBar(
            SnackBar(
              content: Text('Cidade origem definida: $city'),
              backgroundColor: Colors.green,
            ),
          );
        } else {
          scaffoldMessenger.showSnackBar(
            const SnackBar(
              content: Text(
                'Não foi possível determinar a cidade da sua localização atual.',
              ),
              backgroundColor: Colors.orangeAccent,
            ),
          );
        }
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Erro ao obter localização/cidade.'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isFetchingCurrentLocationCity = false);
    }
  }

  Future<void> _runTripSimulation() async {
    if (_selectedVehicleIdForSimulator == null ||
        _selectedVehicleTypeForSimulator == null) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Por favor, selecione um veículo para a simulação.'),
            backgroundColor: Colors.orangeAccent,
          ),
        );
      }
      return;
    }
    final distanceText = _simulatedDistanceKmController.text.trim().replaceAll(
      ',',
      '.',
    );
    if (distanceText.isEmpty) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Por favor, insira ou busque a distância em KM.'),
            backgroundColor: Colors.orangeAccent,
          ),
        );
      }
      return;
    }
    final double? distanceKm = double.tryParse(distanceText);
    if (distanceKm == null || distanceKm <= 0) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Por favor, insira uma distância válida em KM.'),
            backgroundColor: Colors.orangeAccent,
          ),
        );
      }
      return;
    }

    setState(() {
      _isCalculatingSimulation = true;
      _simulationResult = null;
    });

    final results = await _carbonService.getTripCalculationResults(
      vehicleType: _selectedVehicleTypeForSimulator!,
      distanceKm: distanceKm,
    );

    if (mounted) {
      setState(() {
        _simulationResult = results;
        _isCalculatingSimulation = false;
      });
    }
  }

  Widget _buildIndicatorsSection(String userId) {
    const Color kmColor = Colors.blueAccent;
    const Color co2SavedColor = Colors.greenAccent;
    const Color co2EmittedColor = Color(0xFFff4d4d);
    final Color co2OffsetColor = Colors.tealAccent[400]!;

    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('trips')
          .where('userId', isEqualTo: userId)
          .snapshots(),
      builder: (context, tripSnapshot) {
        double totalKm = 0.0;
        double totalCO2Saved = 0.0;
        double totalCO2Emitido = 0.0;

        bool tripIndicatorsLoading =
            tripSnapshot.connectionState == ConnectionState.waiting;

        if (tripSnapshot.hasData && tripSnapshot.data!.docs.isNotEmpty) {
          for (var doc in tripSnapshot.data!.docs) {
            final data = doc.data() as Map<String, dynamic>? ?? {};
            totalKm += (data['distanceKm'] as num?)?.toDouble() ?? 0.0;
            totalCO2Saved += (data['co2SavedKg'] as num?)?.toDouble() ?? 0.0;
            totalCO2Emitido +=
                (data['co2EmittedKg'] as num?)?.toDouble() ?? 0.0;
          }
        }
        final double netCo2ToOffset = totalCO2Emitido - _totalCo2Offset;

        final List<Map<String, dynamic>> indicatorsData = [
          {
            'title': 'KM TOTAL',
            'isLoading': tripIndicatorsLoading,
            'numericValue': totalKm,
            'fractionDigits': 1,
            'suffix': ' km',
            'icon': Icons.drive_eta_outlined,
            'color': kmColor,
            'action': null,
            'valueFontSize': 18.0,
          },
          {
            'title': 'CO₂ SEQUESTRADO',
            'isLoading': tripIndicatorsLoading,
            'numericValue': totalCO2Saved,
            'fractionDigits': 2,
            'suffix': ' kg',
            'icon': Icons.eco,
            'color': co2SavedColor,
            'action': null,
            'valueFontSize': 18.0,
          },
          {
            'title': 'CO₂ A COMPENSAR',
            'isLoading': tripIndicatorsLoading || _isCo2OffsetLoading,
            'numericValue': netCo2ToOffset > 0 ? netCo2ToOffset : 0.0,
            'fractionDigits': 2,
            'suffix': ' kg',
            'icon': Icons.smoke_free,
            'color': co2EmittedColor,
            'action':
                (netCo2ToOffset > 0.01 &&
                    !tripIndicatorsLoading &&
                    !_isCo2OffsetLoading)
                ? TextButton(
                    onPressed: () => _showCompensationDialog(
                      co2ToOffset: netCo2ToOffset,
                      tripId: 'general_offset',
                    ),
                    style: TextButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: co2EmittedColor,
                      minimumSize: Size.zero,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 3,
                      ),
                      textStyle: const TextStyle(
                        fontSize: 9,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    child: const Text('COMPENSAR'),
                  )
                : null,
            'valueFontSize': 26.0,
          },
          {
            'title': 'CO₂ COMPENSADO',
            'isLoading': _isCo2OffsetLoading,
            'numericValue': _totalCo2Offset,
            'fractionDigits': 2,
            'suffix': ' kg',
            'icon': Icons.shield_outlined,
            'color': co2OffsetColor,
            'action': null,
            'valueFontSize': 18.0,
          },
        ];

        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16.0),
          child: GridView.builder(
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 2,
              mainAxisSpacing: 12.0,
              crossAxisSpacing: 12.0,
              childAspectRatio: 1.45,
            ),
            itemCount: indicatorsData.length,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            itemBuilder: (context, index) {
              final data = indicatorsData[index];
              return IndicatorCard(
                title: data['title'],
                isLoading: data['isLoading'],
                icon: data['icon'],
                accentColor: data['color'],
                actionButton: data['action'],
                valueWidget: AnimatedDigitWidget(
                  value: data['numericValue'],
                  duration: const Duration(milliseconds: 800),
                  fractionDigits: data['fractionDigits'],
                  suffix: data['suffix'],
                  textStyle: GoogleFonts.orbitron(
                    color: data['color'] as Color,
                    fontSize: data['valueFontSize'] as double,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              );
            },
          ).animate().fadeIn(delay: 200.ms),
        );
      },
    );
  }

  Widget _buildGpsTrackingTabContent(
    ThemeData theme,
    Color subtleTextColor,
    Color primaryColor,
  ) {
    final errorColor = theme.colorScheme.error;
    final accentColor = primaryColor;

    final tripProvider = context.watch<TripProvider>();

    bool isCurrentlyProcessingImages =
        tripProvider.isProcessingStartImages ||
        tripProvider.isProcessingEndImage;
    bool canEditFields =
        !tripProvider.isTracking &&
        !isCurrentlyProcessingImages &&
        !_isFetchingGpsTabOrigin &&
        !tripProvider.isLoadingGpsSave;

    final bool isSelectedVehicleTruck =
        tripProvider.selectedVehicle?.category == 'Caminhao';

    return Card(
      elevation: 4,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      color: Colors.grey[900]!.withAlpha(128),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Monitorar Viagem GPS',
              style: GoogleFonts.orbitron(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 16),
            GestureDetector(
              onTap: (tripProvider.isTracking || isCurrentlyProcessingImages)
                  ? null
                  : _showVehicleSelectionDialogForTracking,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(
                  tripProvider.selectedVehicle?.vehicleType?.icon ??
                      Icons.directions_car,
                  color: tripProvider.selectedVehicle != null
                      ? tripProvider.selectedVehicle!.vehicleType!.displayColor
                      : subtleTextColor,
                  size: 30,
                ),
                title: Text(
                  'Veículo Selecionado:',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: subtleTextColor,
                  ),
                ),
                subtitle: Text(
                  tripProvider.selectedVehicle?.displayName ??
                      "Selecione um veículo",
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: tripProvider.selectedVehicle != null
                        ? FontWeight.bold
                        : FontWeight.normal,
                    color: tripProvider.selectedVehicle == null
                        ? errorColor
                        : Colors.white70,
                  ),
                ),
                trailing: const Icon(
                  Icons.arrow_drop_down,
                  color: Colors.white70,
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _originController,
              enabled: canEditFields && !_isFetchingGpsTabOrigin,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                labelText: 'Origem',
                labelStyle: TextStyle(color: subtleTextColor),
                hintText: _isFetchingGpsTabOrigin
                    ? 'Detectando origem...'
                    : (_originController.text.isEmpty
                          ? 'Não detectada ou digite'
                          : ''),
                hintStyle: TextStyle(color: subtleTextColor.withAlpha(128)),
                isDense: true,
                prefixIcon: _isFetchingGpsTabOrigin
                    ? const Padding(
                        padding: EdgeInsets.all(12.0),
                        child: SpinKitFadingCircle(
                          color: Colors.cyanAccent,
                          size: 20.0,
                        ),
                      )
                    : Icon(Icons.trip_origin, color: subtleTextColor),
                filled: true,
                fillColor: Colors.black.withAlpha(51),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: accentColor),
                ),
              ),
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _destinationController,
              enabled: canEditFields,
              style: const TextStyle(color: Colors.white),
              decoration: InputDecoration(
                labelText: 'Destino (Opcional)',
                labelStyle: TextStyle(color: subtleTextColor),
                hintText: 'Ex: Mercado, Academia...',
                hintStyle: TextStyle(color: subtleTextColor.withAlpha(128)),
                isDense: true,
                prefixIcon: Icon(Icons.flag_outlined, color: subtleTextColor),
                filled: true,
                fillColor: Colors.black.withAlpha(51),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: accentColor),
                ),
              ),
            ),
            const SizedBox(height: 16),
            if (tripProvider.isTracking) ...[
              LiveTripMap(
                routePoints: tripProvider.routePoints,
                currentPosition: tripProvider.currentPosition,
                vehicleDisplayName:
                    tripProvider.selectedVehicle?.displayName ?? 'Veículo',
                licensePlate: tripProvider.selectedVehicle?.licensePlate,
                vehicleIcon:
                    tripProvider.selectedVehicle?.vehicleType?.icon ??
                    Icons.directions_car,
                accentColor: accentColor,
              ).animate().fadeIn(),
              const SizedBox(height: 12),
              Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8.0),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(Icons.route, color: accentColor, size: 24),
                          const SizedBox(width: 8),
                          Text(
                            '${tripProvider.currentDistanceKm.toStringAsFixed(2)} km',
                            style: TextStyle(
                              fontSize: 20,
                              fontWeight: FontWeight.bold,
                              color: accentColor,
                            ),
                          ),
                          const SizedBox(width: 10),
                          SpinKitPulse(color: accentColor, size: 15.0),
                        ],
                      ),
                    ),
                  )
                  .animate(onPlay: (c) => c.repeat())
                  .shimmer(
                    delay: 400.ms,
                    duration: 1000.ms,
                    color: Colors.white.withAlpha(26),
                  ),
            ],
            const SizedBox(height: 16),
            Center(
              child:
                  (tripProvider.isLoadingGpsSave ||
                      tripProvider.isProcessingStartImages ||
                      tripProvider.isProcessingEndImage)
                  ? Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Column(
                        children: [
                          SpinKitWave(color: accentColor, size: 25.0),
                          const SizedBox(height: 8),
                          Text(
                            tripProvider.loadingMessage,
                            style: TextStyle(color: subtleTextColor),
                          ),
                        ],
                      ),
                    )
                  : ElevatedButton.icon(
                      onPressed:
                          (tripProvider.selectedVehicle != null ||
                              tripProvider.isTracking)
                          ? _toggleTracking
                          : null,
                      icon: Icon(
                        tripProvider.isTracking
                            ? Icons.stop_circle_outlined
                            : Icons.play_circle_outline,
                        size: 22,
                      ),
                      label: Padding(
                        padding: const EdgeInsets.symmetric(vertical: 10.0),
                        child: Text(
                          tripProvider.isTracking
                              ? 'Parar e Salvar Viagem'
                              : 'Iniciar Viagem',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: tripProvider.isTracking
                            ? errorColor.withAlpha(230)
                            : accentColor,
                        foregroundColor: tripProvider.isTracking
                            ? Colors.white
                            : Colors.black87,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 25,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(30),
                        ),
                        elevation: 8,
                        shadowColor: tripProvider.isTracking
                            ? errorColor
                            : accentColor,
                        disabledBackgroundColor: Colors.grey[800],
                      ),
                    ).animate().scale(delay: 100.ms),
            ),
            if (!tripProvider.isTracking &&
                isSelectedVehicleTruck &&
                !isCurrentlyProcessingImages)
              Padding(
                padding: const EdgeInsets.only(top: 10.0),
                child: SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    onPressed: () =>
                        _navigateToIdleSession(tripProvider.selectedVehicle!),
                    icon: const Icon(Icons.timer_outlined, size: 20),
                    label: const Text(
                      'Espera / Bombeamento',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                      ),
                      overflow: TextOverflow.ellipsis,
                      maxLines: 1,
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: Colors.deepOrangeAccent,
                      foregroundColor: Colors.black87,
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(30),
                      ),
                      elevation: 8,
                      shadowColor: Colors.deepOrangeAccent,
                    ),
                  ),
                ).animate().scale(delay: 150.ms),
              ),
            if (!tripProvider.isTracking &&
                tripProvider.selectedVehicle == null &&
                !isCurrentlyProcessingImages)
              Padding(
                padding: const EdgeInsets.only(top: 10.0),
                child: Center(
                  child: Text(
                    "Selecione um veículo para iniciar o monitoramento.",
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: errorColor.withAlpha(204),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildTripSimulatorTabContent(
    ThemeData theme,
    Color subtleTextColor,
    Color primaryColor,
  ) {
    final errorColor = theme.colorScheme.error;
    final accentColor = primaryColor;

    return Card(
      elevation: 4,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      color: Colors.grey[900]!.withAlpha(128),
      child: Padding(
        padding: const EdgeInsets.all(16.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              'Simulador de Viagem',
              style: GoogleFonts.orbitron(
                fontSize: 16,
                fontWeight: FontWeight.bold,
                color: Colors.white,
              ),
            ),
            const SizedBox(height: 16),
            GestureDetector(
              onTap: _showVehicleSelectionDialogForSimulator,
              child: ListTile(
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: Icon(
                  _selectedVehicleTypeForSimulator?.icon ??
                      Icons.directions_car,
                  color: _selectedVehicleIdForSimulator != null
                      ? (_selectedVehicleTypeForSimulator?.displayColor)
                      : subtleTextColor,
                ),
                title: Text(
                  'Veículo para Simulação:',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: subtleTextColor,
                  ),
                ),
                subtitle: Text(
                  _simulatedVehicleDisplayName ?? "Selecione um veículo",
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: _selectedVehicleIdForSimulator != null
                        ? FontWeight.bold
                        : FontWeight.normal,
                    color: _selectedVehicleIdForSimulator == null
                        ? errorColor
                        : Colors.white70,
                  ),
                ),
                trailing: const Icon(
                  Icons.arrow_drop_down,
                  color: Colors.white70,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Autocomplete<String>(
              optionsBuilder: _fetchCityAutocompleteSuggestions,
              onSelected: (String selection) {
                _simulatedOriginController.text = selection;
                FocusScope.of(
                  context,
                ).requestFocus(_simulatedDestinationFocusNode); // Move focus
              },
              fieldViewBuilder:
                  (
                    BuildContext context,
                    TextEditingController fieldTextEditingController,
                    FocusNode fieldFocusNode,
                    VoidCallback onFieldSubmitted,
                  ) {
                    if (_simulatedOriginController.text !=
                        fieldTextEditingController.text) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) {
                          fieldTextEditingController.text =
                              _simulatedOriginController.text;
                          fieldTextEditingController
                              .selection = TextSelection.fromPosition(
                            TextPosition(
                              offset: fieldTextEditingController.text.length,
                            ),
                          );
                        }
                      });
                    }
                    return TextFormField(
                      controller: fieldTextEditingController,
                      focusNode: _simulatedOriginFocusNode,
                      onChanged: (text) =>
                          _simulatedOriginController.text = text,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        labelText: 'Cidade Origem',
                        labelStyle: TextStyle(color: subtleTextColor),
                        hintText: 'Ex: São Paulo',
                        hintStyle: TextStyle(
                          color: subtleTextColor.withAlpha(128),
                        ),
                        isDense: true,
                        prefixIcon: _isFetchingCurrentLocationCity
                            ? const Padding(
                                padding: EdgeInsets.all(12.0),
                                child: SpinKitFadingCircle(
                                  color: Colors.cyanAccent,
                                  size: 20.0,
                                ),
                              )
                            : IconButton(
                                icon: Icon(
                                  Icons.my_location,
                                  color: accentColor,
                                ),
                                tooltip: 'Usar localização atual',
                                onPressed: _getCurrentLocationForOrigin,
                              ),
                        filled: true,
                        fillColor: Colors.black.withAlpha(51),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: accentColor),
                        ),
                      ),
                    );
                  },
              optionsViewBuilder:
                  (
                    BuildContext context,
                    AutocompleteOnSelected<String> onSelected,
                    Iterable<String> options,
                  ) {
                    return Align(
                      alignment: Alignment.topLeft,
                      child: Material(
                        elevation: 4.0,
                        color: Colors.grey[800],
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: 200,
                            maxWidth: MediaQuery.of(context).size.width - 40,
                          ),
                          child: ListView.builder(
                            padding: EdgeInsets.zero,
                            shrinkWrap: true,
                            itemCount: options.length,
                            itemBuilder: (BuildContext context, int index) {
                              final String option = options.elementAt(index);
                              return InkWell(
                                onTap: () => onSelected(option),
                                child: Padding(
                                  padding: const EdgeInsets.all(16.0),
                                  child: Text(
                                    option,
                                    style: const TextStyle(color: Colors.white),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    );
                  },
            ),
            const SizedBox(height: 10),
            Autocomplete<String>(
              optionsBuilder: _fetchCityAutocompleteSuggestions,
              onSelected: (String selection) {
                _simulatedDestinationController.text = selection;
                _simulatedDestinationFocusNode.unfocus();
              },
              fieldViewBuilder:
                  (
                    BuildContext context,
                    TextEditingController fieldTextEditingController,
                    FocusNode fieldFocusNode,
                    VoidCallback onFieldSubmitted,
                  ) {
                    if (_simulatedDestinationController.text !=
                        fieldTextEditingController.text) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) {
                          fieldTextEditingController.text =
                              _simulatedDestinationController.text;
                          fieldTextEditingController
                              .selection = TextSelection.fromPosition(
                            TextPosition(
                              offset: fieldTextEditingController.text.length,
                            ),
                          );
                        }
                      });
                    }
                    return TextFormField(
                      controller: fieldTextEditingController,
                      focusNode: _simulatedDestinationFocusNode,
                      onChanged: (text) =>
                          _simulatedDestinationController.text = text,
                      style: const TextStyle(color: Colors.white),
                      decoration: InputDecoration(
                        labelText: 'Cidade Destino',
                        labelStyle: TextStyle(color: subtleTextColor),
                        hintText: 'Ex: Rio de Janeiro',
                        hintStyle: TextStyle(
                          color: subtleTextColor.withAlpha(128),
                        ),
                        isDense: true,
                        prefixIcon: Icon(
                          Icons.pin_drop_outlined,
                          color: subtleTextColor,
                        ),
                        filled: true,
                        fillColor: Colors.black.withAlpha(51),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide.none,
                        ),
                        focusedBorder: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12),
                          borderSide: BorderSide(color: accentColor),
                        ),
                      ),
                    );
                  },
              optionsViewBuilder:
                  (
                    BuildContext context,
                    AutocompleteOnSelected<String> onSelected,
                    Iterable<String> options,
                  ) {
                    return Align(
                      alignment: Alignment.topLeft,
                      child: Material(
                        elevation: 4.0,
                        color: Colors.grey[800],
                        child: ConstrainedBox(
                          constraints: BoxConstraints(
                            maxHeight: 200,
                            maxWidth: MediaQuery.of(context).size.width - 40,
                          ),
                          child: ListView.builder(
                            padding: EdgeInsets.zero,
                            shrinkWrap: true,
                            itemCount: options.length,
                            itemBuilder: (BuildContext context, int index) {
                              final String option = options.elementAt(index);
                              return InkWell(
                                onTap: () => onSelected(option),
                                child: Padding(
                                  padding: const EdgeInsets.all(16.0),
                                  child: Text(
                                    option,
                                    style: const TextStyle(color: Colors.white),
                                  ),
                                ),
                              );
                            },
                          ),
                        ),
                      ),
                    );
                  },
            ),
            const SizedBox(height: 10),
            TextFormField(
              controller: _simulatedDistanceKmController,
              style: const TextStyle(color: Colors.white),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                labelText: 'Distância (KM)',
                labelStyle: TextStyle(color: subtleTextColor),
                hintText: 'Preencha origem/destino ou digite',
                hintStyle: TextStyle(color: subtleTextColor.withAlpha(128)),
                isDense: true,
                prefixIcon: Icon(
                  Icons.social_distance_outlined,
                  color: subtleTextColor,
                ),
                suffixIcon: _isFetchingDistance
                    ? const Padding(
                        padding: EdgeInsets.all(12.0),
                        child: SpinKitFadingCircle(
                          color: Colors.cyanAccent,
                          size: 20.0,
                        ),
                      )
                    : null,
                filled: true,
                fillColor: Colors.black.withAlpha(51),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide(color: accentColor),
                ),
              ),
            ),
            const SizedBox(height: 20),
            Center(
              child: _isCalculatingSimulation
                  ? SpinKitWave(color: accentColor, size: 25.0)
                  : ElevatedButton.icon(
                      onPressed: _runTripSimulation,
                      icon: const Icon(Icons.calculate_outlined, size: 20),
                      label: const Padding(
                        padding: EdgeInsets.symmetric(vertical: 10.0),
                        child: Text(
                          'Calcular Simulação',
                          style: TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: accentColor,
                        foregroundColor: Colors.black87,
                        padding: const EdgeInsets.symmetric(
                          horizontal: 25,
                          vertical: 10,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(30),
                        ),
                        elevation: 8,
                        shadowColor: accentColor,
                      ),
                    ).animate().scale(delay: 100.ms),
            ),
            Builder(
              builder: (context) {
                final result = _simulationResult;

                if (result != null && !_isCalculatingSimulation) {
                  return Column(
                    children: [
                      const SizedBox(height: 20),
                      Divider(color: subtleTextColor.withAlpha(100)),
                      const SizedBox(height: 12),
                      Text(
                        'Resultados da Simulação:',
                        style: GoogleFonts.orbitron(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                          color: Colors.white70,
                        ),
                      ),
                      const SizedBox(height: 10),
                      _InfoRowSimulator(
                        icon: result.isEmission ? Icons.smoke_free : Icons.eco,
                        label: result.isEmission
                            ? 'CO₂ Emitido:'
                            : 'CO₂ Sequestrado/Evitado:',
                        value:
                            '${result.isEmission ? result.co2EmittedKg.toStringAsFixed(2) : result.co2SavedKg.toStringAsFixed(2)} kg',
                        iconColor: result.isEmission
                            ? Colors.redAccent
                            : Colors.greenAccent[400]!,
                      ),
                      const SizedBox(height: 6),
                      if (result.isEmission)
                        _InfoRowSimulator(
                          icon: Icons.price_change_outlined,
                          label: 'Custo para Compensar:',
                          value:
                              'R\$ ${result.compensationCostBRL.toStringAsFixed(2)}',
                          iconColor: Colors.amberAccent[100]!,
                        ),
                      if (!result.isEmission)
                        _InfoRowSimulator(
                          icon: Icons.monetization_on_outlined,
                          label: 'Créditos Gerados (B2Y):',
                          value: result.creditsEarned.toStringAsFixed(4),
                          iconColor: Colors.amberAccent[100]!,
                        ),
                    ],
                  );
                }
                return const SizedBox.shrink();
              },
            ),
            if (!_isCalculatingSimulation &&
                _selectedVehicleIdForSimulator == null)
              Padding(
                padding: const EdgeInsets.only(top: 10.0),
                child: Center(
                  child: Text(
                    "Selecione um veículo para simular.",
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: errorColor.withAlpha(204),
                    ),
                    textAlign: TextAlign.center,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildVehicleSectionHeader(ThemeData theme, Color primaryColor) {
    final titleColor = Colors.white.withAlpha(230);
    final buttonColor = primaryColor;
    return Padding(
      padding: const EdgeInsets.only(top: 16.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Text(
            'Meus Veículos',
            style: GoogleFonts.orbitron(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: titleColor,
            ),
          ),
          Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextButton.icon(
                icon: Icon(
                  Icons.add_circle_outline,
                  size: 18,
                  color: buttonColor,
                ),
                label: Text(
                  'Adicionar',
                  style: TextStyle(
                    color: buttonColor.withAlpha(204),
                    fontSize: 13,
                  ),
                ),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: _navigateToAddVehicle,
              ),
              const SizedBox(width: 0),
              TextButton.icon(
                icon: Icon(
                  Icons.list_alt_rounded,
                  size: 18,
                  color: Colors.grey[500],
                ),
                label: Text(
                  'Gerenciar',
                  style: TextStyle(color: Colors.grey[500], fontSize: 13),
                ),
                style: TextButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                ),
                onPressed: _navigateToFleetManagement,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildVehicleList(
    String userId,
    ThemeData theme,
    Color primaryColor,
    Color subtleTextColor,
  ) {
    final tripProvider = context.watch<TripProvider>();
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('vehicles')
          .where('userId', isEqualTo: userId)
          .orderBy('createdAt', descending: true)
          .snapshots(),
      builder: (context, vehicleSnapshot) {
        if (vehicleSnapshot.connectionState == ConnectionState.waiting) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.symmetric(vertical: 30.0),
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
          );
        }
        if (!vehicleSnapshot.hasData || vehicleSnapshot.data!.docs.isEmpty) {
          return Card(
            elevation: 1,
            color: Colors.grey[850]!.withAlpha(153),
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(
                vertical: 20.0,
                horizontal: 16.0,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    Icons.directions_car_outlined,
                    color: Colors.white.withAlpha(153),
                    size: 30,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'Nenhum veículo cadastrado.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Colors.white.withAlpha(153)),
                  ),
                  const SizedBox(height: 15),
                  ElevatedButton.icon(
                    icon: const Icon(Icons.add, size: 18),
                    label: const Text("Adicionar Veículo"),
                    onPressed: _navigateToAddVehicle,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: primaryColor,
                      foregroundColor: Colors.black87,
                      padding: const EdgeInsets.symmetric(
                        horizontal: 16,
                        vertical: 10,
                      ),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(8),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ).animate().fadeIn();
        }

        final vehicleDocs = vehicleSnapshot.data!.docs;
        final modelIds = vehicleDocs
            .map(
              (doc) =>
                  (doc.data() as Map<String, dynamic>)['modelId'] as String?,
            )
            .where((id) => id != null)
            .toList();

        if (modelIds.isEmpty) {
          return const Center(
            child: Padding(
              padding: EdgeInsets.all(16.0),
              child: Text(
                'Veículos com cadastro antigo. Por favor, cadastre novamente.',
                style: TextStyle(color: Colors.orangeAccent),
              ),
            ),
          );
        }

        return FutureBuilder<QuerySnapshot>(
          future: FirebaseFirestore.instance
              .collection('vehicle_models')
              .where(FieldPath.documentId, whereIn: modelIds)
              .get(),
          builder: (context, modelSnapshot) {
            if (modelSnapshot.connectionState == ConnectionState.waiting) {
              return const Center(
                child: Padding(
                  padding: EdgeInsets.symmetric(vertical: 30.0),
                  child: CircularProgressIndicator(strokeWidth: 2),
                ),
              );
            }
            if (!modelSnapshot.hasData) {
              return const Center(
                child: Text(
                  'Não foi possível carregar os detalhes dos veículos.',
                ),
              );
            }

            final modelsDataMap = {
              for (var doc in modelSnapshot.data!.docs)
                doc.id: doc.data() as Map<String, dynamic>,
            };

            return ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: vehicleDocs.length,
              separatorBuilder: (context, index) => const SizedBox(height: 8),
              itemBuilder: (context, index) {
                final vehicleDoc = vehicleDocs[index];
                final vehicleData = vehicleDoc.data() as Map<String, dynamic>;
                final userVehicleId = vehicleDoc.id;
                final modelId = vehicleData['modelId'] as String?;
                final modelData = modelsDataMap[modelId];

                if (modelData == null) {
                  return ListTile(
                    title: Text(
                      'Erro: Modelo ID $modelId não encontrado.',
                      style: const TextStyle(color: Colors.red),
                    ),
                  );
                }

                final vehicleType = vehicleTypeFromString(modelData['type']);
                final displayName =
                    '${modelData['make'] ?? '?'} ${modelData['model'] ?? '?'} (${modelData['year']})';
                final isSelected =
                    userVehicleId == tripProvider.selectedVehicle?.vehicleId;

                return Card(
                  margin: EdgeInsets.zero,
                  elevation: isSelected ? 6 : 2,
                  color: Colors.grey[850]!.withAlpha(153),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                    side: BorderSide(
                      color: isSelected ? primaryColor : Colors.grey.shade700,
                      width: isSelected ? 2.0 : 0.8,
                    ),
                  ),
                  child: InkWell(
                    onTap: () =>
                        context.read<TripProvider>().selectVehicleForTrip(
                          SelectedVehicleInfo(
                            vehicleId: userVehicleId,
                            vehicleType: vehicleType,
                            displayName: displayName,
                            licensePlate:
                                vehicleData['licensePlate'] as String?,
                            category: vehicleData['category'] as String?,
                          ),
                        ),
                    borderRadius: BorderRadius.circular(12),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12.0,
                        vertical: 10.0,
                      ),
                      child: ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(
                          vehicleType?.icon ?? Icons.help_outline,
                          color: isSelected
                              ? primaryColor
                              : (vehicleType?.displayColor ?? Colors.white70),
                          size: 28,
                        ),
                        title: Text(
                          displayName,
                          style: TextStyle(
                            fontWeight: isSelected
                                ? FontWeight.bold
                                : FontWeight.w500,
                            fontSize: 15,
                            color: Colors.white,
                          ),
                        ),
                        subtitle: Text(
                          '${vehicleData['licensePlate'] ?? 'Sem placa'}\nTipo: ${vehicleType?.displayName ?? modelData['type'] ?? '?'}',
                          style: TextStyle(
                            color: subtleTextColor,
                            fontSize: 12.5,
                            height: 1.3,
                          ),
                        ),
                        trailing: isSelected
                            ? Icon(
                                Icons.check_circle,
                                color: primaryColor,
                                size: 22,
                              )
                            : Icon(
                                Icons.radio_button_unchecked,
                                color: subtleTextColor.withAlpha(128),
                                size: 20,
                              ),
                      ),
                    ),
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Widget _buildNavigationButtons() {
    final navItems = <_NavItem>[
      _NavItem(
        icon: Icons.shield,
        label: 'Emblemas',
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const BadgesScreen())),
      ),
      _NavItem(
        icon: Icons.receipt_long,
        label: 'Extrato',
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const TransactionHistoryScreen()),
        ),
      ),
      _NavItem(
        icon: Icons.history,
        label: 'Histórico',
        onPressed: _navigateToTripHistory,
      ),
      _NavItem(
        icon: Icons.bar_chart,
        label: 'Relatórios',
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const ReportsScreen())),
      ),
      _NavItem(
        icon: Icons.store,
        label: 'Loja B2Y',
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const MarketplaceScreen())),
      ),
      _NavItem(
        icon: Icons.satellite_alt_outlined,
        label: 'Área de Mata',
        onPressed: () => Navigator.of(context).push(
          MaterialPageRoute(builder: (_) => const ForestAreasListScreen()),
        ),
      ),
      _NavItem(
        icon: Icons.star,
        label: 'Seja PRO',
        isHighlight: true,
        onPressed: () => Navigator.of(
          context,
        ).push(MaterialPageRoute(builder: (_) => const PremiumScreen())),
      ),
    ];

    return GridView.builder(
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: 3,
        mainAxisSpacing: 10.0,
        crossAxisSpacing: 10.0,
        childAspectRatio: 0.95,
      ),
      itemCount: navItems.length,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      itemBuilder: (context, index) => _buildNavTile(navItems[index]),
    ).animate().fadeIn(delay: 800.ms);
  }

  Widget _buildNavTile(_NavItem item) {
    final Color accent = item.isHighlight
        ? Colors.amberAccent[400]!
        : Colors.cyanAccent[400]!;
    return Material(
      color: Colors.grey[900]!.withAlpha(140),
      borderRadius: BorderRadius.circular(14),
      child: InkWell(
        borderRadius: BorderRadius.circular(14),
        onTap: item.onPressed,
        child: Container(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: item.isHighlight
                  ? accent.withAlpha(102)
                  : Colors.grey[800]!,
              width: 1,
            ),
          ),
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(item.icon, size: 22, color: accent),
              const SizedBox(height: 6),
              Text(
                item.label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 11.5,
                  color: Colors.white70,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildLastThreeTripsSection(String userId, Color accentColor) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance
          .collection('trips')
          .where('userId', isEqualTo: userId)
          .orderBy('endTime', descending: true)
          .limit(3)
          .snapshots(),
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting &&
            !snapshot.hasData) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 20.0),
            child: Center(
              child: SpinKitFadingCircle(color: Colors.white70, size: 30.0),
            ),
          );
        }
        if (snapshot.hasError) {
          return Text(
            'Erro ao carregar últimas viagens: ${snapshot.error}',
            style: const TextStyle(color: Colors.redAccent),
          );
        }
        if (!snapshot.hasData || snapshot.data!.docs.isEmpty) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 16.0),
            child: Center(
              child: Text(
                'Nenhuma viagem registrada ainda.',
                style: TextStyle(color: Colors.white70),
              ),
            ),
          );
        }

        final trips = snapshot.data!.docs;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 24.0, bottom: 8.0),
              child: Text(
                'Últimas Viagens Registradas:',
                style: GoogleFonts.orbitron(
                  fontSize: 16,
                  fontWeight: FontWeight.w600,
                  color: Colors.white.withAlpha(217),
                ),
              ),
            ),
            ListView.builder(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: trips.length,
              itemBuilder: (context, index) {
                final tripDoc = trips[index];
                final tripData = tripDoc.data() as Map<String, dynamic>;

                String origin =
                    tripData['origin']?.toString() ?? 'Origem desconhecida';
                String destination =
                    tripData['destination']?.toString() ??
                    'Destino desconhecido';
                double distance =
                    (tripData['distanceKm'] as num?)?.toDouble() ?? 0.0;
                Timestamp? endTimeStamp = tripData['endTime'] as Timestamp?;
                String formattedDate = 'Data indisponível';
                if (endTimeStamp != null) {
                  DateTime endDate = endTimeStamp.toDate();
                  formattedDate =
                      "${endDate.day.toString().padLeft(2, '0')}/${endDate.month.toString().padLeft(2, '0')}/${endDate.year} às ${endDate.hour.toString().padLeft(2, '0')}:${endDate.minute.toString().padLeft(2, '0')}";
                }

                final double co2Saved =
                    (tripData['co2SavedKg'] as num?)?.toDouble() ?? 0.0;
                final double co2Emitted =
                    (tripData['co2EmittedKg'] as num?)?.toDouble() ?? 0.0;
                final bool wasEmissionTrip = co2Emitted > 0;

                return Card(
                  color: Colors.grey[850]?.withAlpha(200),
                  margin: const EdgeInsets.symmetric(vertical: 5.0),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12.0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '$origin → $destination',
                          style: TextStyle(
                            color: accentColor,
                            fontWeight: FontWeight.bold,
                            fontSize: 15,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Text(
                          formattedDate,
                          style: TextStyle(
                            color: Colors.white.withAlpha(204),
                            fontSize: 12.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Distância: ${distance.toStringAsFixed(1)} km',
                              style: TextStyle(
                                color: Colors.white.withAlpha(204),
                                fontSize: 12.5,
                              ),
                            ),
                            Column(
                              crossAxisAlignment: CrossAxisAlignment.end,
                              children: [
                                Text(
                                  wasEmissionTrip
                                      ? 'CO₂ Emitido: ${co2Emitted.toStringAsFixed(2)} kg'
                                      : 'CO₂ Salvo: ${co2Saved.toStringAsFixed(2)} kg',
                                  style: TextStyle(
                                    color: wasEmissionTrip
                                        ? Colors.orangeAccent
                                        : Colors.greenAccent,
                                    fontSize: 12,
                                  ),
                                ),
                                Text(
                                  'Créditos: ${(tripData['creditsEarned'] as num?)?.toDouble().toStringAsFixed(4) ?? '0.0000'}',
                                  style: const TextStyle(
                                    color: Colors.lightGreenAccent,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ).animate().fadeIn(delay: (100 * index).ms).slideX(begin: -0.1);
              },
            ),
          ],
        );
      },
    );
  }

  Widget _buildGpsTrackingTabContentWrapper(
    ThemeData theme,
    Color subtleTextColor,
    Color primaryColor,
  ) {
    final user = _currentUser;
    if (user == null) {
      return const Center(child: Text("Erro: Usuário não encontrado."));
    }
    final String userId = user.uid;

    return ListView(
      controller: _gpsTabScrollController,
      padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 80.0),
      children: [
        _buildGpsTrackingTabContent(theme, subtleTextColor, primaryColor),
        const SizedBox(height: 24),
        const SizedBox(height: 220, child: DigitalWalletCard()),
        const SizedBox(height: 20),
        _buildIndicatorsSection(userId),
        const SizedBox(height: 16),
        GreenJourneyCard(userId: userId),
        const SizedBox(height: 12),
        Divider(height: 30, thickness: 0.5, color: Colors.grey[800]),
        _buildVehicleSectionHeader(theme, primaryColor),
        const SizedBox(height: 10),
        _buildVehicleList(userId, theme, primaryColor, subtleTextColor),
        _buildLastThreeTripsSection(userId, primaryColor),
        const SizedBox(height: 20),
        _buildNavigationButtons(),
        const SizedBox(height: 24),
        Text(
          'Eletropostos Próximos',
          style: GoogleFonts.orbitron(
            fontSize: 18,
            fontWeight: FontWeight.bold,
            color: Colors.white.withAlpha(230),
          ),
        ),
        const SizedBox(height: 10),
        const EvChargingMap(),
        const SizedBox(height: 24),
        const AdBannerPlaceholder(),
        const SizedBox(height: 16),
        Center(
          child: Text(
            _packageInfo != null
                ? 'v${_packageInfo!.version} (build ${_packageInfo!.buildNumber})'
                : 'v...',
            style: TextStyle(color: Colors.white.withAlpha(60), fontSize: 11),
          ),
        ),
        const SizedBox(height: 12),
      ],
    );
  }

  Widget _buildTripSimulatorTabContentWrapper(
    ThemeData theme,
    Color subtleTextColor,
    Color primaryColor,
  ) {
    return SingleChildScrollView(
      controller: _simulatorTabScrollController,
      padding: const EdgeInsets.fromLTRB(16.0, 16.0, 16.0, 80.0),
      child: _buildTripSimulatorTabContent(
        theme,
        subtleTextColor,
        primaryColor,
      ),
    );
  }

  Future<void> _showAboutDialog() async {
    if (!mounted) return;
    await showDialog(
      context: context,
      builder: (BuildContext context) {
        return AlertDialog(
          backgroundColor: const Color(0xFF2c2c2e),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(16),
          ),
          title: Row(
            children: [
              const Icon(Icons.info_outline, color: Colors.cyanAccent),
              const SizedBox(width: 10),
              Text('Sobre', style: GoogleFonts.orbitron(color: Colors.white)),
            ],
          ),
          content: SingleChildScrollView(
            child: ListBody(
              children: <Widget>[
                const Text(
                  'Desenvolvido por:',
                  style: TextStyle(color: Colors.white70),
                ),
                Text(
                  'B2Y Group',
                  style: GoogleFonts.orbitron(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (_packageInfo != null) ...[
                  Text(
                    'Versão ${_packageInfo!.version} (build ${_packageInfo!.buildNumber})',
                    style: const TextStyle(color: Colors.white54, fontSize: 12),
                  ),
                  const SizedBox(height: 8),
                ],
                const Divider(color: Colors.white24, height: 24),
                const Text(
                  'Contato para parcerias e projetos:',
                  style: TextStyle(color: Colors.white70),
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () => launchUrl(Uri.parse('mailto:b2ylion@gmail.com')),
                  child: const Text(
                    'b2ylion@gmail.com',
                    style: TextStyle(
                      color: Colors.cyanAccent,
                      decoration: TextDecoration.underline,
                      decorationColor: Colors.cyanAccent,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () =>
                      launchUrl(Uri.parse('https://wa.me/5511982323459')),
                  child: const Text(
                    '+55 11 98232-3459',
                    style: TextStyle(
                      color: Colors.cyanAccent,
                      decoration: TextDecoration.underline,
                      decorationColor: Colors.cyanAccent,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () =>
                      launchUrl(Uri.parse('https://group-tau.vercel.app/')),
                  child: const Text(
                    'group-tau.vercel.app',
                    style: TextStyle(
                      color: Colors.cyanAccent,
                      decoration: TextDecoration.underline,
                      decorationColor: Colors.cyanAccent,
                    ),
                  ),
                ),
                const Divider(color: Colors.white24, height: 24),
                InkWell(
                  onTap: () => launchUrl(
                    Uri.parse('https://b2y-carbon-app.web.app/privacy.html'),
                  ),
                  child: const Text(
                    'Política de Privacidade',
                    style: TextStyle(
                      color: Colors.cyanAccent,
                      decoration: TextDecoration.underline,
                      decorationColor: Colors.cyanAccent,
                    ),
                  ),
                ),
                const SizedBox(height: 8),
                InkWell(
                  onTap: () => launchUrl(
                    Uri.parse('https://b2y-carbon-app.web.app/terms.html'),
                  ),
                  child: const Text(
                    'Termos de Uso',
                    style: TextStyle(
                      color: Colors.cyanAccent,
                      decoration: TextDecoration.underline,
                      decorationColor: Colors.cyanAccent,
                    ),
                  ),
                ),
              ],
            ),
          ),
          actions: <Widget>[
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text(
                'Fechar',
                style: TextStyle(color: Colors.white),
              ),
            ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = _currentUser;
    final theme = Theme.of(context);

    final userProvider = Provider.of<UserProvider>(context);

    final displayName = userProvider.userName?.isNotEmpty == true
        ? userProvider.userName!
        : user?.displayName ?? user?.email?.split('@')[0] ?? 'Usuário';

    if (user == null) {
      return const Scaffold(
        body: Center(
          child: CircularProgressIndicator(color: Colors.cyanAccent),
        ),
      );
    }
    final Color accentColor = Colors.cyanAccent[400]!;
    final Color subtleTextColor = Colors.grey[500] ?? Colors.grey;

    return Scaffold(
      body: NestedScrollView(
        headerSliverBuilder: (BuildContext context, bool innerBoxIsScrolled) {
          return <Widget>[
            SliverAppBar(
              elevation: 1.0,
              backgroundColor: theme.scaffoldBackgroundColor,
              pinned: true,
              floating: true,
              forceElevated: innerBoxIsScrolled,
              expandedHeight: 150.0,
              primary: true,
              flexibleSpace: FlexibleSpaceBar(
                background: SafeArea(
                  bottom: false,
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16.0, 0, 16.0, 0),
                    child: Column(
                      mainAxisAlignment: MainAxisAlignment.start,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        SizedBox(
                          height: MediaQuery.of(context).padding.top > 0
                              ? 10
                              : 20,
                        ),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          crossAxisAlignment: CrossAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Text(
                                'B2Y Carbon Cockpit',
                                overflow: TextOverflow.ellipsis,
                                maxLines: 1,
                                style: GoogleFonts.orbitron(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 20,
                                  color: Colors.white.withAlpha(242),
                                ),
                              ),
                            ),
                            Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                IconButton(
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  visualDensity: VisualDensity.compact,
                                  icon: const Icon(
                                    Icons.public,
                                    color: Colors.cyanAccent,
                                    size: 22,
                                  ),
                                  tooltip: 'Impacto Global',
                                  onPressed: () => Navigator.of(context).push(
                                    MaterialPageRoute(
                                      builder: (ctx) =>
                                          const GlobalDashboardScreen(),
                                    ),
                                  ),
                                ),
                                if (userProvider.canAccessAdminPanel) ...[
                                  const SizedBox(width: 10),
                                  IconButton(
                                    padding: EdgeInsets.zero,
                                    constraints: const BoxConstraints(),
                                    visualDensity: VisualDensity.compact,
                                    icon: const Icon(
                                      Icons.admin_panel_settings,
                                      color: Colors.amberAccent,
                                      size: 22,
                                    ),
                                    tooltip: 'Painel Administrativo',
                                    onPressed: () => Navigator.of(context).push(
                                      MaterialPageRoute(
                                        builder: (ctx) =>
                                            const AdminHubScreen(),
                                      ),
                                    ),
                                  ),
                                ],
                                const SizedBox(width: 10),
                                IconButton(
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    Icons.info_outline_rounded,
                                    color: accentColor.withAlpha(180),
                                    size: 22,
                                  ),
                                  tooltip: 'Sobre',
                                  onPressed: _showAboutDialog,
                                ),
                                const SizedBox(width: 10),
                                IconButton(
                                  padding: EdgeInsets.zero,
                                  constraints: const BoxConstraints(),
                                  visualDensity: VisualDensity.compact,
                                  icon: Icon(
                                    Icons.power_settings_new_rounded,
                                    color: accentColor,
                                    size: 22,
                                  ),
                                  tooltip: 'Sair',
                                  onPressed: _logout,
                                ),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'Olá, $displayName!',
                          style: GoogleFonts.poppins(
                            textStyle: theme.textTheme.headlineSmall?.copyWith(
                              fontWeight: FontWeight.w500,
                              color: Colors.white.withAlpha(204),
                              fontSize:
                                  (theme.textTheme.headlineSmall?.fontSize ??
                                      24) *
                                  0.85,
                            ),
                          ),
                        ),
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),
              ),
              bottom: TabBar(
                controller: _tabController,
                indicatorColor: accentColor,
                labelColor: accentColor,
                unselectedLabelColor: Colors.grey[400],
                labelStyle: GoogleFonts.orbitron(
                  fontWeight: FontWeight.bold,
                  fontSize: 13,
                ),
                unselectedLabelStyle: GoogleFonts.orbitron(fontSize: 13),
                tabs: const [
                  Tab(text: 'MONITORAR GPS'),
                  Tab(text: 'SIMULAR VIAGEM'),
                ],
              ),
            ),
          ];
        },
        body: TabBarView(
          controller: _tabController,
          children: [
            _buildGpsTrackingTabContentWrapper(
              theme,
              subtleTextColor,
              accentColor,
            ),
            _buildTripSimulatorTabContentWrapper(
              theme,
              subtleTextColor,
              accentColor,
            ),
          ],
        ),
      ),
    );
  }
}

class _NavItem {
  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool isHighlight;

  _NavItem({
    required this.icon,
    required this.label,
    required this.onPressed,
    this.isHighlight = false,
  });
}
