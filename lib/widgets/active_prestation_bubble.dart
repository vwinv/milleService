import 'package:flutter/material.dart';
import 'package:milleservices/models/prestation.dart';
import 'package:milleservices/navigation/app_navigation.dart';
import 'package:milleservices/services/utilities.dart';

/// Groupe de raccourcis flottants vers les prestations à traiter.
class ActivePrestationsBubbles extends StatelessWidget {
  const ActivePrestationsBubbles({
    super.key,
    required this.prestations,
    required this.isPrestataire,
  });

  final List<Prestation> prestations;
  final bool isPrestataire;

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        for (var i = 0; i < prestations.length; i++) ...[
          ActivePrestationBubble(
            prestation: prestations[i],
            isPrestataire: isPrestataire,
          ),
          if (i < prestations.length - 1) const SizedBox(height: 7),
        ],
      ],
    );
  }
}

/// Place réellement les bulles sous l'AppBar et contre le bord droit.
/// Contrairement à Transform, la zone tactile suit leur position.
class ActivePrestationsFabLocation extends FloatingActionButtonLocation {
  const ActivePrestationsFabLocation();

  @override
  Offset getOffset(ScaffoldPrelayoutGeometry scaffoldGeometry) {
    return Offset(
      scaffoldGeometry.scaffoldSize.width -
          scaffoldGeometry.floatingActionButtonSize.width,
      scaffoldGeometry.contentTop + 8,
    );
  }
}

/// Une bulle dont la couleur représente l'étape de la prestation.
class ActivePrestationBubble extends StatelessWidget {
  const ActivePrestationBubble({
    super.key,
    required this.prestation,
    required this.isPrestataire,
  });

  final Prestation prestation;
  final bool isPrestataire;

  @override
  Widget build(BuildContext context) {
    final isWaiting = prestation.isEnAttente;
    final isCompleted = prestation.isTerminee && !prestation.isPayee;
    final dotColor = isWaiting
        ? Utilities().colorBlue
        : isCompleted
        ? const Color(0xFF3FC823)
        : const Color(0xFFE53935);
    final status = isWaiting
        ? 'En attente'
        : isCompleted
        ? 'Terminée · à payer'
        : 'En cours';
    final service = prestation.service?.libelle?.trim() ?? '';
    final label = service.isEmpty ? status : '$status · $service';

    return Material(
      color: const Color(0xFFE5E7EB),
      elevation: 4,
      borderRadius: BorderRadius.circular(999),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          if (isPrestataire && prestation.isEnAttente) {
            AppNavigation.pushPrestataireConfirmPrestation(context, prestation);
          } else if (isPrestataire) {
            AppNavigation.pushPrestatairePrestation(context, prestation);
          } else {
            AppNavigation.pushParticulierPrestation(context, prestation);
          }
        },
        child: SizedBox(
          height: 38,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 13),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                _BlinkingStatusDot(color: dotColor),
                const SizedBox(width: 8),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 190),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: Utilities().colorBlueDark,
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BlinkingStatusDot extends StatefulWidget {
  const _BlinkingStatusDot({required this.color});

  final Color color;

  @override
  State<_BlinkingStatusDot> createState() => _BlinkingStatusDotState();
}

class _BlinkingStatusDotState extends State<_BlinkingStatusDot>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 700),
      lowerBound: 0.25,
      upperBound: 1,
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return FadeTransition(
      opacity: _controller,
      child: Container(
        width: 8,
        height: 8,
        decoration: BoxDecoration(
          color: widget.color,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 1.5),
        ),
      ),
    );
  }
}
