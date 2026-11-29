/// Where this package's fonts and art sit in the app bundle.
///
/// Both apps depend on `watchy_core` as a package: the desktop shell (htv-watchy/watchy-app) and the
/// phone app (htv-watchy/watchy-mobile). Flutter files a package's assets and fonts under
/// `packages/watchy_core/`, so those apps build with `--dart-define=WATCHY_ASSET_PACKAGE=watchy_core`,
/// which turns on the prefix below. Builds of this package on its own (`flutter test` in `core/`) leave
/// the define empty, so the assets keep their plain keys (`assets/public/...`, font family `PTSans`).
library;

const assetPackage = String.fromEnvironment('WATCHY_ASSET_PACKAGE');

/// `''` when `core/` builds on its own, `packages/<assetPackage>/` in the desktop and phone apps.
const assetPrefix = assetPackage == '' ? '' : 'packages/$assetPackage/';
