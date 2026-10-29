// lib/screens/idle_session_screen.dart
//
// Fluxo de "Espera / Bombeamento" — caminhão-betoneira com motor ligado
// parado (na central de concreto carregando, ou no cliente descarregando
// via bomba). Emissão calculada por tempo, não por distância. Cálculo e
// crédito (nesse caso, sempre débito de emissão) acontecem no servidor.
//
// O ponteiro de RPM na tela é uma animação ILUSTRATIVA (baixo parado,
// alto bombeando) — não lê o motor de verdade, isso exigiria um adaptador
// OBD-II físico conectado ao caminhão, que não temos hoje.

import 'dart:async';
import 'dart:math' as math;
import 'package:cloud_functions/cloud_functions.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:flutter/material.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import 'package:permission_handler/permission_handler.dart';

class IdleSessionScreen extends StatefulWidget {
  final String vehicleId;
  final String licensePlate;
  final String vehicleDisplayName;

  const IdleSessionScreen({
    super.key,
    required this.vehicleId,
    required this.licensePlate,
    required this.vehicleDisplayName,
  });

  @override
  State<IdleSessionScreen> createState() => _IdleSessionScreenState();
}

class _IdleSessionScreenState extends State<IdleSessionScreen>
    with TickerProviderStateMixin {
  static const Color primaryColor = Color(0xFF00BFFF);
  static const Color secondaryColor = Color(0xFF00FFFF);
  static const Color errorColor = Color(0xFFFF8A80);
  static const Color idleRpmColor = Color(0xFF00E6A8);
  static const Color highRpmColor = Color(0xFFFF6B4A);

  final ImagePicker _picker = ImagePicker();
  final TextRecognizer _textRecognizer = TextRecognizer();

  String _mode = 'aguardando'; // 'aguardando' ou 'bombeando'
  bool _isSessionActive = false;
  bool _isProcessing = false;
  DateTime? _startTime;
  Timer? _ticker;
  Duration _elapsed = Duration.zero;

  String? _startImageURL;
  String? _startRecognizedPlate;
  Position? _startPosition;

  // Animação do ponteiro de RPM: um controller pra ir suavemente até o
  // alvo (parado vs. sob pressão), outro rodando continuamente pra dar
  // uma leve vibração de "motor ligado" enquanto a sessão está ativa.
  late final AnimationController _needleController;
  late Animation<double> _needleAnimation;
  late final AnimationController _jitterController;

  static const double _idleRpmFraction = 0.18;
  static const double _pumpingRpmFraction = 0.82;

  double get _targetRpmFraction =>
      _mode == 'bombeando' ? _pumpingRpmFraction : _idleRpmFraction;

  @override
  void initState() {
    super.initState();
    _needleController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 900),
    );
    _needleAnimation = Tween<double>(begin: 0.0, end: _idleRpmFraction).animate(
        CurvedAnimation(parent: _needleController, curve: Curves.easeOut));
    _needleController.forward();

    _jitterController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 260),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _textRecognizer.close();
    _needleController.dispose();
    _jitterController.dispose();
    super.dispose();
  }

  void _updateNeedleTarget() {
    final current = _needleAnimation.value;
    _needleAnimation = Tween<double>(begin: current, end: _targetRpmFraction)
        .animate(CurvedAnimation(
            parent: _needleController, curve: Curves.easeInOutCubic));
    _needleController
      ..reset()
      ..forward();
  }

  Future<XFile?> _captureCameraPhoto() async {
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text('Permissão de câmera necessária.'),
            backgroundColor: errorColor));
      }
      return null;
    }
    return _picker.pickImage(
        source: ImageSource.camera,
        imageQuality: 60,
        maxWidth: 1280,
        maxHeight: 1280);
  }

  Future<String?> _recognizePlate(XFile file) async {
    try {
      final inputImage = InputImage.fromFilePath(file.path);
      final result = await _textRecognizer.processImage(inputImage);
      final cleaned =
          result.text.replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();
      final match =
          RegExp(r'[A-Z]{3}[0-9][A-Z0-9][0-9]{2}').firstMatch(cleaned);
      return match?.group(0);
    } catch (_) {
      return null;
    }
  }

  Future<String?> _uploadPhoto(XFile file, String label) async {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return null;
    try {
      final fileName =
          '${user.uid}/${DateTime.now().millisecondsSinceEpoch}_$label.jpg';
      final ref = FirebaseStorage.instance
          .ref()
          .child('idle_session_images')
          .child(fileName);
      final bytes = await file.readAsBytes();
      final task =
          await ref.putData(bytes, SettableMetadata(contentType: 'image/jpeg'));
      return await task.ref.getDownloadURL();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Falha no upload da foto: $e'),
            backgroundColor: errorColor));
      }
      return null;
    }
  }

  Future<Position?> _getPosition() async {
    try {
      bool enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) return null;
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return null;
      }
      return await Geolocator.getCurrentPosition(
          desiredAccuracy: LocationAccuracy.medium);
    } catch (_) {
      return null;
    }
  }

  Future<void> _startSession() async {
    setState(() => _isProcessing = true);

    final photo = await _captureCameraPhoto();
    if (photo == null) {
      setState(() => _isProcessing = false);
      return;
    }

    final plate = await _recognizePlate(photo);
    final registeredPlate =
        widget.licensePlate.replaceAll(RegExp(r'[^A-Z0-9]'), '').toUpperCase();
    if (plate == null || plate != registeredPlate) {
      setState(() => _isProcessing = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'A placa fotografada (${plate ?? "não identificada"}) não corresponde à do veículo ($registeredPlate).'),
            backgroundColor: errorColor));
      }
      return;
    }

    final url = await _uploadPhoto(photo, 'start');
    final position = await _getPosition();

    setState(() {
      _startImageURL = url;
      _startRecognizedPlate = plate;
      _startPosition = position;
      _startTime = DateTime.now();
      _isSessionActive = true;
      _isProcessing = false;
      _elapsed = Duration.zero;
    });

    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (_startTime != null && mounted) {
        setState(() => _elapsed = DateTime.now().difference(_startTime!));
      }
    });
  }

  Future<void> _endSession() async {
    setState(() => _isProcessing = true);
    _ticker?.cancel();

    final photo = await _captureCameraPhoto();
    if (photo == null) {
      setState(() => _isProcessing = false);
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (_startTime != null && mounted) {
          setState(() => _elapsed = DateTime.now().difference(_startTime!));
        }
      });
      return;
    }

    final endUrl = await _uploadPhoto(photo, 'end');
    final endTime = DateTime.now();

    try {
      final callable =
          FirebaseFunctions.instanceFor(region: 'southamerica-east1')
              .httpsCallable('finalizeIdleSession');
      final response = await callable.call<Map<String, dynamic>>({
        'vehicleId': widget.vehicleId,
        'mode': _mode,
        'startTime': _startTime!.toUtc().toIso8601String(),
        'endTime': endTime.toUtc().toIso8601String(),
        'location': _startPosition != null
            ? {
                'lat': _startPosition!.latitude,
                'lng': _startPosition!.longitude
              }
            : null,
        'startImageURL': _startImageURL,
        'endImageURL': endUrl,
        'recognizedPlateText': _startRecognizedPlate,
      });

      final data = response.data;
      final co2 = (data['co2EmittedKg'] as num?)?.toDouble() ?? 0.0;
      final hours = (data['hoursElapsed'] as num?)?.toDouble() ?? 0.0;

      if (mounted) {
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: Colors.grey[900],
            title: Text('Sessão Registrada',
                style: GoogleFonts.orbitron(color: primaryColor)),
            content: Text(
              'Tempo: ${hours.toStringAsFixed(2)}h\nCO2 emitido: ${co2.toStringAsFixed(2)} kg\n\n(estimativa — consumo em marcha lenta)',
              style: const TextStyle(color: Colors.white70),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child:
                    const Text('OK', style: TextStyle(color: secondaryColor)),
              ),
            ],
          ),
        );
        if (mounted) Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao finalizar sessão: $e'),
            backgroundColor: errorColor));
      }
    } finally {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _isSessionActive = false;
          _startTime = null;
        });
      }
    }
  }

  String _formatDuration(Duration d) {
    final h = d.inHours.toString().padLeft(2, '0');
    final m = (d.inMinutes % 60).toString().padLeft(2, '0');
    final s = (d.inSeconds % 60).toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  Widget _buildRpmGauge() {
    final rpmColor = _mode == 'bombeando' ? highRpmColor : idleRpmColor;
    final approxRpm = _mode == 'bombeando' ? 2200 : 750;

    return Column(
      children: [
        AnimatedBuilder(
          animation: Listenable.merge([_needleAnimation, _jitterController]),
          builder: (context, child) {
            double jitter = 0;
            if (_isSessionActive) {
              final jitterAmplitude = _mode == 'bombeando' ? 0.025 : 0.008;
              jitter = math.sin(_jitterController.value * math.pi * 2) *
                  jitterAmplitude;
            }
            final fraction = (_needleAnimation.value + jitter).clamp(0.0, 1.0);
            return CustomPaint(
              size: const Size(240, 150),
              painter:
                  _RpmGaugePainter(fraction: fraction, needleColor: rpmColor),
            );
          },
        ),
        const SizedBox(height: 6),
        Text(
          '~$approxRpm RPM',
          style: GoogleFonts.orbitron(
              color: rpmColor, fontSize: 20, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 2),
        const Text(
          'Indicador visual — não é leitura real do motor',
          style: TextStyle(color: Colors.white38, fontSize: 10.5),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Espera / Bombeamento',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF1A1A1A),
        elevation: 0,
      ),
      body: Padding(
        padding: const EdgeInsets.all(20.0),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.vehicleDisplayName,
                style: GoogleFonts.rajdhani(color: Colors.white, fontSize: 18)),
            Text('Placa: ${widget.licensePlate}',
                style: const TextStyle(color: Colors.white54, fontSize: 13)),
            const SizedBox(height: 12),
            if (!_isSessionActive) ...[
              Text('Tipo de parada',
                  style: GoogleFonts.rajdhani(
                      color: Colors.white70, fontSize: 14)),
              const SizedBox(height: 8),
              SegmentedButton<String>(
                segments: const [
                  ButtonSegment(
                      value: 'aguardando',
                      label: Text('Aguardando'),
                      icon: Icon(Icons.hourglass_empty)),
                  ButtonSegment(
                      value: 'bombeando',
                      label: Text('Bombeando'),
                      icon: Icon(Icons.water_drop_outlined)),
                ],
                selected: {_mode},
                onSelectionChanged: (s) {
                  setState(() => _mode = s.first);
                  _updateNeedleTarget();
                },
                style: SegmentedButton.styleFrom(
                  backgroundColor: Colors.grey[850],
                  foregroundColor: Colors.white70,
                  selectedBackgroundColor: primaryColor,
                  selectedForegroundColor: Colors.black,
                ),
              ),
            ] else ...[
              Center(
                child: Text(
                  _mode == 'aguardando' ? 'AGUARDANDO' : 'BOMBEANDO',
                  style: GoogleFonts.orbitron(
                      color: secondaryColor,
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 2),
                ),
              ),
            ],
            const SizedBox(height: 8),
            Expanded(
              child: Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    _buildRpmGauge(),
                    if (_isSessionActive) ...[
                      const SizedBox(height: 20),
                      Text(
                        _formatDuration(_elapsed),
                        style: GoogleFonts.orbitron(
                            color: Colors.white,
                            fontSize: 44,
                            fontWeight: FontWeight.bold),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            _isProcessing
                ? const Center(
                    child: CircularProgressIndicator(color: primaryColor))
                : ElevatedButton.icon(
                    onPressed: _isSessionActive ? _endSession : _startSession,
                    icon: Icon(_isSessionActive
                        ? Icons.stop_circle_outlined
                        : Icons.camera_alt_outlined),
                    label: Text(_isSessionActive
                        ? 'Fotografar e Encerrar'
                        : 'Fotografar Placa e Iniciar'),
                    style: ElevatedButton.styleFrom(
                      backgroundColor:
                          _isSessionActive ? Colors.redAccent : primaryColor,
                      foregroundColor:
                          _isSessionActive ? Colors.white : Colors.black,
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
          ],
        ),
      ),
    );
  }
}

class _RpmGaugePainter extends CustomPainter {
  final double fraction; // 0.0 a 1.0
  final Color needleColor;

  _RpmGaugePainter({required this.fraction, required this.needleColor});

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height * 0.92);
    final radius = size.width * 0.42;
    const startAngle = math.pi; // 180°, aponta pra esquerda
    const sweepAngle = math.pi; // varre até 0°, aponta pra direita

    final backgroundPaint = Paint()
      ..color = Colors.grey[800]!
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(Rect.fromCircle(center: center, radius: radius), startAngle,
        sweepAngle, false, backgroundPaint);

    final zones = [
      (0.0, 0.45, const Color(0xFF00E6A8)),
      (0.45, 0.75, const Color(0xFFFAC775)),
      (0.75, 1.0, const Color(0xFFE24B4A)),
    ];
    for (final zone in zones) {
      final zonePaint = Paint()
        ..color = zone.$3.withValues(alpha: 0.55)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 6;
      canvas.drawArc(
        Rect.fromCircle(center: center, radius: radius),
        startAngle + sweepAngle * zone.$1,
        sweepAngle * (zone.$2 - zone.$1),
        false,
        zonePaint,
      );
    }

    final needleAngle = startAngle + sweepAngle * fraction;
    final needleEnd = Offset(
      center.dx + radius * 0.88 * math.cos(needleAngle),
      center.dy + radius * 0.88 * math.sin(needleAngle),
    );
    final needlePaint = Paint()
      ..color = needleColor
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    canvas.drawLine(center, needleEnd, needlePaint);

    final hubPaint = Paint()..color = needleColor;
    canvas.drawCircle(center, 7, hubPaint);
    canvas.drawCircle(
        center,
        7,
        Paint()
          ..color = Colors.black
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5);
  }

  @override
  bool shouldRepaint(covariant _RpmGaugePainter oldDelegate) =>
      oldDelegate.fraction != fraction ||
      oldDelegate.needleColor != needleColor;
}
