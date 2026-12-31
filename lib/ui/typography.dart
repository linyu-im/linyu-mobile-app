import 'package:flutter/services.dart';

const normalFamily = 'MiSans';
const _mediumFace = 'MiSansMedium';
String _mediumFamily = normalFamily;
String get mediumFamily => _mediumFamily;
bool _hasCustomFont = false;
bool get hasCustomFont => _hasCustomFont;

// Register the optional static faces separately. The Medium face in some
// MiSans releases has an OS/2 weight below 400, so matching by weight alone
// can select Normal for both body copy and captions.
Future<void> loadTypography() async {
  final manifest = await AssetManifest.loadFromAssetBundle(rootBundle);
  final assets = manifest.listAssets();
  const faces = {
    normalFamily: 'assets/typography/MiSans-Normal.ttf',
    _mediumFace: 'assets/typography/MiSans-Medium.ttf',
  };
  await Future.wait([
    for (final face in faces.entries)
      if (assets.contains(face.value))
        (FontLoader(face.key)..addFont(rootBundle.load(face.value))).load(),
  ]);
  _mediumFamily = assets.contains(faces[_mediumFace]) ? _mediumFace : normalFamily;
  _hasCustomFont = faces.values.any(assets.contains);
}
