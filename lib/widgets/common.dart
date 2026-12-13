import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/app_theme.dart';
import '../services/audio_service.dart';

/// Asset image with a graceful placeholder when the item has no picture.
class MediaImage extends StatelessWidget {
  final String asset;
  final BoxFit fit;
  final IconData fallbackIcon;
  final Color? fallbackColor;
  const MediaImage(this.asset, {super.key, this.fit = BoxFit.cover, this.fallbackIcon = Icons.image_outlined, this.fallbackColor});

  @override
  Widget build(BuildContext context) {
    final placeholder = Container(
      color: (fallbackColor ?? context.colors.primary).withValues(alpha: .10),
      alignment: Alignment.center,
      child: Icon(fallbackIcon, color: fallbackColor ?? context.colors.primary, size: 28),
    );
    if (asset.isEmpty) return placeholder;
    if (asset.startsWith('http://') || asset.startsWith('https://')) {
      return Image.network(asset, fit: fit, errorBuilder: (_, __, ___) => placeholder, gaplessPlayback: true);
    }
    return Image.asset(asset, fit: fit, errorBuilder: (_, __, ___) => placeholder, gaplessPlayback: true);
  }
}

/// Round play button that pulses while its recording is playing.
class AudioButton extends StatelessWidget {
  final String asset;
  final double size;
  final double? rate;
  final IconData icon;
  final Color? color;
  final String? tooltip;

  /// True when [asset] is the learner's own recording rather than a bundled file.
  final bool recording;
  const AudioButton(this.asset,
      {super.key, this.size = 44, this.rate, this.icon = Icons.volume_up_rounded, this.color, this.tooltip, this.recording = false});

  @override
  Widget build(BuildContext context) {
    final audio = context.read<AudioService>();
    final c = color ?? context.colors.primary;
    return ValueListenableBuilder<String?>(
      valueListenable: audio.playing,
      builder: (context, playing, _) {
        final active = playing == asset && asset.isNotEmpty;
        return Tooltip(
          message: tooltip ?? 'Play',
          child: Material(
            color: active ? c : c.withValues(alpha: .12),
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: asset.isEmpty
                  ? null
                  : () => active
                      ? audio.stop()
                      : recording
                          ? audio.playRecording(asset)
                          : audio.play(asset, rate: rate),
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                width: size,
                height: size,
                alignment: Alignment.center,
                child: Icon(active ? Icons.graphic_eq_rounded : icon, color: active ? Colors.white : c, size: size * .5),
              ),
            ),
          ),
        );
      },
    );
  }
}

class StatCard extends StatelessWidget {
  final String label;
  final String value;
  final IconData icon;
  final Color? color;
  const StatCard({super.key, required this.label, required this.value, required this.icon, this.color});

  @override
  Widget build(BuildContext context) {
    final c = color ?? context.colors.primary;
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Row(children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(color: c.withValues(alpha: .12), borderRadius: BorderRadius.circular(12)),
            child: Icon(icon, size: 22, color: c),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(value, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w800), maxLines: 1, overflow: TextOverflow.ellipsis),
              Text(label, style: TextStyle(color: context.colors.onSurfaceVariant, fontSize: 12), maxLines: 1, overflow: TextOverflow.ellipsis),
            ]),
          ),
        ]),
      ),
    );
  }
}

class SectionHeader extends StatelessWidget {
  final String title;
  final String? action;
  final VoidCallback? onAction;
  const SectionHeader(this.title, {super.key, this.action, this.onAction});

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 24, bottom: 10),
        child: Row(children: [
          Expanded(child: Text(title, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800))),
          if (action != null) TextButton(onPressed: onAction, child: Text(action!)),
        ]),
      );
}

class ProgressRing extends StatelessWidget {
  final double value;
  final double size;
  final Widget child;
  final Color? color;
  final double stroke;
  const ProgressRing({super.key, required this.value, required this.child, this.size = 64, this.color, this.stroke = 7});

  @override
  Widget build(BuildContext context) => SizedBox(
        width: size,
        height: size,
        child: Stack(fit: StackFit.expand, children: [
          CircularProgressIndicator(
            value: value.clamp(0, 1),
            strokeWidth: stroke,
            strokeCap: StrokeCap.round,
            color: color ?? context.colors.primary,
            backgroundColor: (color ?? context.colors.primary).withValues(alpha: .15),
          ),
          Center(child: child),
        ]),
      );
}

class EmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String message;
  final Widget? action;
  const EmptyState({super.key, required this.icon, required this.title, required this.message, this.action});

  @override
  Widget build(BuildContext context) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Icon(icon, size: 56, color: context.colors.primary.withValues(alpha: .5)),
            const SizedBox(height: 16),
            Text(title, style: context.text.titleMedium?.copyWith(fontWeight: FontWeight.w800), textAlign: TextAlign.center),
            const SizedBox(height: 6),
            Text(message, textAlign: TextAlign.center, style: TextStyle(color: context.colors.onSurfaceVariant)),
            if (action != null) ...[const SizedBox(height: 20), action!],
          ]),
        ),
      );
}
