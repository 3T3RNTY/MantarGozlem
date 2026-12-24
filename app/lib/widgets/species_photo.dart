import 'package:material_ui/material_ui.dart';

import '../app/locale.dart';
import '../data/species.dart';

/// A bundled reference photo; a neutral placeholder when the photos weren't built into the app.
class SpeciesPhotoImage extends StatelessWidget {
  const SpeciesPhotoImage(this.photo, {super.key, this.width, this.height, this.fit});
  final SpeciesPhoto photo;
  final double? width;
  final double? height;
  final BoxFit? fit;

  @override
  Widget build(BuildContext context) => Image.asset(
    photo.asset,
    width: width,
    height: height,
    fit: fit ?? BoxFit.cover,
    cacheWidth: width == null ? null : (width! * MediaQuery.devicePixelRatioOf(context)).round(),
    errorBuilder: (context, _, _) => Container(
      width: width,
      height: height,
      color: Theme.of(context).colorScheme.surfaceContainerHighest,
      child: const Icon(Icons.image_not_supported_outlined),
    ),
  );
}

/// "Photo: author, licence" under a reference photo.
String photoCredit(BuildContext context, SpeciesPhoto photo) {
  final licence = photo.licence ?? '';
  return photo.author == null
      ? context.l10n.photoCreditNoAuthor(licence)
      : context.l10n.photoCredit(photo.author!, licence);
}
