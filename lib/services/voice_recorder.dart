import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';

/// Records the learner's voice for Listen & repeat.
///
/// On phones the take is a temporary file; on the website it is a blob URL.
/// Only the latest take is kept, and it never leaves the device.
class VoiceRecorder {
  AudioRecorder? _recorder;
  AudioRecorder get _r => _recorder ??= AudioRecorder();

  /// Asks for microphone access if needed. Returns false when refused.
  Future<bool> ensurePermission() async {
    try {
      return await _r.hasPermission();
    } catch (e) {
      debugPrint('Microphone unavailable: $e');
      return false;
    }
  }

  Future<bool> start() async {
    try {
      if (await _r.isRecording()) await _r.stop();
      final encoder = await _encoder();
      final path = kIsWeb ? '' : '${(await getTemporaryDirectory()).path}/kirikeni_take.${encoder == AudioEncoder.wav ? 'wav' : 'm4a'}';
      await _r.start(RecordConfig(encoder: encoder, numChannels: 1), path: path);
      return true;
    } catch (e) {
      debugPrint('Recording failed to start: $e');
      return false;
    }
  }

  /// Stops recording and returns the take's path or URL.
  Future<String?> stop() async {
    try {
      return await _r.stop();
    } catch (e) {
      debugPrint('Recording failed to stop: $e');
      return null;
    }
  }

  Future<AudioEncoder> _encoder() async {
    for (final e in kIsWeb ? [AudioEncoder.opus, AudioEncoder.wav] : [AudioEncoder.aacLc, AudioEncoder.wav]) {
      if (await _r.isEncoderSupported(e)) return e;
    }
    return AudioEncoder.wav;
  }

  void dispose() => _recorder?.dispose();
}
