/// Where this package's fonts and art sit in the app bundle.
///
/// The desktop runners in this repo build `watchy_mac` as the app itself, so its assets keep their
/// plain keys (`assets/public/...`, font family `PTSans`). The phone app (htv-watchy/watchy-mobile)
/// depends on `watchy_mac` as a package, and Flutter files a package's assets and fonts under
/// `packages/watchy_mac/`. That app builds with `--dart-define=WATCHY_ASSET_PACKAGE=watchy_mac`
/// (its `defines.json`), which turns on the prefix below.
library;

const assetPackage = String.fromEnvironment('WATCHY_ASSET_PACKAGE');

/// `''` in this repo's builds, `packages/<assetPackage>/` in the phone app.
const assetPrefix = assetPackage == '' ? '' : 'packages/$assetPackage/';
