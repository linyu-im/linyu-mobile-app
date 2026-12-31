import 'package:flutter/material.dart';
import 'package:linyu/features/moments/cover_tones.dart';
import 'package:linyu/ui/components.dart';
import 'package:linyu/ui/page_motion.dart';

/// Only mounted when a timeline has no custom cover, or its image failed.
class AvatarCover extends StatefulWidget {
  const AvatarCover({required this.url, required this.fallback, super.key});

  final String url;
  final Color fallback;

  static final _tones = CoverTones();

  static Future<void> prepare(String url) async {
    if (url.isNotEmpty) await _tones.resolve(NetworkImage(url));
  }

  @override
  State<AvatarCover> createState() => _AvatarCoverState();
}

class _AvatarCoverState extends State<AvatarCover> {
  Color? tone;

  @override
  void initState() {
    super.initState();
    _updateTone();
  }

  void _updateTone() {
    final url = widget.url;
    final image = NetworkImage(url);
    tone = url.isEmpty ? null : AvatarCover._tones.lookup(image);
    if (url.isEmpty || tone != null) return;
    afterPageEntrance(context, () async {
      if (widget.url != url) return;
      final color = await AvatarCover._tones.resolve(image);
      if (mounted && widget.url == url && color != null) setState(() => tone = color);
    });
  }

  @override
  void didUpdateWidget(AvatarCover oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.url != widget.url) _updateTone();
  }

  @override
  Widget build(BuildContext context) {
    final c = context.c;
    final base = HSLColor.fromColor(tone ?? widget.fallback);
    // A single low-chroma hue keeps white text readable even over warm portraits.
    Color tint(double saturation, double lightness) =>
        HSLColor.fromAHSL(1, base.hue, saturation, lightness).toColor();
    return AnimatedContainer(
      duration: const Duration(milliseconds: 380),
      curve: Curves.easeOut,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            tint(.26, c.dark ? .16 : .28),
            tint(.15, c.dark ? .24 : .365),
            tint(.09, c.dark ? .30 : .425),
          ],
        ),
      ),
    );
  }
}
