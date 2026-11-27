// lib/screens/finance/finance_home_screen.dart
//
// Jornada "Financiamento sustentável": a porta de entrada para o crédito verde.
// A empresa (ou o produtor) monta o dossiê de provas que o analista de crédito do banco pede:
// área de mata e satélite, frota, inventário, notas, reciclagem, laudos, verificação e
// compensação. O app confere sozinho o que já existe nas outras jornadas e a pessoa marca o
// que tem fora do app.
//
// O que NÃO é: análise de crédito. A B2Y organiza e pré-confere as provas; não audita, não
// certifica e não aprova crédito. Quem decide é o banco.

import 'dart:math' as math;

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:carbon/services/segment_service.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:url_launcher/url_launcher.dart';

import 'finance_data.dart';

TextStyle _ft(double size,
    {FontWeight w = FontWeight.w600, Color c = Colors.white, double? h}) {
  return GoogleFonts.poppins(
      fontSize: size, fontWeight: w, color: c, height: h);
}

class FinanceHomeScreen extends StatefulWidget {
  /// Jornadas ativas do app (para os botões "Abrir" saberem quais abrir).
  final List<String> activeSegments;

  /// Abre outra jornada na casca do app. Nulo quando a tela roda sozinha.
  final ValueChanged<String>? onOpenSegment;

  const FinanceHomeScreen({
    super.key,
    this.activeSegments = const <String>[],
    this.onOpenSegment,
  });

  @override
  State<FinanceHomeScreen> createState() => _FinanceHomeScreenState();
}

class _FinanceHomeScreenState extends State<FinanceHomeScreen> {
  FinLine? _filter; // nulo = todas as linhas
  FinDetected _det = const FinDetected.empty();
  Set<String> _manual = <String>{};
  bool _loading = true;
  int _reqId = 0;

  String? get _uid => FirebaseAuth.instance.currentUser?.uid;
  String get _prefsKey => 'fin_manual_${_uid ?? 'anon'}';

  @override
  void initState() {
    super.initState();
    _load();
  }

  // ------------------------------------------------------------------ dados

  Future<void> _load() async {
    final id = ++_reqId;
    if (mounted) setState(() => _loading = true);
    Set<String> manual = <String>{};
    try {
      final prefs = await SharedPreferences.getInstance();
      manual = (prefs.getStringList(_prefsKey) ?? const <String>[]).toSet();
    } catch (_) {}
    final det = await _detect();
    if (!mounted || id != _reqId) return;
    setState(() {
      _manual = manual;
      _det = det;
      _loading = false;
    });
  }

  Future<bool?> _exists(Query<Map<String, dynamic>> q) async {
    try {
      final r = await q.count().get();
      return (r.count ?? 0) > 0;
    } catch (_) {
      return null;
    }
  }

  bool? _or(bool? a, bool? b) {
    if (a == true || b == true) return true;
    if (a == null && b == null) return null;
    return false;
  }

  Future<bool?> _inventoryExists(String uid) async {
    final db = FirebaseFirestore.instance;
    final year = DateTime.now().year;
    bool? res;
    for (final y in <int>[year, year - 1]) {
      try {
        final s =
            await db.collection('inventory_cycles').doc('${uid}_$y').get();
        if (s.exists) return true;
        res = false;
      } catch (_) {
        // sem permissão para ler um ciclo que não existe: segue como "não conferido"
      }
    }
    return res;
  }

  Future<FinDetected> _detect() async {
    final uid = _uid;
    if (uid == null) return const FinDetected.empty();
    final db = FirebaseFirestore.instance;
    final results = await Future.wait<bool?>(<Future<bool?>>[
      _exists(db.collection('forest_areas').where('userId', isEqualTo: uid)),
      _exists(db.collection('trips').where('userId', isEqualTo: uid)),
      _exists(db.collection('trips').where('companyId', isEqualTo: uid)),
      _exists(db
          .collection('recycling_registrations')
          .where('userId', isEqualTo: uid)
          .where('status', isEqualTo: 'approved')),
      _inventoryExists(uid),
      _exists(db.collection('carbon_offsets').where('userId', isEqualTo: uid)),
      _exists(db
          .collection('certified_offset_orders')
          .where('companyId', isEqualTo: uid)),
    ]);
    return FinDetected(<FinDetect, bool?>{
      FinDetect.forest: results[0],
      FinDetect.trips: _or(results[1], results[2]),
      FinDetect.recycling: results[3],
      FinDetect.inventory: results[4],
      FinDetect.offset: _or(results[5], results[6]),
    });
  }

  Future<void> _toggleManual(FinItem item) async {
    HapticFeedback.selectionClick();
    final next = Set<String>.of(_manual);
    if (!next.add(item.id)) next.remove(item.id);
    setState(() => _manual = next);
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setStringList(_prefsKey, next.toList());
    } catch (_) {}
  }

  // ------------------------------------------------------------------ estado

  FinState _stateOf(FinItem item) {
    if (item.detect != null && _det.of(item.detect!) == true) {
      return FinState.detected;
    }
    if (_manual.contains(item.id)) return FinState.declared;
    return FinState.pending;
  }

  List<FinItem> get _visibleItems =>
      kFinItems.where((i) => _filter == null || i.line == _filter).toList();

  int _count(List<FinItem> items, FinState s) =>
      items.where((i) => _stateOf(i) == s).length;

  void _toast(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
  }

  void _openSegment(String key) {
    HapticFeedback.selectionClick();
    final info = SegmentCatalog.byKey(key);
    if (widget.activeSegments.contains(key) && widget.onOpenSegment != null) {
      widget.onOpenSegment!(key);
    } else {
      _toast(
          'Ative "${info.title}" em Conta > Meus segmentos para abrir essa jornada.');
    }
  }

  // ------------------------------------------------------------------ resumo e contato

  String _summary() {
    final items = _visibleItems;
    final done = items.length - _count(items, FinState.pending);
    final pct = items.isEmpty ? 0 : (done * 100 / items.length).round();
    final b = StringBuffer()
      ..writeln('Dossiê de financiamento sustentável (B2Y Carbon)')
      ..writeln('Prontidão: $pct% ($done de ${items.length} itens)')
      ..writeln();
    for (final meta in kFinLines) {
      final group = items.where((i) => i.line == meta.line).toList();
      if (group.isEmpty) continue;
      b.writeln('[${meta.short}]');
      for (final i in group) {
        final s = _stateOf(i);
        final mark = s == FinState.pending ? 'FALTA' : 'OK';
        final how = s == FinState.detected
            ? ' (detectado no app)'
            : (s == FinState.declared ? ' (declarado, com documento)' : '');
        b.writeln('- $mark: ${i.title}$how');
      }
      b.writeln();
    }
    b.write(
        'A B2Y organiza e pré-confere as provas; não audita nem certifica. Itens declarados dependem do documento.');
    return b.toString();
  }

  Future<void> _copySummary() async {
    HapticFeedback.lightImpact();
    await Clipboard.setData(ClipboardData(text: _summary()));
    _toast('Resumo do dossiê copiado. Cole no e-mail ou no chat do banco.');
  }

  Future<void> _askAnalysis() async {
    HapticFeedback.lightImpact();
    final items = _visibleItems;
    final done = items.length - _count(items, FinState.pending);
    final pct = items.isEmpty ? 0 : (done * 100 / items.length).round();
    final lines = _filter == null ? 'todas as linhas' : finMeta(_filter!).short;
    final msg =
        'Olá! Quero montar meu dossiê de financiamento sustentável no B2Y Carbon. Prontidão atual: $pct% ($lines). Podem me ajudar com a análise?';
    final uri = Uri.parse(
        'https://wa.me/$kFinanceWhatsapp?text=${Uri.encodeComponent(msg)}');
    final ok = await launchUrl(uri, mode: LaunchMode.externalApplication);
    if (!ok) _toast('Não foi possível abrir o WhatsApp.');
  }

  // ------------------------------------------------------------------ UI

  @override
  Widget build(BuildContext context) {
    final items = _visibleItems;
    final pending = _count(items, FinState.pending);
    final done = items.length - pending;
    final ratio = items.isEmpty ? 0.0 : done / items.length;
    final detected = _count(items, FinState.detected);
    final declared = _count(items, FinState.declared);

    final children = <Widget>[
      _header(),
      _hero(ratio, done, items.length, detected, declared),
      _lineChips(),
      _howItWorks(),
      for (final meta in kFinLines)
        if (items.any((i) => i.line == meta.line))
          _group(meta, items.where((i) => i.line == meta.line).toList()),
      _actions(),
      _disclaimer(),
    ];

    return Scaffold(
      backgroundColor: kFinBg,
      body: SafeArea(
        bottom: false,
        child: RefreshIndicator(
          color: kFinMint,
          backgroundColor: kFinSurface2,
          onRefresh: _load,
          child: ListView.separated(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 36),
            itemCount: children.length,
            separatorBuilder: (_, __) => const SizedBox(height: 14),
            itemBuilder: (context, i) => children[i]
                .animate(delay: (60 * math.min(i, 8)).ms)
                .fadeIn(duration: 380.ms)
                .slideY(
                    begin: 0.05,
                    end: 0,
                    duration: 400.ms,
                    curve: Curves.easeOutCubic),
          ),
        ),
      ),
    );
  }

  Widget _header() {
    return Row(
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Financiamento sustentável',
                  style: _ft(21, w: FontWeight.w700)),
              const SizedBox(height: 4),
              Text(
                'Monte o dossiê que o banco precisa para analisar seu crédito verde.',
                style: _ft(12.5, w: FontWeight.w400, c: Colors.white60, h: 1.4),
              ),
            ],
          ),
        ),
        IconButton(
          tooltip: 'Conferir de novo',
          onPressed: _loading ? null : _load,
          icon: _loading
              ? const SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                      strokeWidth: 2, color: kFinMint))
              : const Icon(Icons.refresh_rounded, color: Colors.white70),
        ),
      ],
    );
  }

  Widget _hero(double ratio, int done, int total, int detected, int declared) {
    final stage = finStageLabel(ratio);
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(26),
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: <Color>[kFinMint.withValues(alpha: 0.16), kFinSurface],
        ),
        border: Border.all(color: kFinMint.withValues(alpha: 0.28)),
      ),
      child: Row(
        children: [
          SizedBox(
            width: 124,
            height: 124,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Container(
                  width: 96,
                  height: 96,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    boxShadow: <BoxShadow>[
                      BoxShadow(
                          color: kFinMint.withValues(alpha: 0.30),
                          blurRadius: 34,
                          spreadRadius: 2),
                    ],
                  ),
                ).animate(onPlay: (c) => c.repeat(reverse: true)).scaleXY(
                    begin: 0.92,
                    end: 1.06,
                    duration: 1800.ms,
                    curve: Curves.easeInOut),
                TweenAnimationBuilder<double>(
                  tween: Tween<double>(begin: 0, end: ratio),
                  duration: const Duration(milliseconds: 1000),
                  curve: Curves.easeOutCubic,
                  builder: (context, v, _) {
                    return CustomPaint(
                      size: const Size(124, 124),
                      painter: _RingPainter(v),
                      child: Center(
                        child: Text('${(v * 100).round()}%',
                            style: _ft(26, w: FontWeight.w700)),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('PRONTIDÃO PARA CRÉDITO VERDE',
                    style: _ft(10.5, w: FontWeight.w600, c: Colors.white54)),
                const SizedBox(height: 4),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 300),
                  child: Text(stage,
                      key: ValueKey<String>(stage),
                      style: _ft(18, w: FontWeight.w700, c: kFinMint)),
                ),
                const SizedBox(height: 6),
                Text('$done de $total itens prontos',
                    style: _ft(13, w: FontWeight.w400, c: Colors.white70)),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    _pill('$detected detectados', kFinMint,
                        Icons.auto_awesome_rounded),
                    _pill('$declared declarados', kFinAmber,
                        Icons.edit_note_rounded),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _pill(String text, Color color, IconData icon) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.14),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(text, style: _ft(10.5, w: FontWeight.w600, c: color)),
        ],
      ),
    );
  }

  Widget _lineChips() {
    Widget chip(String label, IconData icon, Color color, bool selected,
        VoidCallback onTap) {
      return GestureDetector(
        onTap: () {
          HapticFeedback.selectionClick();
          onTap();
        },
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 220),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
          decoration: BoxDecoration(
            color: selected ? color.withValues(alpha: 0.18) : kFinSurface,
            borderRadius: BorderRadius.circular(999),
            border: Border.all(
                color: selected ? color : Colors.white.withValues(alpha: 0.10),
                width: selected ? 1.6 : 1),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, size: 16, color: selected ? color : Colors.white54),
              const SizedBox(width: 6),
              Text(label,
                  style: _ft(12.5,
                      w: selected ? FontWeight.w700 : FontWeight.w500,
                      c: selected ? Colors.white : Colors.white70)),
            ],
          ),
        ),
      );
    }

    return SizedBox(
      height: 44,
      child: ListView(
        scrollDirection: Axis.horizontal,
        children: [
          chip('Tudo', Icons.apps_rounded, kFinMint, _filter == null,
              () => setState(() => _filter = null)),
          for (final m in kFinLines) ...[
            const SizedBox(width: 8),
            chip(m.short, m.icon, m.color, _filter == m.line,
                () => setState(() => _filter = m.line)),
          ],
        ],
      ),
    );
  }

  Widget _howItWorks() {
    Widget step(int n, IconData icon, String title, String text) {
      return Expanded(
        child: Column(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: kFinCyan.withValues(alpha: 0.14),
                border: Border.all(color: kFinCyan.withValues(alpha: 0.4)),
              ),
              child: Icon(icon, size: 20, color: kFinCyan),
            ),
            const SizedBox(height: 8),
            Text('$n. $title', style: _ft(12, w: FontWeight.w700)),
            const SizedBox(height: 2),
            Text(text,
                textAlign: TextAlign.center,
                style:
                    _ft(10.5, w: FontWeight.w400, c: Colors.white54, h: 1.35)),
          ],
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(10, 16, 10, 14),
      decoration: BoxDecoration(
        color: kFinSurface,
        borderRadius: BorderRadius.circular(22),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          step(1, Icons.folder_open_rounded, 'Reúna',
              'Provas das suas jornadas'),
          step(2, Icons.fact_check_rounded, 'Confira', 'O app pré-confere'),
          step(3, Icons.send_rounded, 'Envie', 'Dossiê pronto para o banco'),
        ],
      ),
    );
  }

  Widget _group(FinLineMeta meta, List<FinItem> items) {
    final done = items.where((i) => _stateOf(i) != FinState.pending).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Container(
              width: 34,
              height: 34,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: meta.color.withValues(alpha: 0.16),
              ),
              child: Icon(meta.icon, size: 18, color: meta.color),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Text(meta.label, style: _ft(15, w: FontWeight.w700)),
            ),
            Text('$done/${items.length}',
                style: _ft(12.5, w: FontWeight.w600, c: meta.color)),
          ],
        ),
        Padding(
          padding: const EdgeInsets.only(top: 4, bottom: 10, left: 44),
          child: Text(meta.blurb,
              style: _ft(11.5, w: FontWeight.w400, c: Colors.white54, h: 1.35)),
        ),
        for (int i = 0; i < items.length; i++) ...[
          if (i > 0) const SizedBox(height: 10),
          _itemCard(items[i], meta.color),
        ],
      ],
    );
  }

  Widget _itemCard(FinItem item, Color lineColor) {
    final state = _stateOf(item);
    final done = state != FinState.pending;
    final stateColor = finStateColor(state);
    final seg = item.segment;
    final canDeclare = state != FinState.detected;
    return AnimatedContainer(
      duration: const Duration(milliseconds: 260),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: kFinSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(
            color: done
                ? stateColor.withValues(alpha: 0.45)
                : Colors.white.withValues(alpha: 0.07)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 300),
                transitionBuilder: (child, anim) =>
                    ScaleTransition(scale: anim, child: child),
                child: Container(
                  key: ValueKey<bool>(done),
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color:
                        (done ? stateColor : lineColor).withValues(alpha: 0.16),
                  ),
                  child: Icon(done ? Icons.check_rounded : item.icon,
                      size: 21, color: done ? stateColor : lineColor),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(item.title,
                        style: _ft(13.5, w: FontWeight.w600, h: 1.3)),
                    const SizedBox(height: 3),
                    Text(item.help,
                        style: _ft(11.5,
                            w: FontWeight.w400, c: Colors.white60, h: 1.4)),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _pill(
                  finStateLabel(state),
                  stateColor,
                  state == FinState.pending
                      ? Icons.schedule_rounded
                      : Icons.check_circle_rounded),
              const Spacer(),
              if (seg != null)
                TextButton(
                  onPressed: () => _openSegment(seg),
                  style: TextButton.styleFrom(
                      foregroundColor: lineColor,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 10)),
                  child: Text('Abrir ${SegmentCatalog.byKey(seg).navLabel}',
                      style: _ft(12, w: FontWeight.w600, c: lineColor)),
                ),
              if (canDeclare)
                TextButton(
                  onPressed: () => _toggleManual(item),
                  style: TextButton.styleFrom(
                      foregroundColor: Colors.white70,
                      minimumSize: const Size(0, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 10)),
                  child: Text(
                      state == FinState.declared ? 'Desmarcar' : 'Já tenho',
                      style: _ft(12, w: FontWeight.w600, c: Colors.white70)),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _actions() {
    return Column(
      children: [
        SizedBox(
          width: double.infinity,
          height: 52,
          child: ElevatedButton.icon(
            onPressed: _copySummary,
            icon: const Icon(Icons.copy_rounded, size: 19),
            label: Text('Copiar resumo do dossiê',
                style: _ft(14, w: FontWeight.w700, c: Colors.black87)),
            style: ElevatedButton.styleFrom(
              backgroundColor: kFinMint,
              foregroundColor: Colors.black87,
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ),
        const SizedBox(height: 10),
        SizedBox(
          width: double.infinity,
          height: 52,
          child: OutlinedButton.icon(
            onPressed: _askAnalysis,
            icon: const Icon(Icons.support_agent_rounded,
                size: 19, color: kFinCyan),
            label: Text('Pedir análise à B2Y',
                style: _ft(14, w: FontWeight.w700, c: kFinCyan)),
            style: OutlinedButton.styleFrom(
              side: BorderSide(color: kFinCyan.withValues(alpha: 0.6)),
              shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ),
      ],
    );
  }

  Widget _disclaimer() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 6),
      child: Text(
        'A B2Y organiza e pré-confere as provas. Não audita, não certifica e não aprova crédito: quem decide é o banco. '
        'Itens "declarados" são autodeclaração, e o banco pode pedir o documento.',
        style: _ft(11, w: FontWeight.w400, c: Colors.white38, h: 1.45),
      ),
    );
  }
}

class _RingPainter extends CustomPainter {
  final double value; // 0..1
  _RingPainter(this.value);

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = (math.min(size.width, size.height) / 2) - 8;
    final rect = Rect.fromCircle(center: center, radius: radius);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 10
      ..color = Colors.white.withValues(alpha: 0.08);
    canvas.drawCircle(center, radius, track);
    if (value <= 0) return;
    final sweep = (2 * math.pi * value).clamp(0.0, 2 * math.pi).toDouble();
    final arc = Paint()
      ..style = PaintingStyle.stroke
      ..strokeCap = StrokeCap.round
      ..strokeWidth = 10
      ..shader = const SweepGradient(
        startAngle: -math.pi / 2,
        endAngle: -math.pi / 2 + 2 * math.pi,
        colors: <Color>[kFinCyan, kFinMint],
        transform: GradientRotation(0),
      ).createShader(rect);
    canvas.drawArc(rect, -math.pi / 2, sweep, false, arc);
  }

  @override
  bool shouldRepaint(covariant _RingPainter old) => old.value != value;
}
