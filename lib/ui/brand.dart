import 'package:flutter/material.dart';

/// Shared by both native launch screens, account transitions and in-app branding.
class LinyuMark extends StatelessWidget {
  const LinyuMark({super.key, this.width = 112, this.tint});

  static const image = ExactAssetImage('assets/paper/linyu-mark.png');
  final double width;
  final Color? tint;

  @override
  Widget build(BuildContext context) => Image(
    image: image,
    width: width,
    height: width * 354 / 564,
    color: tint,
    filterQuality: FilterQuality.medium,
    excludeFromSemantics: true,
  );
}
