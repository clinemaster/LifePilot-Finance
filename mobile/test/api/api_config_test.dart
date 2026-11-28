import 'package:flutter_test/flutter_test.dart';
import 'package:lifepilot_finance/core/config/api_config.dart';

void main() {
  group('whether there is a server', () {
    test('a clone with nothing configured has none', () {
      expect(const ApiConfig().isConfigured, isFalse);
      expect(const ApiConfig().isUsable, isFalse);
    });

    test('a configured https address is usable', () {
      const config = ApiConfig(baseUrl: 'https://ledger.example');

      expect(config.isConfigured, isTrue);
      expect(config.isUsable, isTrue);
      expect(config.problem, isNull);
    });

    test('trailing slashes are trimmed so paths do not double up', () {
      expect(
        const ApiConfig(baseUrl: 'https://ledger.example//').normalizedBaseUrl,
        'https://ledger.example',
      );
    });
  });

  group('what the credential may be sent over', () {
    test('https, anywhere', () {
      expect(
        const ApiConfig(baseUrl: 'https://ledger.example').isTransportAcceptable,
        isTrue,
      );
    });

    test('plain http to the emulator host, because it cannot leave the machine', () {
      // 10.0.2.2 is the development machine as seen from the Android
      // emulator, which is the first address anyone building this uses.
      expect(
        const ApiConfig(baseUrl: 'http://10.0.2.2:8000').isTransportAcceptable,
        isTrue,
      );
    });

    test('plain http on a home network', () {
      for (final host in [
        'http://192.168.1.10:8000',
        'http://172.16.4.2',
        'http://127.0.0.1:8000',
        'http://localhost:8000',
      ]) {
        expect(
          ApiConfig(baseUrl: host).isTransportAcceptable,
          isTrue,
          reason: '$host is private',
        );
      }
    });

    test('never plain http to the internet', () {
      // A bearer token on an unencrypted connection is a token anyone on
      // the path can read and replay. This is the one configuration
      // mistake that would quietly hand someone the whole ledger.
      const config = ApiConfig(baseUrl: 'http://ledger.example');

      expect(config.isTransportAcceptable, isFalse);
      expect(config.isUsable, isFalse);
      expect(config.problem, contains('https'));
    });

    test('a public address that merely looks private is refused', () {
      expect(
        const ApiConfig(baseUrl: 'http://172.32.0.1').isTransportAcceptable,
        isFalse,
      );
      expect(
        const ApiConfig(baseUrl: 'http://11.0.0.1').isTransportAcceptable,
        isFalse,
      );
    });

    test('a scheme that is not http at all is refused', () {
      expect(
        const ApiConfig(baseUrl: 'ftp://ledger.example').isTransportAcceptable,
        isFalse,
      );
    });
  });

  group('a base url that is not an address', () {
    test('is reported rather than crashing the app', () {
      // Returned, not thrown: a build that crashes on a bad define tells
      // the one person who could fix it the least.
      const config = ApiConfig(baseUrl: 'ledger.example');

      expect(config.isUsable, isFalse);
      expect(config.problem, isNotNull);
    });
  });
}
