// lib/providers/trip_provider.dart

import 'dart:async';
import 'package:carbon/models/vehicle_type_enum.dart';
import 'package:carbon/services/gamification_service.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:latlong2/latlong.dart';

// Modelo de dados para informações de um veículo selecionado para uma viagem.
class SelectedVehicleInfo {
  final String vehicleId;
  final VehicleType? vehicleType;
  final String displayName;
  final String? licensePlate;
  final String? category;

  SelectedVehicleInfo({
    required this.vehicleId,
    required this.vehicleType,
    required this.displayName,
    this.licensePlate,
    this.category,
  });
}

// Resultado da finalização de uma viagem real (GPS + Cloud Function).
// Nome diferente de TripCalculationResult (essa é a classe usada pela
// tela de Simulação, em carbon_service.dart) de propósito, pra evitar
// colisão de import ambíguo em arquivos que usam as duas.
class TripFinalizationResult {
  final double co2EmittedKg;
  final double co2SavedKg;
  final double creditsEarned;
  final bool isEmission;

  TripFinalizationResult({
    this.co2EmittedKg = 0.0,
    this.co2SavedKg = 0.0,
    this.creditsEarned = 0.0,
    this.isEmission = false,
  });
}

class TripProvider with ChangeNotifier {
  final GamificationService _gamificationService = GamificationService();
  final User? _currentUser = FirebaseAuth.instance.currentUser;

  // Estado da UI e Processamento
  bool _isLoadingGpsSave = false;
  bool _isProcessingStartImages = false;
  bool _isProcessingEndImage = false;
  String _loadingMessage = '';

  // Estado do rastreamento
  bool _isTracking = false;
  double _currentDistanceKm = 0.0;
  DateTime? _tripStartTime;

  // Resiliência de sinal — quando o stream de GPS erra (permissão
  // revogada, serviço desligado, instabilidade momentânea), a viagem
  // continua "ativa" pra não perder o progresso: paramos de somar
  // distância até o sinal voltar, e tentamos reconectar sozinhos a cada
  // poucos segundos, sem exigir que o usuário reinicie nada.
  bool _gpsSignalLost = false;
  Timer? _gpsRecoveryTimer;

  // Dados do Veículo
  SelectedVehicleInfo? _selectedVehicle;

  // Dados de Imagens e OCR
  String? _plateImageURL;
  String? _odometerStartImageURL;
  String? _odometerEndImageURL;
  String? _recognizedPlateText;
  String? _recognizedOdometerStartText;
  String? _recognizedOdometerEndText;

  // Stream de Posição
  StreamSubscription<Position>? _positionStreamSubscription;
  Position? _lastPosition;
  double _accumulatedDistanceMeters = 0.0;

  // Trajeto da viagem — mesmo stream de GPS que já calculava a distância,
  // agora também guarda cada ponto pra desenhar no mapa ao vivo e no
  // resumo de fechamento. Não é uma segunda fonte de GPS, é o mesmo dado
  // que já existia, só não descartado.
  final List<LatLng> _routePoints = [];

  // Getters Públicos para a UI
  bool get isLoadingGpsSave => _isLoadingGpsSave;
  bool get isProcessingStartImages => _isProcessingStartImages;
  bool get isProcessingEndImage => _isProcessingEndImage;
  bool get isTracking => _isTracking;
  bool get gpsSignalLost => _gpsSignalLost;
  double get currentDistanceKm => _currentDistanceKm;
  SelectedVehicleInfo? get selectedVehicle => _selectedVehicle;
  String get loadingMessage => _loadingMessage;
  List<LatLng> get routePoints => List.unmodifiable(_routePoints);
  LatLng? get currentPosition => _lastPosition != null
      ? LatLng(_lastPosition!.latitude, _lastPosition!.longitude)
      : null;

  /// Limpa e reseta completamente o estado da viagem.
  void resetTripState() {
    _isLoadingGpsSave = false;
    _isProcessingStartImages = false;
    _isProcessingEndImage = false;
    _loadingMessage = '';

    _isTracking = false;
    _currentDistanceKm = 0.0;
    _tripStartTime = null;

    _gpsSignalLost = false;
    _gpsRecoveryTimer?.cancel();
    _gpsRecoveryTimer = null;

    _selectedVehicle = null;

    _plateImageURL = null;
    _odometerStartImageURL = null;
    _odometerEndImageURL = null;
    _recognizedPlateText = null;
    _recognizedOdometerStartText = null;
    _recognizedOdometerEndText = null;

    _positionStreamSubscription?.cancel();
    _positionStreamSubscription = null;
    _lastPosition = null;
    _accumulatedDistanceMeters = 0.0;
    _routePoints.clear();

    notifyListeners();
  }

  /// Define o veículo a ser usado na próxima viagem.
  void selectVehicleForTrip(SelectedVehicleInfo? vehicleInfo) {
    if (_isTracking) return;

    if (_selectedVehicle?.vehicleId == vehicleInfo?.vehicleId) {
      _selectedVehicle = null;
    } else {
      _selectedVehicle = vehicleInfo;
    }
    notifyListeners();
  }

  /// Define os dados de imagens e OCR após a captura na UI.
  void setStartImagesData({
    required String? plateImageURL,
    required String? ocrPlateResult,
    required String? odometerStartImageURL,
    required String? ocrOdometerResult,
  }) {
    _plateImageURL = plateImageURL;
    _recognizedPlateText = ocrPlateResult;
    _odometerStartImageURL = odometerStartImageURL;
    _recognizedOdometerStartText = ocrOdometerResult;
    notifyListeners();
  }

  void _startPositionStream() {
    const LocationSettings locSettings = LocationSettings(
      accuracy: LocationAccuracy.high,
      distanceFilter: 10,
    );
    _positionStreamSubscription =
        Geolocator.getPositionStream(locationSettings: locSettings).listen(
          (Position position) {
            if (!_isTracking) return;

            if (_gpsSignalLost) {
              // Sinal voltou. Não somamos a distância "pulada" durante a
              // interrupção — só retomamos a contagem a partir daqui, pra
              // não inflar o total com uma linha reta que pode não ser o
              // trajeto real percorrido enquanto o sinal esteve fora.
              _gpsSignalLost = false;
              _gpsRecoveryTimer?.cancel();
              _gpsRecoveryTimer = null;
            }

            if (_lastPosition != null) {
              double delta = Geolocator.distanceBetween(
                _lastPosition!.latitude,
                _lastPosition!.longitude,
                position.latitude,
                position.longitude,
              );
              if (delta > 1.0) {
                _accumulatedDistanceMeters += delta;
                _currentDistanceKm = _accumulatedDistanceMeters / 1000.0;
              }
            }
            _lastPosition = position;
            _routePoints.add(LatLng(position.latitude, position.longitude));
            notifyListeners();
          },
          onError: (error) {
            debugPrint("Erro no stream de GPS do Provider: $error");
            if (!_isTracking) return;
            _gpsSignalLost = true;
            notifyListeners();
            _scheduleGpsRecovery();
          },
        );
  }

  /// Tenta reconectar o GPS sozinho, a cada 5 segundos, sem exigir nada
  /// do usuário — assim que permissão e serviço de localização voltarem a
  /// ficar OK, reinicia o stream de posição de onde parou.
  void _scheduleGpsRecovery() {
    _gpsRecoveryTimer?.cancel();
    _gpsRecoveryTimer = Timer.periodic(const Duration(seconds: 5), (
      timer,
    ) async {
      if (!_isTracking) {
        timer.cancel();
        return;
      }
      try {
        final serviceEnabled = await Geolocator.isLocationServiceEnabled();
        final permission = await Geolocator.checkPermission();
        final permissionOk =
            permission == LocationPermission.always ||
            permission == LocationPermission.whileInUse;

        if (serviceEnabled && permissionOk) {
          timer.cancel();
          _gpsRecoveryTimer = null;
          await _positionStreamSubscription?.cancel();
          _startPositionStream();
        }
      } catch (e) {
        debugPrint("Erro ao tentar recuperar sinal de GPS: $e");
      }
    });
  }

  /// Inicia o processo de monitoramento da viagem.
  Future<void> startTracking({
    required Future<Map<String, dynamic>?> captureStartImages,
  }) async {
    if (_currentUser == null) throw Exception('Usuário não autenticado.');
    if (_selectedVehicle == null) {
      throw Exception('Nenhum veículo selecionado.');
    }

    setProcessingStartImages(true);
    final imageResults = await captureStartImages;
    setProcessingStartImages(false);

    if (imageResults == null) {
      throw Exception('Captura de imagens iniciais falhou ou foi cancelada.');
    }

    if (_plateImageURL == null || _odometerStartImageURL == null) {
      throw Exception(
        'URLs das imagens iniciais não foram definidas corretamente.',
      );
    }

    final String registeredPlate =
        _selectedVehicle?.licensePlate
            ?.replaceAll(RegExp(r'[^A-Z0-9]'), '')
            .toUpperCase() ??
        '';
    final String ocrPlate =
        _recognizedPlateText
            ?.replaceAll(RegExp(r'[^A-Z0-9]'), '')
            .toUpperCase() ??
        '';

    if (registeredPlate.isEmpty) {
      throw Exception('Erro: Veículo selecionado não possui placa cadastrada.');
    }
    if (ocrPlate != registeredPlate) {
      throw Exception(
        'Atenção: A placa fotografada ($ocrPlate) não corresponde à do veículo selecionado ($registeredPlate).',
      );
    }

    _isTracking = true;
    _gpsSignalLost = false;
    _accumulatedDistanceMeters = 0.0;
    _currentDistanceKm = 0.0;
    _lastPosition = null;
    _routePoints.clear();
    _tripStartTime = DateTime.now();
    notifyListeners();

    _startPositionStream();
  }

  /// Para o monitoramento e finaliza a viagem — o cálculo de CO2 e o
  /// crédito de coin acontecem no servidor (Cloud Function finalizeTrip).
  /// O app só envia as evidências (distância medida por GPS, fotos, texto
  /// do OCR); o valor de crédito nunca é confiado vindo do celular.
  Future<Map<String, dynamic>?> stopAndSaveTracking({
    required BuildContext context,
    required String origin,
    required String destination,
    required String endCity,
    required Future<Map<String, String?>?> captureEndImage,
  }) async {
    if (!_isTracking ||
        _currentUser == null ||
        _selectedVehicle == null ||
        _tripStartTime == null) {
      throw Exception('Condições inválidas para parar a viagem.');
    }

    // Desliga o GPS ANTES de abrir a câmera pra essa última foto — nesse
    // ponto a viagem já está terminando, não precisamos de posição nova,
    // e câmera nativa + stream de localização ativo ao mesmo tempo é uma
    // combinação que pode gerar instabilidade em aparelho físico.
    _gpsRecoveryTimer?.cancel();
    _gpsRecoveryTimer = null;
    await _positionStreamSubscription?.cancel();
    _positionStreamSubscription = null;

    _setLoading(true, "Processando foto final...");

    final endImageResults = await captureEndImage;
    if (endImageResults != null) {
      _odometerEndImageURL = endImageResults['odometerEndImageURL'];
      _recognizedOdometerEndText = endImageResults['odometerEndText'];
    }

    _setLoading(true, "Salvando viagem...");

    try {
      final DateTime tripEndTime = DateTime.now();
      final double finalDistanceKm = _accumulatedDistanceMeters / 1000.0;

      if (finalDistanceKm <= 0.01) {
        throw Exception('Distância muito curta para ser registrada.');
      }

      final String effectiveDestination = endCity != 'Local Desconhecido'
          ? endCity
          : (destination.trim().isNotEmpty
                ? destination.trim()
                : 'Destino desconhecido');

      final callable = FirebaseFunctions.instanceFor(
        region: 'southamerica-east1',
      ).httpsCallable('finalizeTrip');
      final response = await callable.call<Map<String, dynamic>>({
        'vehicleId': _selectedVehicle!.vehicleId,
        'distanceKm': finalDistanceKm,
        'startTime': _tripStartTime!.toIso8601String(),
        'endTime': tripEndTime.toIso8601String(),
        'origin': origin.trim().isNotEmpty
            ? origin.trim()
            : 'Origem desconhecida',
        'destination': effectiveDestination,
        'plateImageURL': _plateImageURL,
        'odometerStartImageURL': _odometerStartImageURL,
        'odometerEndImageURL': _odometerEndImageURL,
        'recognizedPlateText': _recognizedPlateText,
        'recognizedOdometerStartText': _recognizedOdometerStartText,
        'recognizedOdometerEndText': _recognizedOdometerEndText,
      });

      final data = response.data;
      final results = TripFinalizationResult(
        co2EmittedKg: (data['co2EmittedKg'] as num?)?.toDouble() ?? 0.0,
        co2SavedKg: (data['co2SavedKg'] as num?)?.toDouble() ?? 0.0,
        creditsEarned: (data['creditsEarned'] as num?)?.toDouble() ?? 0.0,
        isEmission: (data['isEmission'] as bool?) ?? true,
      );

      if (!context.mounted) {
        return {'tripResult': results, 'tripId': data['tripId']};
      }

      final newBadges = await _gamificationService.checkAndAwardBadges(
        _currentUser.uid,
      );
      for (var badgeName in newBadges) {
        if (!context.mounted) break;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('🏆 Emblema Desbloqueado: $badgeName!'),
            backgroundColor: Colors.amber[800],
          ),
        );
        await Future.delayed(const Duration(milliseconds: 500));
      }

      return {'tripResult': results, 'tripId': data['tripId']};
    } catch (e) {
      _setLoading(false, '');
      rethrow;
    } finally {
      _setLoading(false, '');
    }
  }

  /// Define o estado de processamento das imagens iniciais.
  void setProcessingStartImages(bool value) {
    _isProcessingStartImages = value;
    _loadingMessage = value ? "Processando fotos e OCR..." : "";
    notifyListeners();
  }

  /// Define o estado de processamento da imagem final.
  void setProcessingEndImage(bool value) {
    _isProcessingEndImage = value;
    _loadingMessage = value ? "Processando foto e OCR..." : "";
    notifyListeners();
  }

  /// Define o estado de carregamento principal (salvando viagem).
  void _setLoading(bool value, String message) {
    _isLoadingGpsSave = value;
    _loadingMessage = message;
    notifyListeners();
  }

  @override
  void dispose() {
    _gpsRecoveryTimer?.cancel();
    _positionStreamSubscription?.cancel();
    super.dispose();
  }
}
