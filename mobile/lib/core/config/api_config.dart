/// Where the backend is, if there is one.
///
/// ## Why a build with no server still runs
///
/// The same reasoning as `AuthConfig`: a clone that cannot start until
/// someone stands up a Django server and a database is a clone nobody can
/// look at. With no `API_BASE_URL` compiled in, the transaction feature
/// falls back to the in-memory mock it was built against in Phase 05, and
/// the app says so where a user could otherwise mistake invented figures
/// for their own.
///
/// ```
/// flutter run --dart-define=API_BASE_URL=http://10.0.2.2:8000
/// ```
///
/// `10.0.2.2` is the host machine as seen from the Android emulator;
/// `localhost` there is the emulator itself. On a real phone it is the home
/// server's address. `docs/BACKEND_SETUP.md` has both.
///
/// ## Why plain HTTP is allowed, and only locally
///
/// A bearer token on an unencrypted connection is a token anyone on the
/// network can read and replay. The app therefore refuses a plain-HTTP base
/// URL unless it points at a loopback or private address — which covers
/// `10.0.2.2` and a home LAN during development, and refuses to ship a
/// release pointed at `http://example.com`. See [isTransportAcceptable].
library;

class ApiConfig {
  const ApiConfig({this.baseUrl = '', this.developmentToken = ''});

  static const ApiConfig fromEnvironment = ApiConfig(
    baseUrl: String.fromEnvironment('API_BASE_URL'),
    developmentToken: String.fromEnvironment('API_TOKEN'),
  );

  /// Scheme, host and optional port. No trailing slash, no path.
  final String baseUrl;

  /// A static bearer token, for development only.
  ///
  /// ## Why this exists
  ///
  /// The real credential is a Google ID token in the keystore, put there
  /// by signing in. A build running the mock sign-in has none — and that
  /// is the build anyone gets who has stood up the backend but not yet
  /// provisioned OAuth clients, which is the normal order of doing it.
  /// Without this, the one combination that cannot be tested is the
  /// backend, by the person who just installed it.
  ///
  /// It is used **only when the keystore is empty**, so a signed-in user
  /// always sends their own credential. It matches the static token the
  /// server takes for scripts (`LIFEPILOT_API_TOKEN`), which is off
  /// unless configured there too.
  ///
  /// It is not a production mechanism: a long-lived shared secret
  /// compiled into an APK cannot be revoked for one device and does not
  /// expire. `docs/BACKEND_SETUP.md` says so where someone might reach
  /// for it.
  final String developmentToken;

  bool get isConfigured => baseUrl.trim().isNotEmpty;

  /// The base, normalised: trailing slashes removed so joining a path
  /// cannot produce a double slash.
  String get normalizedBaseUrl {
    var value = baseUrl.trim();
    while (value.endsWith('/')) {
      value = value.substring(0, value.length - 1);
    }
    return value;
  }

  Uri? get uri => isConfigured ? Uri.tryParse(normalizedBaseUrl) : null;

  /// Whether the credential is safe to send to this address.
  ///
  /// HTTPS always is. Plain HTTP is only tolerated for an address that
  /// cannot leave the building: the emulator's host alias, loopback, and
  /// the three private IPv4 ranges. Anything else means a token travelling
  /// in clear text across a network somebody else can see, which is not a
  /// trade-off worth leaving to a configuration mistake.
  bool get isTransportAcceptable {
    final target = uri;
    if (target == null) return false;
    if (target.scheme == 'https') return true;
    if (target.scheme != 'http') return false;
    return isPrivateHost(target.host);
  }

  static bool isPrivateHost(String host) {
    if (host == 'localhost' || host == '::1') return true;

    final octets = host.split('.');
    if (octets.length != 4) return false;

    final numbers = <int>[];
    for (final octet in octets) {
      final value = int.tryParse(octet);
      if (value == null || value < 0 || value > 255) return false;
      numbers.add(value);
    }

    // 127.0.0.0/8 loopback, 10/8, 192.168/16, 172.16/12 private ranges.
    if (numbers[0] == 127) return true;
    if (numbers[0] == 10) return true;
    if (numbers[0] == 192 && numbers[1] == 168) return true;
    if (numbers[0] == 172 && numbers[1] >= 16 && numbers[1] <= 31) return true;

    return false;
  }

  /// Why this configuration cannot be used, or null when it can.
  ///
  /// Returned rather than thrown so the app can start, show the fallback,
  /// and say what is wrong — a build that crashes on a bad base URL tells
  /// the one person who could fix it the least.
  String? get problem {
    if (!isConfigured) return null;
    if (uri == null || !uri!.hasScheme || uri!.host.isEmpty) {
      return 'API_BASE_URL is not a valid address: $baseUrl';
    }
    if (!isTransportAcceptable) {
      return 'API_BASE_URL must use https outside a private network: $baseUrl';
    }
    return null;
  }

  /// Whether the app should talk to a server at all.
  bool get isUsable => isConfigured && problem == null;
}
