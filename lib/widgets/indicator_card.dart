// lib/widgets/indicator_card.dart (COM CORES CORRIGIDAS)

import 'package:flutter/material.dart';
import 'package:flutter_spinkit/flutter_spinkit.dart';
import 'package:google_fonts/google_fonts.dart';

class IndicatorCard extends StatelessWidget {
  final String title;
  final Widget valueWidget;
  final IconData icon;
  final Color accentColor;
  final Widget? actionButton;
  final bool isLoading;

  /// Quando informado, o card inteiro é clicável (abre o detalhe do indicador).
  final VoidCallback? onTap;

  const IndicatorCard({
    super.key,
    required this.title,
    required this.valueWidget,
    required this.icon,
    required this.accentColor,
    this.actionButton,
    this.isLoading = false,
    this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    // MUDANÇA: O Card agora tem um Container com gradiente para o fundo
    return Card(
      color: Colors.transparent, // Cor do Card fica transparente
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
      ),
      elevation: 4,
      clipBehavior: Clip.antiAlias,
      child: Container(
        decoration: BoxDecoration(
          // O gradiente usa a accentColor para o preenchimento
          gradient: LinearGradient(
            colors: [
              accentColor.withValues(alpha: 0.4),
              accentColor.withValues(alpha: 0.1),
              Colors.grey[900]!.withValues(alpha: 0.3)
            ],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
          border:
              Border.all(color: accentColor.withValues(alpha: 0.8), width: 1.5),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(icon, color: accentColor, size: 20),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      title,
                      style: GoogleFonts.rajdhani(
                        color: accentColor,
                        fontWeight: FontWeight.bold,
                        fontSize: 13,
                      ),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (onTap != null)
                    Icon(Icons.chevron_right,
                        color: accentColor.withValues(alpha: 0.9), size: 18),
                ],
              ),
              Expanded(
                child: Align(
                  alignment: Alignment.centerLeft,
                  child: isLoading
                      ? const Center(
                          child: SpinKitFadingCircle(
                              color: Colors.white, size: 26))
                      : FittedBox(
                          fit: BoxFit.scaleDown,
                          alignment: Alignment.centerLeft,
                          child: valueWidget,
                        ),
                ),
              ),
              if (actionButton != null) ...[
                const SizedBox(height: 2),
                Align(
                  alignment: Alignment.center,
                  child: actionButton!,
                )
              ],
            ],
          ),
            ),
          ),
        ),
      ),
    );
  }
}
