// lib/screens/segments/segment_picker_screen.dart
import 'package:carbon/config/store_build.dart';
import 'package:carbon/providers/user_provider.dart';
import 'package:carbon/services/segment_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:provider/provider.dart';

class SegmentPickerScreen extends StatefulWidget {
  final List<String> initial;
  final bool isFirstRun;
  final ValueChanged<List<String>>? onSaved;

  const SegmentPickerScreen({
    super.key,
    this.initial = const <String>[],
    this.isFirstRun = false,
    this.onSaved,
  });

  @override
  State<SegmentPickerScreen> createState() => _SegmentPickerScreenState();
}

class _SegmentPickerScreenState extends State<SegmentPickerScreen> {
  late final Set<String> _selected = widget.initial.toSet();
  bool _saving = false;

  bool get _changed =>
      SegmentCatalog.normalize(_selected).join(',') !=
      SegmentCatalog.normalize(widget.initial).join(',');

  bool get _canSubmit =>
      !_saving && _selected.isNotEmpty && (widget.isFirstRun || _changed);

  void _toggle(String key) {
    if (_saving) return;
    setState(() {
      if (!_selected.add(key)) _selected.remove(key);
    });
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      final saved =
          await SegmentService.save(SegmentCatalog.normalize(_selected));
      if (!mounted) return;
      if (widget.onSaved != null) {
        widget.onSaved!(saved);
      } else {
        Navigator.of(context).pop(saved);
      }
    } on SegmentException catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(e.message)));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isCompany = context.watch<UserProvider>().accountType == 'PJ';
    final count = _selected.length;
    final hint = count == 0
        ? 'Escolha ao menos uma opção.'
        : (count == 1 ? '1 área escolhida.' : '$count áreas escolhidas.');

    return Scaffold(
      appBar: widget.isFirstRun
          ? null
          : AppBar(
              title: Text('Meus segmentos',
                  style: GoogleFonts.rajdhani(fontWeight: FontWeight.bold)),
            ),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 24, 20, 12),
                children: [
                  Text(
                    widget.isFirstRun
                        ? 'Como você vai usar o B2Y Carbon?'
                        : 'O que você quer ver no app?',
                    style: GoogleFonts.rajdhani(
                        color: Colors.white,
                        fontSize: 28,
                        fontWeight: FontWeight.bold,
                        height: 1.15),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    widget.isFirstRun
                        ? 'Escolha uma ou mais opções. Você só verá o que escolher, e pode mudar depois em Conta.'
                        : 'Desmarcar uma área só a esconde. Seus dados são mantidos e voltam se você marcar de novo.',
                    style: const TextStyle(
                        color: Colors.white60, fontSize: 14.5, height: 1.4),
                  ),
                  const SizedBox(height: 22),
                  ...SegmentCatalog.all
                      .where((info) =>
                          !(kStoreBuild &&
                              (info.key == 'bank' || info.key == 'finance')))
                      .where((info) =>
                          info.key != 'inventory' ||
                          isCompany ||
                          _selected.contains('inventory'))
                      .toList()
                      .asMap()
                      .entries
                      .map((e) => Padding(
                            padding: const EdgeInsets.only(bottom: 12),
                            child: _SegmentCard(
                              info: e.value,
                              selected: _selected.contains(e.value.key),
                              onTap: () => _toggle(e.value.key),
                            )
                                .animate(delay: (70 * e.key).ms)
                                .fadeIn(duration: 380.ms)
                                .slideY(
                                    begin: 0.08,
                                    end: 0,
                                    duration: 420.ms,
                                    curve: Curves.easeOutCubic),
                          )),
                ],
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
              decoration: const BoxDecoration(
                border: Border(top: BorderSide(color: Colors.white12)),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(hint,
                      style: const TextStyle(
                          color: Colors.white54, fontSize: 12.5)),
                  const SizedBox(height: 10),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: ElevatedButton(
                      onPressed: _canSubmit ? _save : null,
                      style: ElevatedButton.styleFrom(
                        backgroundColor: Colors.cyanAccent[400],
                        foregroundColor: Colors.black87,
                        disabledBackgroundColor: Colors.grey[800],
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(
                              widget.isFirstRun
                                  ? 'Continuar'
                                  : 'Salvar alterações',
                              style: const TextStyle(
                                  fontSize: 16, fontWeight: FontWeight.bold)),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _SegmentCard extends StatelessWidget {
  final SegmentInfo info;
  final bool selected;
  final VoidCallback onTap;

  const _SegmentCard({
    required this.info,
    required this.selected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      selected: selected,
      onTap: onTap,
      label: '${info.title}. ${info.description}',
      child: ExcludeSemantics(
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: onTap,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 200),
              constraints: const BoxConstraints(minHeight: 88),
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: selected
                    ? info.color.withAlpha(30)
                    : Colors.white.withAlpha(13),
                borderRadius: BorderRadius.circular(16),
                border: Border.all(
                    color: selected ? info.color : Colors.white24,
                    width: selected ? 2 : 1),
              ),
              child: Row(
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: info.color.withAlpha(38),
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: Icon(info.icon, color: info.color, size: 26),
                  ),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(info.title,
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 16,
                                fontWeight: FontWeight.bold)),
                        const SizedBox(height: 3),
                        Text(info.description,
                            style: const TextStyle(
                                color: Colors.white60,
                                fontSize: 13,
                                height: 1.35)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Icon(
                    selected ? Icons.check_circle : Icons.circle_outlined,
                    color: selected ? info.color : Colors.white38,
                    size: 26,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
