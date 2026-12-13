import 'package:flutter/foundation.dart';
import 'package:just_audio/just_audio.dart';

/// Plays bundled pronunciation recordings and UI sound effects.
///
/// [playing] holds the asset currently being spoken so buttons can animate.
class AudioService {
  // Created on first use so nothing touches the audio plugin until sound is needed.
  AudioPlayer? _voicePlayer;
  AudioPlayer? _effectsPlayer;
  AudioPlayer get _voice => _voicePlayer ??= AudioPlayer();
  AudioPlayer get _effects => _effectsPlayer ??= AudioPlayer();
  final ValueNotifier<String?> playing = ValueNotifier(null);
  double speed = 1.0;
  bool effectsEnabled = true;
  Map<String, String> sounds = const {};
  int _token = 0;

  Future<void> play(String asset, {double? rate}) async {
    if (asset.isEmpty) return;
    final token = ++_token;
    playing.value = asset;
    try {
      await _voice.stop();
      if (asset.startsWith('http://') || asset.startsWith('https://')) {
        await _voice.setUrl(asset);
      } else {
        await _voice.setAsset(asset);
      }
      await _voice.setSpeed(rate ?? speed);
      if (token != _token) return;
      // Completes when playback finishes or is stopped.
      await _voice.play();
    } catch (e) {
      debugPrint('Audio playback failed for $asset: $e');
    } finally {
      if (token == _token) playing.value = null;
    }
  }

  /// Plays the learner's own recording: a file path on phones, a blob URL on the web.
  Future<void> playRecording(String source) async {
    if (source.isEmpty) return;
    final token = ++_token;
    playing.value = source;
    try {
      await _voice.stop();
      if (kIsWeb || source.startsWith('blob:') || source.startsWith('http')) {
        await _voice.setUrl(source);
      } else {
        await _voice.setFilePath(source);
      }
      await _voice.setSpeed(1.0);
      if (token != _token) return;
      await _voice.play();
    } catch (e) {
      debugPrint('Could not play recording: $e');
    } finally {
      if (token == _token) playing.value = null;
    }
  }

  Future<void> stop() async {
    _token++;
    playing.value = null;
    try {
      await _voicePlayer?.stop();
    } catch (_) {}
  }

  Future<void> effect(String name) async {
    final asset = sounds[name];
    if (!effectsEnabled || asset == null) return;
    try {
      await _effects.setAsset(asset);
      await _effects.play();
    } catch (e) {
      debugPrint('Sound effect failed: $e');
    }
  }

  void dispose() {
    _voicePlayer?.dispose();
    _effectsPlayer?.dispose();
    playing.dispose();
  }
}
