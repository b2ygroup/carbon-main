// lib/screens/projects/project_ui.dart
//
// Peças visuais compartilhadas das telas de Projetos de carbono.

import 'package:carbon/screens/projects/project_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';

TextStyle prjT(double size,
    {FontWeight w = FontWeight.w600, Color c = Colors.white, double? h}) {
  return GoogleFonts.poppins(fontSize: size, fontWeight: w, color: c, height: h);
}

void prjToast(BuildContext context, String msg) {
  if (!context.mounted) return;
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}

class PrjCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;
  final Color? border;
  final VoidCallback? onTap;

  const PrjCard({
    super.key,
    required this.child,
    this.padding = const EdgeInsets.all(16),
    this.border,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final box = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: kPrjSurface,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: border ?? Colors.white.withValues(alpha: 0.08)),
      ),
      child: child,
    );
    if (onTap == null) return box;
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: () {
        HapticFeedback.selectionClick();
        onTap!();
      },
      child: box,
    );
  }
}

class PrjPill extends StatelessWidget {
  final String text;
  final Color color;
  final IconData? icon;

  const PrjPill(this.text, this.color, {super.key, this.icon});

  @override
  Widget build(BuildContext context) {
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
          if (icon != null) ...[
            Icon(icon, size: 12, color: color),
            const SizedBox(width: 4),
          ],
          Flexible(
            child: Text(text,
                overflow: TextOverflow.ellipsis,
                style: prjT(10.5, w: FontWeight.w600, c: color)),
          ),
        ],
      ),
    );
  }
}

class PrjBar extends StatelessWidget {
  final double value;
  final Color color;
  final double height;

  const PrjBar(this.value, {super.key, this.color = kPrjMint, this.height = 7});

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(999),
      child: LinearProgressIndicator(
        value: value.clamp(0.0, 1.0),
        minHeight: height,
        backgroundColor: Colors.white.withValues(alpha: 0.08),
        valueColor: AlwaysStoppedAnimation<Color>(color),
      ),
    );
  }
}

InputDecoration prjInput(String label, {String? hint, String? suffix}) {
  OutlineInputBorder b(Color c, [double w = 1]) => OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide(color: c, width: w),
      );
  return InputDecoration(
    labelText: label,
    hintText: hint,
    suffixText: suffix,
    labelStyle: prjT(13, w: FontWeight.w400, c: Colors.white60),
    hintStyle: prjT(13, w: FontWeight.w400, c: Colors.white30),
    suffixStyle: prjT(12, w: FontWeight.w400, c: Colors.white54),
    filled: true,
    fillColor: kPrjSurface2,
    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 14),
    enabledBorder: b(Colors.white.withValues(alpha: 0.10)),
    focusedBorder: b(kPrjMint, 1.6),
    border: b(Colors.white.withValues(alpha: 0.10)),
  );
}

class PrjField extends StatelessWidget {
  final String label;
  final TextEditingController controller;
  final String? hint;
  final String? suffix;
  final TextInputType? keyboard;
  final int maxLines;
  final int? maxLength;

  const PrjField(
    this.label,
    this.controller, {
    super.key,
    this.hint,
    this.suffix,
    this.keyboard,
    this.maxLines = 1,
    this.maxLength,
  });

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboard,
      maxLines: maxLines,
      maxLength: maxLength,
      style: prjT(14, w: FontWeight.w500),
      cursorColor: kPrjMint,
      decoration: prjInput(label, hint: hint, suffix: suffix).copyWith(counterText: ''),
    );
  }
}

/// Lê número digitado no formato brasileiro ("12.000,5") ou simples ("12.5").
double? prjParseNum(String raw) {
  var s = raw.trim().replaceAll(' ', '');
  if (s.isEmpty) return null;
  if (s.contains(',')) {
    s = s.replaceAll('.', '').replaceAll(',', '.');
  } else if (RegExp(r'^\d{1,3}(\.\d{3})+$').hasMatch(s)) {
    s = s.replaceAll('.', '');
  }
  return double.tryParse(s);
}

/// Campos de dados do projeto, usados ao criar e ao editar.
class PrjInfoControllers {
  final name = TextEditingController();
  final location = TextEditingController();
  final holder = TextEditingController();
  final counterpart = TextEditingController();
  final area = TextEditingController();
  final estimate = TextEditingController();
  final notes = TextEditingController();
  final vintage = TextEditingController();
  final price = TextEditingController();
  final volume = TextEditingController();
  String standard = '';

  void load(PrjProject p) {
    name.text = p.name;
    location.text = p.location;
    holder.text = p.holderName;
    counterpart.text = p.counterpart;
    area.text = p.areaHa == null ? '' : prjNum(p.areaHa, decimals: 2);
    estimate.text = p.estimatedTco2e == null ? '' : prjNum(p.estimatedTco2e, decimals: 0);
    notes.text = p.notes;
    vintage.text = p.vintage;
    price.text = p.pricePerTUsd == null ? '' : prjNum(p.pricePerTUsd, decimals: 2);
    volume.text = p.volumeT == null ? '' : prjNum(p.volumeT, decimals: 0);
    standard = p.standard;
  }

  Map<String, dynamic> toMap({required bool isBuy, required bool isLand}) {
    final m = <String, dynamic>{
      'name': name.text.trim(),
      'standard': standard,
      'location': location.text.trim(),
      'holderName': holder.text.trim(),
      'counterpart': counterpart.text.trim(),
      'notes': notes.text.trim(),
    };
    if (isBuy) {
      m['vintage'] = vintage.text.trim();
      m['pricePerTUsd'] = prjParseNum(price.text);
      m['volumeT'] = prjParseNum(volume.text);
    } else {
      if (isLand) m['areaHa'] = prjParseNum(area.text);
      m['estimatedTco2e'] = prjParseNum(estimate.text);
    }
    return m;
  }

  void dispose() {
    for (final c in <TextEditingController>[
      name, location, holder, counterpart, area, estimate, notes, vintage, price, volume,
    ]) {
      c.dispose();
    }
  }
}

class PrjInfoForm extends StatefulWidget {
  final PrjInfoControllers c;
  final String role;
  final String kind;

  const PrjInfoForm({super.key, required this.c, required this.role, required this.kind});

  @override
  State<PrjInfoForm> createState() => _PrjInfoFormState();
}

class _PrjInfoFormState extends State<PrjInfoForm> {
  @override
  Widget build(BuildContext context) {
    final c = widget.c;
    final buy = widget.kind == 'buy';
    final land = kPrjLandKinds.contains(widget.kind);
    final holderLabel = buy
        ? 'Quem vende (empresa ou titular)'
        : widget.role == 'consultancy'
            ? 'Cliente (titular do ativo)'
            : 'Titular do ativo';
    final counterLabel = buy
        ? 'Contato no vendedor'
        : widget.role == 'consultancy'
            ? 'Responsável no cliente'
            : 'Consultoria ou desenvolvedor (se houver)';

    Widget gap() => const SizedBox(height: 12);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        PrjField(buy ? 'Nome da compra' : 'Nome do projeto', c.name,
            hint: buy ? 'Ex.: Compra REDD+ safra 2023' : 'Ex.: REDD+ Fazenda Boa Vista',
            maxLength: 120),
        gap(),
        Text(buy ? 'Padrão do projeto de origem' : 'Padrão de certificação',
            style: prjT(12, w: FontWeight.w500, c: Colors.white60)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final s in kPrjStandards)
              ChoiceChip(
                label: Text(s, style: prjT(12, w: FontWeight.w500)),
                selected: c.standard == s,
                selectedColor: kPrjMint.withValues(alpha: 0.22),
                backgroundColor: kPrjSurface2,
                side: BorderSide(
                    color: c.standard == s ? kPrjMint : Colors.white.withValues(alpha: 0.10)),
                onSelected: (_) => setState(() => c.standard = c.standard == s ? '' : s),
              ),
          ],
        ),
        gap(),
        PrjField(buy ? 'Projeto de origem (nome e local)' : 'Local (município e estado)', c.location,
            hint: buy ? 'Ex.: REDD+ Jari, Amapá' : 'Ex.: Altamira, PA', maxLength: 120),
        gap(),
        PrjField(holderLabel, c.holder, maxLength: 120),
        gap(),
        PrjField(counterLabel, c.counterpart, maxLength: 120),
        gap(),
        if (buy) ...[
          Row(
            children: [
              Expanded(child: PrjField('Safra (ano)', c.vintage, keyboard: TextInputType.number, maxLength: 20)),
              const SizedBox(width: 10),
              Expanded(
                child: PrjField('Preço por t', c.price,
                    suffix: 'US\$', keyboard: const TextInputType.numberWithOptions(decimal: true)),
              ),
            ],
          ),
          gap(),
          PrjField('Volume desejado', c.volume,
              suffix: 'tCO₂e', keyboard: const TextInputType.numberWithOptions(decimal: true)),
          gap(),
        ] else ...[
          Row(
            children: [
              if (land) ...[
                Expanded(
                  child: PrjField('Área', c.area,
                      suffix: 'ha', keyboard: const TextInputType.numberWithOptions(decimal: true)),
                ),
                const SizedBox(width: 10),
              ],
              Expanded(
                child: PrjField('Créditos por ano (estimativa)', c.estimate,
                    suffix: 'tCO₂e', keyboard: const TextInputType.numberWithOptions(decimal: true)),
              ),
            ],
          ),
          gap(),
        ],
        PrjField('Observações', c.notes, maxLines: 3, maxLength: 1000),
      ],
    );
  }
}
