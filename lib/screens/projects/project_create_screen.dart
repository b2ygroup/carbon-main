// lib/screens/projects/project_create_screen.dart
//
// Novo projeto: 1) qual é o seu papel, 2) qual é o tipo do projeto, 3) dados básicos.
// Quem compra créditos pula o passo 2 e entra na trilha de diligência e compra.

import 'package:carbon/config/store_build.dart';
import 'package:carbon/screens/projects/project_detail_screen.dart';
import 'package:carbon/screens/projects/project_service.dart';
import 'package:carbon/screens/projects/project_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

class ProjectCreateScreen extends StatefulWidget {
  final List<String> activeSegments;
  final ValueChanged<String>? onOpenSegment;

  const ProjectCreateScreen({
    super.key,
    this.activeSegments = const <String>[],
    this.onOpenSegment,
  });

  @override
  State<ProjectCreateScreen> createState() => _ProjectCreateScreenState();
}

class _ProjectCreateScreenState extends State<ProjectCreateScreen> {
  final PrjInfoControllers _c = PrjInfoControllers();
  int _step = 0; // 0 papel, 1 tipo, 2 dados
  String _role = '';
  String _kind = '';
  bool _saving = false;

  @override
  void dispose() {
    _c.dispose();
    super.dispose();
  }

  void _pickRole(String role) {
    HapticFeedback.selectionClick();
    setState(() {
      _role = role;
      if (role == 'buyer') {
        _kind = 'buy';
        _step = 2;
      } else {
        if (_kind == 'buy') _kind = '';
        _step = 1;
      }
    });
  }

  void _pickKind(String kind) {
    HapticFeedback.selectionClick();
    setState(() {
      _kind = kind;
      _step = 2;
    });
  }

  void _back() {
    if (_step == 0) {
      Navigator.of(context).pop();
      return;
    }
    setState(() => _step = (_step == 2 && _role == 'buyer') ? 0 : _step - 1);
  }

  Future<void> _save() async {
    final name = _c.name.text.trim();
    if (name.length < 3) {
      prjToast(context, 'Dê um nome ao projeto (mínimo 3 letras).');
      return;
    }
    setState(() => _saving = true);
    try {
      final data = <String, dynamic>{
        'role': _role,
        'kind': _kind,
        ..._c.toMap(isBuy: _kind == 'buy', isLand: kPrjLandKinds.contains(_kind)),
      };
      final id = await PrjService.create(data);
      if (!mounted) return;
      Navigator.of(context).pushReplacement(MaterialPageRoute<void>(
        builder: (_) => ProjectDetailScreen(
          projectId: id,
          activeSegments: widget.activeSegments,
          onOpenSegment: widget.onOpenSegment,
        ),
      ));
    } catch (e) {
      if (!mounted) return;
      setState(() => _saving = false);
      prjToast(context, PrjService.errorText(e));
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: kPrjBg,
      appBar: AppBar(
        backgroundColor: kPrjBg,
        elevation: 0,
        leading: IconButton(icon: const Icon(Icons.arrow_back_rounded), onPressed: _back),
        title: Text('Novo projeto', style: prjT(17, w: FontWeight.w700)),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 32),
          children: [
            _dots(),
            const SizedBox(height: 16),
            if (_step == 0) ..._roleStep(),
            if (_step == 1) ..._kindStep(),
            if (_step == 2) ..._dataStep(),
          ],
        ),
      ),
    );
  }

  Widget _dots() {
    final total = _role == 'buyer' ? 2 : 3;
    final cur = (_role == 'buyer' && _step == 2) ? 1 : _step;
    return Row(
      children: [
        for (var i = 0; i < total; i++) ...[
          Expanded(
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              height: 5,
              decoration: BoxDecoration(
                color: i <= cur ? kPrjMint : Colors.white.withValues(alpha: 0.10),
                borderRadius: BorderRadius.circular(999),
              ),
            ),
          ),
          if (i < total - 1) const SizedBox(width: 6),
        ],
      ],
    );
  }

  List<Widget> _roleStep() {
    return [
      Text('Qual é o seu papel?', style: prjT(21, w: FontWeight.w700)),
      const SizedBox(height: 6),
      Text(
        'O app monta a lista de documentos certa para o seu caso.',
        style: prjT(13, w: FontWeight.w400, c: Colors.white60, h: 1.4),
      ),
      const SizedBox(height: 16),
      for (final r in kPrjRoles) ...[
        PrjCard(
          onTap: () => _pickRole(r.key),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: kPrjMint.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(r.icon, color: kPrjMint),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(r.title, style: prjT(14.5, w: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text(r.hint, style: prjT(12, w: FontWeight.w400, c: Colors.white60, h: 1.35)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white38),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
    ];
  }

  List<Widget> _kindStep() {
    final kinds = kPrjKinds.where((k) => k.key != 'buy').toList();
    return [
      Text('Que tipo de projeto?', style: prjT(21, w: FontWeight.w700)),
      const SizedBox(height: 6),
      Text(
        'Cada tipo tem exigências próprias de documentos, medição e validação.',
        style: prjT(13, w: FontWeight.w400, c: Colors.white60, h: 1.4),
      ),
      const SizedBox(height: 16),
      for (final k in kinds) ...[
        PrjCard(
          onTap: () => _pickKind(k.key),
          child: Row(
            children: [
              Container(
                width: 46,
                height: 46,
                decoration: BoxDecoration(
                  color: k.color.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(k.icon, color: k.color),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(k.title, style: prjT(14.5, w: FontWeight.w700)),
                    const SizedBox(height: 3),
                    Text(k.hint, style: prjT(12, w: FontWeight.w400, c: Colors.white60, h: 1.35)),
                  ],
                ),
              ),
              const Icon(Icons.chevron_right_rounded, color: Colors.white38),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
    ];
  }

  List<Widget> _dataStep() {
    final k = prjKind(_kind);
    return [
      Row(
        children: [
          Icon(k.icon, color: k.color, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(k.title, style: prjT(13, c: k.color))),
        ],
      ),
      const SizedBox(height: 6),
      Text('Dados do projeto', style: prjT(21, w: FontWeight.w700)),
      const SizedBox(height: 6),
      Text(
        'Só o básico. O resto você completa ao longo das etapas.',
        style: prjT(13, w: FontWeight.w400, c: Colors.white60, h: 1.4),
      ),
      const SizedBox(height: 16),
      PrjInfoForm(c: _c, role: _role, kind: _kind),
      const SizedBox(height: 16),
      if (!kStoreBuild) ...[
        PrjCard(
          border: kPrjMint.withValues(alpha: 0.3),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.card_giftcard_rounded, color: kPrjMint, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  '30 dias grátis para estruturar este projeto. Depois, a assinatura é por projeto. '
                  'Você nunca perde o acesso à pasta e aos documentos já enviados.',
                  style: prjT(12, w: FontWeight.w400, c: Colors.white70, h: 1.45),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
      ],
      FilledButton(
        onPressed: _saving ? null : _save,
        style: FilledButton.styleFrom(
          backgroundColor: kPrjMint,
          foregroundColor: Colors.black,
          padding: const EdgeInsets.symmetric(vertical: 16),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        ),
        child: _saving
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.black))
            : Text('Criar projeto e gerar a lista de documentos',
                style: prjT(14, w: FontWeight.w700, c: Colors.black)),
      ),
    ];
  }
}
