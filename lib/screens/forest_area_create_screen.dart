// lib/screens/forest_area_create_screen.dart
//
// Cadastro de área: toca direto no mapa para desenhar os pontos que
// formam a área (mais natural e funciona igual em qualquer dispositivo).
// O botão "Usar Minha Localização" continua disponível como atalho pra
// quem está fisicamente no local e quer marcar a posição real do GPS.
// Área e CO2 potencial são calculados no servidor a partir dos pontos.
//
// A escritura/documento de posse é anexada como VERIFICAÇÃO HUMANA — o
// polígono desenhado continua sendo o dado oficial da área; o documento
// só é revisado manualmente no Admin, não confirma nada sozinho.

import 'package:carbon/models/biome_carbon_factors.dart';
import 'package:carbon/services/forest_area_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:geolocator/geolocator.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:latlong2/latlong.dart' as ll;

class ForestAreaCreateScreen extends StatefulWidget {
  const ForestAreaCreateScreen({super.key});

  @override
  State<ForestAreaCreateScreen> createState() => _ForestAreaCreateScreenState();
}

class _ForestAreaCreateScreenState extends State<ForestAreaCreateScreen> {
  static const Color primaryColor = Color(0xFF00BFFF);
  static const Color secondaryColor = Color(0xFF00FFFF);
  static final Color errorColor = Colors.redAccent[100]!;

  final MapController _mapController = MapController();
  final TextEditingController _nameController = TextEditingController();
  final TextEditingController _carController = TextEditingController();

  final List<ll.LatLng> _points = [];
  Bioma? _selectedBioma;
  bool _isLocating = false;
  bool _isSaving = false;
  ll.LatLng? _currentPosition;
  XFile? _documentFile;

  @override
  void initState() {
    super.initState();
    _centerOnCurrentLocation();
  }

  @override
  void dispose() {
    _nameController.dispose();
    _carController.dispose();
    super.dispose();
  }

  Future<void> _centerOnCurrentLocation() async {
    setState(() => _isLocating = true);
    try {
      bool enabled = await Geolocator.isLocationServiceEnabled();
      if (!enabled) return;
      LocationPermission permission = await Geolocator.checkPermission();
      if (permission == LocationPermission.denied) {
        permission = await Geolocator.requestPermission();
      }
      if (permission == LocationPermission.denied ||
          permission == LocationPermission.deniedForever) {
        return;
      }
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.best,
        timeLimit: const Duration(seconds: 10),
      );
      final latLng = ll.LatLng(position.latitude, position.longitude);
      if (mounted) {
        setState(() => _currentPosition = latLng);
        _mapController.move(latLng, 17);
      }
    } catch (e) {
      debugPrint('Erro ao obter localização: $e');
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  /// Adiciona um ponto (seja de toque no mapa ou de GPS), com checagem de
  /// duplicidade pra evitar pontos empilhados no mesmo lugar (o que geraria
  /// área zero no servidor).
  void _addPoint(ll.LatLng latLng) {
    if (_points.isNotEmpty) {
      final lastPoint = _points.last;
      final distanceMeters = Geolocator.distanceBetween(lastPoint.latitude,
          lastPoint.longitude, latLng.latitude, latLng.longitude);
      if (distanceMeters < 1) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
            content: Text(
                'Esse ponto está muito perto do anterior — toca num lugar diferente do mapa.'),
            backgroundColor: Colors.orangeAccent));
        return;
      }
    }
    setState(() => _points.add(latLng));
  }

  Future<void> _addPointAtCurrentLocation() async {
    setState(() => _isLocating = true);
    try {
      final position = await Geolocator.getCurrentPosition(
        desiredAccuracy: LocationAccuracy.best,
        timeLimit: const Duration(seconds: 10),
      );
      final latLng = ll.LatLng(position.latitude, position.longitude);
      setState(() => _currentPosition = latLng);
      _addPoint(latLng);
      _mapController.move(latLng, _mapController.camera.zoom);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(
                'Não foi possível pegar sua localização (tempo esgotado ou sem GPS): $e'),
            backgroundColor: errorColor));
      }
    } finally {
      if (mounted) setState(() => _isLocating = false);
    }
  }

  void _removeLastPoint() {
    if (_points.isNotEmpty) {
      setState(() => _points.removeLast());
    }
  }

  Future<void> _pickDocument() async {
    final picker = ImagePicker();
    final file =
        await picker.pickImage(source: ImageSource.gallery, imageQuality: 70);
    if (file != null) setState(() => _documentFile = file);
  }

  Future<void> _submit() async {
    if (_nameController.text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Dê um nome pra essa área.'),
          backgroundColor: Colors.orangeAccent));
      return;
    }
    if (_selectedBioma == null) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Selecione o bioma.'),
          backgroundColor: Colors.orangeAccent));
      return;
    }
    if (_points.length < 3) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('Marque pelo menos 3 pontos pra formar a área.'),
          backgroundColor: Colors.orangeAccent));
      return;
    }

    setState(() => _isSaving = true);
    try {
      final result = await ForestAreaService().createForestArea(
        name: _nameController.text.trim(),
        biome: _selectedBioma!.name,
        points: _points
            .map((p) => {'lat': p.latitude, 'lng': p.longitude})
            .toList(),
        carNumber: _carController.text.trim(),
      );

      // Escritura é opcional — se o usuário anexou, sobe e vincula à área
      // recém-criada. Se essa parte falhar, a área já está registrada de
      // qualquer forma (não perde o cadastro por causa do documento).
      if (_documentFile != null) {
        try {
          await ForestAreaService().uploadAreaDocument(
            createResult: result,
            documentFile: _documentFile!,
          );
        } catch (e) {
          debugPrint('Área criada, mas falha ao anexar documento: $e');
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
                content: Text(
                    'Área registrada, mas o documento não foi anexado: $e. Tente anexar depois pela lista de áreas.'),
                backgroundColor: Colors.orangeAccent));
          }
        }
      }

      final hectares = (result['areaHectares'] as num?)?.toDouble() ?? 0;
      final co2 = (result['co2EquivalentTons'] as num?)?.toDouble() ?? 0;

      if (mounted) {
        await showDialog(
          context: context,
          builder: (ctx) => AlertDialog(
            backgroundColor: Colors.grey[900],
            title: Text('Área Registrada',
                style: GoogleFonts.orbitron(color: primaryColor)),
            content: Text(
              'Área: ${hectares.toStringAsFixed(2)} hectares\nCO2 protegido (estimativa): ${co2.toStringAsFixed(1)} toneladas\n\nA verificação por satélite já pode ser rodada a partir de agora.',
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
        if (mounted) Navigator.of(context).pop(true);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text('Erro ao registrar área: $e'),
            backgroundColor: errorColor));
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.grey[900],
      appBar: AppBar(
        title: Text('Nova Área de Mata',
            style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
        backgroundColor: const Color(0xFF1A1A1A),
        elevation: 0,
      ),
      body: Column(
        children: [
          Expanded(
            flex: 3,
            child: Stack(
              children: [
                FlutterMap(
                  mapController: _mapController,
                  options: MapOptions(
                    initialCenter:
                        _currentPosition ?? const ll.LatLng(-1.45, -48.48),
                    initialZoom: 15,
                    onTap: (tapPosition, point) => _addPoint(point),
                  ),
                  children: [
                    TileLayer(
                      urlTemplate:
                          'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                      userAgentPackageName: 'com.b2ygroup.carbonmain',
                    ),
                    if (_points.length >= 3)
                      PolygonLayer(polygons: [
                        Polygon(
                          points: _points,
                          color: Colors.greenAccent.withValues(alpha: 0.25),
                          borderColor: Colors.greenAccent,
                          borderStrokeWidth: 2,
                        ),
                      ]),
                    if (_points.length >= 2)
                      PolylineLayer(polylines: [
                        Polyline(
                            points: _points,
                            color: Colors.greenAccent,
                            strokeWidth: 2),
                      ]),
                    MarkerLayer(
                      markers: [
                        for (int i = 0; i < _points.length; i++)
                          Marker(
                            point: _points[i],
                            width: 30,
                            height: 30,
                            child: Container(
                              decoration: BoxDecoration(
                                shape: BoxShape.circle,
                                color: Colors.greenAccent,
                                border:
                                    Border.all(color: Colors.black, width: 1.5),
                              ),
                              child: Center(
                                child: Text('${i + 1}',
                                    style: const TextStyle(
                                        color: Colors.black,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12)),
                              ),
                            ),
                          ),
                        if (_currentPosition != null)
                          Marker(
                            point: _currentPosition!,
                            width: 20,
                            height: 20,
                            child: const Icon(Icons.my_location,
                                color: Colors.cyanAccent, size: 20),
                          ),
                      ],
                    ),
                  ],
                ),
                Positioned(
                  top: 12,
                  left: 12,
                  right: 12,
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                    decoration: BoxDecoration(
                      color: Colors.black.withValues(alpha: 0.65),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Text(
                      'Toque no mapa para marcar cada canto da área.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: Colors.white, fontSize: 12.5),
                    ),
                  ),
                ),
                Positioned(
                  bottom: 12,
                  right: 12,
                  child: Column(
                    children: [
                      FloatingActionButton.small(
                        heroTag: 'removeLast',
                        backgroundColor: Colors.redAccent,
                        onPressed: _points.isEmpty ? null : _removeLastPoint,
                        child: const Icon(Icons.undo),
                      ),
                      const SizedBox(height: 8),
                      FloatingActionButton(
                        heroTag: 'useMyLocation',
                        backgroundColor: Colors.grey[850],
                        foregroundColor: primaryColor,
                        onPressed:
                            _isLocating ? null : _addPointAtCurrentLocation,
                        tooltip: 'Marcar minha localização atual',
                        child: _isLocating
                            ? const SizedBox(
                                width: 18,
                                height: 18,
                                child:
                                    CircularProgressIndicator(strokeWidth: 2))
                            : const Icon(Icons.my_location),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          Expanded(
            flex: 2,
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text('${_points.length} ponto(s) marcado(s) — mínimo 3',
                      style:
                          const TextStyle(color: Colors.white54, fontSize: 12)),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _nameController,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Nome da área',
                      labelStyle: const TextStyle(color: Colors.white70),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.05),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  DropdownButtonFormField<Bioma>(
                    initialValue: _selectedBioma,
                    dropdownColor: Colors.grey[850],
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Bioma',
                      labelStyle: const TextStyle(color: Colors.white70),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.05),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                    items: Bioma.values
                        .map((b) => DropdownMenuItem(
                            value: b, child: Text(b.displayName)))
                        .toList(),
                    onChanged: (v) => setState(() => _selectedBioma = v),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _carController,
                    style: const TextStyle(color: Colors.white),
                    decoration: InputDecoration(
                      labelText: 'Número do CAR (Cadastro Ambiental Rural)',
                      labelStyle: const TextStyle(color: Colors.white70),
                      helperText:
                          'Opcional, mas fortalece muito a verificação — consulte em car.gov.br',
                      helperStyle:
                          const TextStyle(color: Colors.white38, fontSize: 11),
                      filled: true,
                      fillColor: Colors.white.withValues(alpha: 0.05),
                      border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(12)),
                    ),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    onPressed: _pickDocument,
                    icon: Icon(Icons.description_outlined,
                        color: _documentFile == null
                            ? Colors.white54
                            : Colors.greenAccent),
                    label: Text(
                        _documentFile == null
                            ? 'Anexar escritura (opcional)'
                            : 'Escritura anexada ✓',
                        style: TextStyle(
                            color: _documentFile == null
                                ? Colors.white54
                                : Colors.greenAccent)),
                    style: OutlinedButton.styleFrom(
                        side: BorderSide(
                            color: _documentFile == null
                                ? Colors.white24
                                : Colors.greenAccent),
                        padding: const EdgeInsets.symmetric(vertical: 12)),
                  ),
                  const SizedBox(height: 16),
                  _isSaving
                      ? const Center(
                          child: CircularProgressIndicator(color: primaryColor))
                      : ElevatedButton(
                          onPressed: _submit,
                          style: ElevatedButton.styleFrom(
                            backgroundColor: primaryColor,
                            foregroundColor: Colors.black,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(12)),
                          ),
                          child: const Text('Registrar Área'),
                        ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
