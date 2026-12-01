/// Environment switch + the single source of truth for the server URL and
/// the web-app address.
///
/// Build with `--dart-define=KIVOO_ENV=dev|staging|prod` (default `prod`).
/// The default production URLs never change: an environment only picks a
/// different host when its own `--dart-define` override is supplied, so a
/// plain `flutter run` / `flutter build` always talks to production.
///
///   * `KIVOO_SERVER_URL` overrides the game-server URL for any environment
///     (local testing: `http://192.168.x.x:3000`).
///   * `KIVOO_DEV_SERVER_URL` / `KIVOO_STAGING_SERVER_URL` are the per-env
///     server URLs. They default to the production URL because no dev or
///     staging server host exists yet — set them when those hosts exist.
///   * `KIVOO_WEB_URL` overrides the app-links host for any environment
///     (local testing: `http://localhost:8080`). `dev` defaults to
///     `http://localhost:8080`; `staging` has no host yet and falls back to
///     the production web app.
class KivooEnv {
  KivooEnv._();

  /// `dev`, `staging` or `prod` (default). Anything else behaves as `prod`.
  static const String environment = String.fromEnvironment(
    'KIVOO_ENV',
    defaultValue: 'prod',
  );

  static const String prodServerUrl =
      'https://megaserver-production.up.railway.app';

  static const String prodWebBase = 'https://kivoo-kivoo.web.app';

  /// The game-server URL for the current environment.
  static String get serverUrl {
    const override = String.fromEnvironment('KIVOO_SERVER_URL');
    if (override.isNotEmpty) return override;
    switch (environment) {
      case 'dev':
        const devUrl = String.fromEnvironment('KIVOO_DEV_SERVER_URL');
        return devUrl.isNotEmpty ? devUrl : prodServerUrl;
      case 'staging':
        const stagingUrl = String.fromEnvironment('KIVOO_STAGING_SERVER_URL');
        return stagingUrl.isNotEmpty ? stagingUrl : prodServerUrl;
      default:
        return prodServerUrl;
    }
  }

  /// The web-app address invite/profile links point at.
  static String get webBase {
    const override = String.fromEnvironment('KIVOO_WEB_URL');
    if (override.isNotEmpty) return override;
    switch (environment) {
      case 'dev':
        return 'http://localhost:8080';
      case 'staging':
        const stagingWeb = String.fromEnvironment('KIVOO_STAGING_WEB_URL');
        return stagingWeb.isNotEmpty ? stagingWeb : prodWebBase;
      default:
        return prodWebBase;
    }
  }
}
