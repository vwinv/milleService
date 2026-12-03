import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';

/// Utilitaires pour fermer le clavier lorsqu'on tape en dehors d'un champ.
abstract final class KeyboardDismiss {
  static void unfocus(BuildContext context) {
    final current = FocusManager.instance.primaryFocus;
    if (current != null && current.hasFocus) {
      current.unfocus();
    }
  }
}

/// Scroll behavior app (Material 3, souris + touch).
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  Set<PointerDeviceKind> get dragDevices => {
        PointerDeviceKind.touch,
        PointerDeviceKind.mouse,
        PointerDeviceKind.stylus,
        PointerDeviceKind.trackpad,
      };
}

/// Marque la liste d'adresses pour que le tap ne ferme pas le clavier avant la sélection.
const kAddressSuggestionMeta = 'address-suggestion';

/// Enveloppe l'app : ferme le clavier si le tap n'est pas sur un champ de saisie.
class KeyboardDismissOnTap extends StatelessWidget {
  const KeyboardDismissOnTap({super.key, required this.child});

  final Widget child;

  /// Ne pas fermer si le tap vise le champ ou une suggestion d'adresse.
  static bool _tapKeepsFocus(HitTestResult result) {
    for (final HitTestEntry entry in result.path) {
      final target = entry.target;
      if (target is RenderEditable) return true;
      if (target is RenderMetaData && target.metaData == kAddressSuggestionMeta) {
        return true;
      }
    }
    return false;
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (PointerDownEvent event) {
        final focus = FocusManager.instance.primaryFocus;
        if (focus == null || !focus.hasFocus) return;

        final hitTest = HitTestResult();
        final view = View.of(context);
        WidgetsBinding.instance.hitTestInView(
          hitTest,
          event.position,
          view.viewId,
        );
        if (!_tapKeepsFocus(hitTest)) {
          focus.unfocus();
        }
      },
      child: child,
    );
  }
}

/// [SingleChildScrollView] avec fermeture du clavier au tap sur la zone vide.
class KeyboardDismissScrollView extends StatelessWidget {
  const KeyboardDismissScrollView({
    super.key,
    required this.child,
    this.padding,
    this.controller,
    this.physics,
  });

  final Widget child;
  final EdgeInsetsGeometry? padding;
  final ScrollController? controller;
  final ScrollPhysics? physics;

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: padding,
      controller: controller,
      physics: physics,
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      child: GestureDetector(
        onTap: () => KeyboardDismiss.unfocus(context),
        behavior: HitTestBehavior.translucent,
        child: child,
      ),
    );
  }
}
