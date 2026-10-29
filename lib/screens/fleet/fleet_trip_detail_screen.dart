// lib/screens/fleet/fleet_trip_detail_screen.dart
//
// Detalhe de uma viagem para o gestor: motorista, veículo, horários, rota no
// mapa, distância do GPS x hodômetro, emissão e as fotos de evidência
// (placa, hodômetro inicial e final).
import 'package:carbon/screens/fleet/fleet_format.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:latlong2/latlong.dart';

class FleetTripDetailScreen extends StatefulWidget {
  final Map<String, dynamic> trip;
  const FleetTripDetailScreen({super.key, required this.trip});

  @override
  State<FleetTripDetailScreen> createState() => _FleetTripDetailScreenState();
}

class _FleetTripDetailScreenState extends State<FleetTripDetailScreen> {
  List<LatLng> _route = const <LatLng>[];
  bool _routeLoading = true;
  bool _busy = false;

  Map<String, dynamic> get t => widget.trip;

  String get _status => t['approvalStatus']?.toString() ?? 'approved';

  String _norm(String? v) =>
      (v ?? '').replaceAll(RegExp(r'[^A-Za-z0-9]'), '').toUpperCase();

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? Colors.redAccent : Colors.green,
    ));
  }

  // Pede o motivo da recusa (obrigatório): o motorista vê esse texto.
  Future<String?> _askRejectReason() {
    final controller = TextEditingController();
    const quick = [
      'Placa não confere',
      'Hodômetro ilegível ou diferente do GPS',
      'Foto ausente ou escura',
      'Trajeto fora do combinado',
    ];
    return showDialog<String>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          backgroundColor: Colors.grey[900],
          title: const Text('Recusar viagem',
              style: TextStyle(color: Colors.white)),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                    'Diga ao motorista o motivo. A viagem não entra nos indicadores nem gera crédito.',
                    style: TextStyle(color: Colors.white70, fontSize: 13)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final q in quick)
                      ActionChip(
                        label: Text(q, style: const TextStyle(fontSize: 12)),
                        onPressed: () =>
                            setLocal(() => controller.text = q),
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                TextField(
                  controller: controller,
                  maxLength: 300,
                  maxLines: 3,
                  style: const TextStyle(color: Colors.white),
                  decoration: const InputDecoration(
                    hintText: 'Motivo da recusa',
                    hintStyle: TextStyle(color: Colors.white38),
                  ),
                  onChanged: (_) => setLocal(() {}),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(),
                child: const Text('Voltar')),
            TextButton(
              onPressed: controller.text.trim().length < 3
                  ? null
                  : () => Navigator.of(ctx).pop(controller.text.trim()),
              child: const Text('Recusar',
                  style: TextStyle(color: Colors.redAccent)),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _review(String decision) async {
    if (_busy) return;
    String note = '';
    if (decision == 'reject') {
      final reason = await _askRejectReason();
      if (reason == null) return;
      note = reason;
    } else if (t['needsAttention'] == true || t['flagged'] == true) {
      final go = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          backgroundColor: Colors.grey[900],
          title: const Text('Aprovar mesmo com alerta?',
              style: TextStyle(color: Colors.white)),
          content: Text(
            '${t['flagReason'] ?? 'Falta evidência (foto) nesta viagem.'}\n\nAo aprovar, a viagem passa a valer nos indicadores da empresa e não pode ser desfeita.',
            style: const TextStyle(color: Colors.white70, height: 1.35),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text('Voltar')),
            ElevatedButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                style: ElevatedButton.styleFrom(backgroundColor: Colors.green),
                child: const Text('Aprovar')),
          ],
        ),
      );
      if (go != true) return;
    }
    setState(() => _busy = true);
    try {
      await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable('reviewTrip')
          .call<dynamic>({
        'tripId': t['id'],
        'decision': decision,
        if (note.isNotEmpty) 'note': note,
      });
      if (!mounted) return;
      _snack(decision == 'approve'
          ? 'Viagem aprovada. Já conta nos indicadores da empresa.'
          : 'Viagem recusada. O motorista verá o motivo.');
      Navigator.of(context).pop(true);
    } on FirebaseFunctionsException catch (e) {
      _snack(e.message ?? 'Não foi possível concluir agora.', error: true);
    } catch (_) {
      _snack('Sem conexão. Tente novamente.', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _statusBanner() {
    final note = t['reviewNote']?.toString() ?? '';
    final when = t['reviewedAtMs'];
    switch (_status) {
      case 'pending':
        return _banner(Colors.amber, Icons.hourglass_top,
            'Aguardando sua aprovação',
            'Confira os itens abaixo, as fotos e o trajeto. Só depois de aprovada ela entra nos indicadores, na compensação, nos selos e no ranking.');
      case 'rejected':
        return _banner(Colors.redAccent, Icons.block, 'Viagem recusada',
            '${note.isEmpty ? 'Sem motivo informado.' : note}${when != null ? '\nEm ${FleetFmt.dmhm(when)}.' : ''}\nVocê ainda pode aprovar se o motorista esclarecer.');
      default:
        return t['reviewedBy'] == 'auto' || t['reviewedBy'] == null
            ? const SizedBox.shrink()
            : _banner(Colors.greenAccent, Icons.verified_outlined,
                'Viagem aprovada',
                'Contabilizada nos indicadores${when != null ? ' em ${FleetFmt.dmhm(when)}' : ''}.${note.isEmpty ? '' : '\nObservação: $note'}');
    }
  }

  Widget _banner(Color c, IconData icon, String title, String body) {
    return Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: c.withAlpha(26),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: c.withAlpha(130)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: c),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(
                        color: Colors.white,
                        fontSize: 14.5,
                        fontWeight: FontWeight.bold)),
                const SizedBox(height: 3),
                Text(body,
                    style: const TextStyle(
                        color: Colors.white70, fontSize: 12.5, height: 1.35)),
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Lista de conferência: o que o gestor precisa olhar antes de aprovar.
  Widget _check(bool? ok, String text) {
    final Color c =
        ok == null ? Colors.white54 : (ok ? Colors.greenAccent : Colors.amber);
    final IconData i = ok == null
        ? Icons.remove_circle_outline
        : (ok ? Icons.check_circle_outline : Icons.error_outline);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 4),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(i, color: c, size: 19),
          const SizedBox(width: 8),
          Expanded(
            child: Text(text,
                style: const TextStyle(
                    color: Colors.white, fontSize: 13, height: 1.3)),
          ),
        ],
      ),
    );
  }

  Widget _checklist() {
    final pilot = t['pilotMode'] == true;
    final plate = _norm(t['plate']?.toString());
    final read = _norm(t['recognizedPlate']?.toString());
    final hasPlateImg = (t['plateImageURL']?.toString() ?? '').isNotEmpty;
    final hasOdo = (t['odometerStartImageURL']?.toString() ?? '').isNotEmpty &&
        (t['odometerEndImageURL']?.toString() ?? '').isNotEmpty;
    final odoKm = t['odometerKm'];
    final gps = FleetFmt.num0(t['distanceKm']);
    final flagged = t['flagged'] == true;
    final origin = (t['origin']?.toString() ?? '').trim();
    final dest = (t['destination']?.toString() ?? '').trim();
    final hasRoute = _route.length > 1;

    final items = <Widget>[];
    if (pilot) {
      items.add(_check(null,
          'Viagem de teste (piloto): foto de placa e hodômetro não são exigidas.'));
    } else {
      if (!hasPlateImg) {
        items.add(_check(false, 'Sem foto da placa.'));
      } else if (read.isEmpty) {
        items.add(_check(false,
            'Foto da placa sem leitura automática. Compare a foto com a placa $plate.'));
      } else if (read == plate) {
        items.add(_check(true, 'Placa lida ($read) confere com a cadastrada.'));
      } else {
        items.add(_check(false,
            'Placa lida ($read) é diferente da cadastrada ($plate). Confira a foto.'));
      }
      if (!hasOdo) {
        items.add(_check(false, 'Falta foto do hodômetro inicial ou final.'));
      } else if (odoKm is num) {
        final diff = (odoKm.toDouble() - gps).abs();
        final okOdo = !flagged;
        items.add(_check(
            okOdo,
            'Hodômetro marcou ${FleetFmt.km(odoKm)} e o GPS ${FleetFmt.km(gps)} '
            '(diferença de ${FleetFmt.km(diff)}).'));
      } else {
        items.add(_check(false,
            'Hodômetro sem leitura completa. Abra as fotos e confira os números.'));
      }
    }
    items.add(_check(
        origin.isNotEmpty && dest.isNotEmpty && hasRoute,
        hasRoute
            ? 'Itinerário: ${origin.isEmpty ? '—' : origin} → ${dest.isEmpty ? '—' : dest}, com trajeto no mapa.'
            : 'Itinerário sem trajeto no mapa. Confira origem e destino informados.'));
    if (flagged && (t['flagReason']?.toString() ?? '').isNotEmpty) {
      items.add(_check(false, 'Alerta automático: ${t['flagReason']}'));
    }
    return _section('CONFERÊNCIA ANTES DE APROVAR', items);
  }

  Widget? _actionBar() {
    if (_status == 'approved') return null;
    final reapprove = _status == 'rejected';
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 10),
        decoration: BoxDecoration(
          color: const Color(0xFF1B1A25),
          border: Border(top: BorderSide(color: Colors.white.withAlpha(24))),
        ),
        child: _busy
            ? const Center(
                child: SizedBox(
                    width: 26,
                    height: 26,
                    child: CircularProgressIndicator(strokeWidth: 2.5)))
            : Row(
                children: [
                  if (!reapprove) ...[
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _review('reject'),
                        icon: const Icon(Icons.close),
                        label: const Text('Recusar'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: Colors.redAccent,
                          side: const BorderSide(color: Colors.redAccent),
                          padding: const EdgeInsets.symmetric(vertical: 14),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    flex: 2,
                    child: ElevatedButton.icon(
                      onPressed: () => _review('approve'),
                      icon: const Icon(Icons.check),
                      label: Text(reapprove ? 'Aprovar mesmo assim' : 'Aprovar viagem'),
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.green,
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(vertical: 14),
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }

  @override
  void initState() {
    super.initState();
    _loadRoute();
  }

  Future<void> _loadRoute() async {
    try {
      final id = t['id']?.toString();
      if (id == null || t['hasRoute'] != true) {
        if (mounted) setState(() => _routeLoading = false);
        return;
      }
      final snap =
          await FirebaseFirestore.instance.collection('trips').doc(id).get();
      final raw = snap.data()?['routePoints'];
      final pts = <LatLng>[];
      if (raw is List) {
        for (final p in raw) {
          if (p is Map && p['lat'] is num && p['lng'] is num) {
            pts.add(LatLng((p['lat'] as num).toDouble(), (p['lng'] as num).toDouble()));
          }
        }
      }
      if (mounted) {
        setState(() {
          _route = pts;
          _routeLoading = false;
        });
      }
    } catch (e) {
      debugPrint('Erro ao carregar rota da viagem: $e');
      if (mounted) setState(() => _routeLoading = false);
    }
  }

  void _openImage(String title, String url) {
    showDialog<void>(
      context: context,
      builder: (ctx) => Dialog(
        backgroundColor: Colors.black,
        insetPadding: const EdgeInsets.all(12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.all(10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(title,
                        style: const TextStyle(
                            color: Colors.white, fontWeight: FontWeight.bold)),
                  ),
                  IconButton(
                    icon: const Icon(Icons.close, color: Colors.white),
                    onPressed: () => Navigator.of(ctx).pop(),
                  ),
                ],
              ),
            ),
            Flexible(
              child: InteractiveViewer(
                maxScale: 5,
                child: Image.network(
                  url,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const Padding(
                    padding: EdgeInsets.all(30),
                    child: Text('Não foi possível carregar a foto.',
                        style: TextStyle(color: Colors.white70)),
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _section(String title, List<Widget> children) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white.withAlpha(12),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withAlpha(20)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(title,
              style: GoogleFonts.orbitron(
                  color: Colors.cyanAccent, fontSize: 12, letterSpacing: 0.5)),
          const SizedBox(height: 10),
          ...children,
        ],
      ),
    );
  }

  Widget _row(String label, String value, {Color? valueColor}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 3),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 120,
            child: Text(label,
                style: const TextStyle(color: Colors.white54, fontSize: 13)),
          ),
          Expanded(
            child: Text(value,
                style: TextStyle(
                    color: valueColor ?? Colors.white,
                    fontSize: 13.5,
                    fontWeight: FontWeight.w500)),
          ),
        ],
      ),
    );
  }

  Widget _photo(String title, String? url, String? reading) {
    return Expanded(
      child: Column(
        children: [
          GestureDetector(
            onTap: url == null ? null : () => _openImage(title, url),
            child: Container(
              height: 110,
              decoration: BoxDecoration(
                color: Colors.black26,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.white12),
              ),
              clipBehavior: Clip.antiAlias,
              child: url == null
                  ? const Center(
                      child: Icon(Icons.image_not_supported_outlined,
                          color: Colors.white24))
                  : Image.network(
                      url,
                      fit: BoxFit.cover,
                      width: double.infinity,
                      loadingBuilder: (c, child, p) => p == null
                          ? child
                          : const Center(
                              child: SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(strokeWidth: 2))),
                      errorBuilder: (_, __, ___) => const Center(
                          child: Icon(Icons.broken_image_outlined,
                              color: Colors.white38)),
                    ),
            ),
          ),
          const SizedBox(height: 6),
          Text(title,
              style: const TextStyle(color: Colors.white70, fontSize: 12)),
          if (reading != null && reading.isNotEmpty)
            Text('Leitura: $reading',
                style: const TextStyle(color: Colors.white54, fontSize: 11)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final flagged = t['flagged'] == true;
    final type = t['driverType']?.toString();
    final odoKm = t['odometerKm'];
    final gpsKm = FleetFmt.num0(t['distanceKm']);
    final startImg = t['odometerStartImageURL']?.toString();
    final endImg = t['odometerEndImageURL']?.toString();
    final plateImg = t['plateImageURL']?.toString();
    final saved = FleetFmt.num0(t['co2SavedKg']);
    final co2 = FleetFmt.num0(t['co2Kg']);

    return Scaffold(
      backgroundColor: const Color(0xFF14131C),
      appBar: AppBar(
        title: Text('Viagem ${t['plate'] ?? ''}',
            style: GoogleFonts.orbitron(fontSize: 16)),
        backgroundColor: Colors.black.withAlpha(77),
        elevation: 0,
      ),
      bottomNavigationBar: _actionBar(),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        children: [
          _statusBanner(),
          if (_status != 'approved') _checklist(),
          if (flagged && _status == 'approved')
            Container(
              margin: const EdgeInsets.only(bottom: 14),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.white.withAlpha(12),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: Colors.white24),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(Icons.verified_outlined, color: Colors.white54),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Aprovada pelo gestor com o alerta já conferido: ${t['flagReason'] ?? 'dados verificados.'}',
                      style: const TextStyle(color: Colors.white70, fontSize: 13),
                    ),
                  ),
                ],
              ),
            ),
          _section('MOTORISTA E VEÍCULO', [
            Row(
              children: [
                Expanded(
                  child: Text(t['driverName']?.toString() ?? 'Motorista',
                      style: const TextStyle(
                          color: Colors.white,
                          fontSize: 17,
                          fontWeight: FontWeight.bold)),
                ),
                DriverTypeChip(
                    type: type, company: t['thirdPartyCompany']?.toString()),
              ],
            ),
            const SizedBox(height: 6),
            _row('Placa', t['plate']?.toString() ?? '-'),
            _row('Veículo', (t['vehicleName']?.toString() ?? '').isEmpty ? '-' : t['vehicleName'].toString()),
          ]),
          _section('HORÁRIOS E ROTA', [
            _row('Saída', FleetFmt.dmhm(t['startMs'])),
            _row('Chegada', FleetFmt.dmhm(t['endMs'])),
            _row('Duração', FleetFmt.duration(t['durationMinutes'] as num?)),
            _row('Origem', (t['origin']?.toString() ?? '').isEmpty ? '-' : t['origin'].toString()),
            _row('Destino', (t['destination']?.toString() ?? '').isEmpty ? '-' : t['destination'].toString()),
            const SizedBox(height: 10),
            if (_routeLoading)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Center(
                    child: SizedBox(
                        width: 24,
                        height: 24,
                        child: CircularProgressIndicator(strokeWidth: 2))),
              )
            else if (_route.length > 1)
              ClipRRect(
                borderRadius: BorderRadius.circular(12),
                child: SizedBox(
                  height: 220,
                  child: FlutterMap(
                    options: MapOptions(
                      initialCameraFit: CameraFit.bounds(
                        bounds: LatLngBounds.fromPoints(_route),
                        padding: const EdgeInsets.all(36),
                      ),
                      initialCenter: _route.first,
                      initialZoom: 12,
                      interactionOptions: const InteractionOptions(
                          flags: InteractiveFlag.pinchZoom | InteractiveFlag.drag),
                    ),
                    children: [
                      TileLayer(
                        urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                        userAgentPackageName: 'com.b2ygroup.carbonmain',
                      ),
                      PolylineLayer(polylines: [
                        Polyline(
                            points: _route,
                            strokeWidth: 5,
                            color: Colors.cyanAccent),
                      ]),
                      MarkerLayer(markers: [
                        Marker(
                          point: _route.first,
                          width: 30,
                          height: 30,
                          child: const Icon(Icons.trip_origin,
                              color: Colors.white, size: 26),
                        ),
                        Marker(
                          point: _route.last,
                          width: 34,
                          height: 34,
                          child: const Icon(Icons.flag,
                              color: Colors.cyanAccent, size: 30),
                        ),
                      ]),
                    ],
                  ),
                ),
              )
            else
              const Text('Trajeto não disponível para esta viagem.',
                  style: TextStyle(color: Colors.white54, fontSize: 12.5)),
          ]),
          _section('DISTÂNCIA E EMISSÃO', [
            _row('Distância (GPS)', FleetFmt.km(gpsKm)),
            _row('Hodômetro', odoKm is num ? FleetFmt.km(odoKm) : 'Sem leitura completa'),
            _row('Leitura inicial', t['odometerStart']?.toString() ?? '-'),
            _row('Leitura final', t['odometerEnd']?.toString() ?? '-'),
            const Divider(color: Colors.white12, height: 20),
            if (co2 > 0)
              _row('CO₂ emitido', FleetFmt.co2(co2), valueColor: Colors.orangeAccent),
            if (saved > 0)
              _row('CO₂ evitado', FleetFmt.co2(saved), valueColor: Colors.greenAccent),
            const SizedBox(height: 4),
            const Text(
              'Estimativa por tipo de veículo e distância; fatores de emissão em validação.',
              style: TextStyle(color: Colors.white38, fontSize: 11.5),
            ),
          ]),
          _section('FOTOS DE EVIDÊNCIA', [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _photo('Placa', plateImg, t['plate']?.toString()),
                const SizedBox(width: 10),
                _photo('Hodômetro inicial', startImg, t['odometerStart']?.toString()),
                const SizedBox(width: 10),
                _photo('Hodômetro final', endImg, t['odometerEnd']?.toString()),
              ],
            ),
            const SizedBox(height: 6),
            const Text('Toque na foto para ampliar.',
                style: TextStyle(color: Colors.white38, fontSize: 11.5)),
          ]),
        ],
      ),
    );
  }
}
