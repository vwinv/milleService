import 'dart:async';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_tts/flutter_tts.dart';
import 'package:google_navigation_flutter/google_navigation_flutter.dart'
    as navigation;
import 'package:shared_preferences/shared_preferences.dart';

enum NavigationVoiceLanguage {
  french('fr', 'Français'),
  english('en', 'English'),
  wolof('wo', 'Wolof'),
  pulaar('ff', 'Pulaar');

  const NavigationVoiceLanguage(this.code, this.label);

  final String code;
  final String label;

  /// Wolof et pulaar ne sont pas des langues de l'application :
  /// ils servent seulement au guidage vocal, avec des extraits audio.
  bool get usesBundledAudio =>
      this == NavigationVoiceLanguage.wolof ||
      this == NavigationVoiceLanguage.pulaar;

  String get audioFolder => code == 'ff' ? 'ff' : 'wo';

  static NavigationVoiceLanguage fromCode(String? code) {
    return values.firstWhere(
      (language) => language.code == code,
      orElse: () => NavigationVoiceLanguage.french,
    );
  }
}

class NavigationVoicePreference {
  NavigationVoicePreference._();

  static const _key = 'navigation_voice_language';

  static Future<NavigationVoiceLanguage?> load() async {
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString(_key);
    if (code == null || code.isEmpty) return null;
    return NavigationVoiceLanguage.fromCode(code);
  }

  static Future<void> save(NavigationVoiceLanguage language) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_key, language.code);
  }
}

/// Produit nos annonces à partir des événements virage-par-virage Google.
///
/// Google reste responsable du calcul et du recalcul du trajet, mais son audio
/// est coupé afin que la langue choisie dans Mille Services s'applique
/// immédiatement.
class NavigationVoiceGuidance {
  NavigationVoiceGuidance(this.language);

  final NavigationVoiceLanguage language;
  final FlutterTts _tts = FlutterTts();
  final AudioPlayer _audioPlayer = AudioPlayer();
  final Set<String> _spokenCues = {};
  bool enabled = true;

  Future<void> initialize() async {
    if (language.usesBundledAudio) {
      await _audioPlayer.setReleaseMode(ReleaseMode.stop);
      return;
    }
    await _tts.setLanguage(
      language == NavigationVoiceLanguage.french ? 'fr-FR' : 'en-US',
    );
    await _tts.setSpeechRate(0.48);
    await _tts.setVolume(1);
    await _tts.setPitch(1);
    await _tts.awaitSpeakCompletion(true);
  }

  void handle(navigation.NavInfo info) {
    if (!enabled || info.navState == navigation.NavState.stopped) return;
    final step = info.currentStep;
    if (step == null) return;

    final action = _actionFor(step.maneuver);
    final distance = info.distanceToCurrentStepMeters;
    final stage = action == _VoiceAction.destination
        ? _VoiceStage.now
        : _stageFor(distance);
    if (stage == null) return;

    final stepKey =
        '${step.stepNumber ?? step.maneuver.name}:${step.fullInstructions ?? ''}';
    final cueKey = '$stepKey:${stage.name}';
    if (!_spokenCues.add(cueKey)) return;

    unawaited(_speak(action, stage, step.simpleRoadName ?? step.fullRoadName));
  }

  /// Annonce « l’itinéraire est recalculé » après un changement de trajet Google.
  void announceRouteRecalculated() {
    if (!enabled) return;
    // Nouveau trajet : les consignes de manœuvre doivent pouvoir être rejouées.
    _spokenCues.clear();
    unawaited(_speakRouteRecalculated());
  }

  Future<void> _speakRouteRecalculated() async {
    if (!enabled) return;
    await stop();
    if (language.usesBundledAudio) {
      const assetPath = 'audio/navigation';
      final path =
          '$assetPath/${language.audioFolder}/recalculated.wav';
      try {
        await _audioPlayer.play(AssetSource(path));
      } catch (error, stack) {
        debugPrint(
          'Navigation voice asset failed ($path): $error\n$stack',
        );
      }
      return;
    }
    final text = language == NavigationVoiceLanguage.english
        ? 'The route has been recalculated.'
        : 'L’itinéraire est recalculé.';
    await _tts.speak(text);
  }

  _VoiceStage? _stageFor(int? distanceMeters) {
    if (distanceMeters == null) return null;
    if (distanceMeters <= 55) return _VoiceStage.now;
    if (distanceMeters <= 450) return _VoiceStage.soon;
    return null;
  }

  Future<void> _speak(
    _VoiceAction action,
    _VoiceStage stage,
    String? roadName,
  ) async {
    if (!enabled) return;
    await stop();
    if (language.usesBundledAudio) {
      final assetKey = action == _VoiceAction.destination
          ? 'arrival'
          : '${stage.name}_${action.name}';
      final assetPath =
          'audio/navigation/${language.audioFolder}/$assetKey.wav';
      try {
        await _audioPlayer.play(AssetSource(assetPath));
      } catch (error, stack) {
        // Une phrase absente ne doit jamais interrompre la navigation.
        debugPrint('Navigation voice asset failed ($assetPath): $error\n$stack');
      }
      return;
    }

    final text = _textFor(action, stage, roadName);
    await _tts.speak(text);
  }

  String _textFor(_VoiceAction action, _VoiceStage stage, String? roadName) {
    final road = (roadName ?? '').trim();
    if (language == NavigationVoiceLanguage.english) {
      final actionText = switch (action) {
        _VoiceAction.left => 'turn left',
        _VoiceAction.right => 'turn right',
        _VoiceAction.keepLeft => 'keep left',
        _VoiceAction.keepRight => 'keep right',
        _VoiceAction.straight => 'continue straight',
        _VoiceAction.roundabout => 'enter the roundabout and follow the route',
        _VoiceAction.uTurn => 'make a U-turn',
        _VoiceAction.destination => 'You have arrived at your destination',
      };
      if (action == _VoiceAction.destination) return actionText;
      final prefix = stage == _VoiceStage.soon ? 'Soon, ' : '';
      final suffix = road.isNotEmpty ? ' onto $road' : '';
      return '$prefix$actionText$suffix.';
    }

    final actionText = switch (action) {
      _VoiceAction.left => 'tournez à gauche',
      _VoiceAction.right => 'tournez à droite',
      _VoiceAction.keepLeft => 'restez sur la gauche',
      _VoiceAction.keepRight => 'restez sur la droite',
      _VoiceAction.straight => 'continuez tout droit',
      _VoiceAction.roundabout =>
        'entrez dans le rond-point et suivez l’itinéraire',
      _VoiceAction.uTurn => 'faites demi-tour',
      _VoiceAction.destination => 'Vous êtes arrivé à destination',
    };
    if (action == _VoiceAction.destination) return actionText;
    final prefix = stage == _VoiceStage.soon ? 'Bientôt, ' : '';
    final suffix = road.isNotEmpty ? ' sur $road' : '';
    return '$prefix$actionText$suffix.';
  }

  _VoiceAction _actionFor(navigation.Maneuver maneuver) {
    final name = maneuver.name.toLowerCase();
    if (name.startsWith('destination')) return _VoiceAction.destination;
    if (name.contains('uturn')) return _VoiceAction.uTurn;
    if (name.contains('roundabout')) return _VoiceAction.roundabout;
    if (name.contains('keepleft')) return _VoiceAction.keepLeft;
    if (name.contains('keepright')) return _VoiceAction.keepRight;
    if (name.contains('left')) return _VoiceAction.left;
    if (name.contains('right')) return _VoiceAction.right;
    return _VoiceAction.straight;
  }

  Future<void> stop() async {
    await _tts.stop();
    await _audioPlayer.stop();
  }

  Future<void> dispose() async {
    await stop();
    await _audioPlayer.dispose();
  }
}

enum _VoiceStage { soon, now }

enum _VoiceAction {
  left,
  right,
  keepLeft,
  keepRight,
  straight,
  roundabout,
  uTurn,
  destination,
}
