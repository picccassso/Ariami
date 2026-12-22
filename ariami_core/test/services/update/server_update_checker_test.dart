import 'dart:convert';

import 'package:ariami_core/services/update/server_update_checker.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:test/test.dart';

void main() {
  test('compareSemver compares numeric major, minor, and patch versions', () {
    expect(compareSemver('5.6.0', '5.5.0'), greaterThan(0));
    expect(compareSemver('v5.6.0', '5.5.1+18'), greaterThan(0));
    expect(compareSemver('5.10.0', '5.9.0'), greaterThan(0));
    expect(compareSemver('5.5.0', '5.5.0'), 0);
    expect(compareSemver('5.4.9', '5.5.0'), lessThan(0));
    expect(compareSemver('unknown', '5.5.0'), 0);
  });

  group('ServerUpdateChecker', () {
    test('parses GitHub release and caches results within TTL', () async {
      var requests = 0;
      var currentTime = DateTime.utc(2026, 12, 22, 12);
      final client = MockClient((request) async {
        requests++;
        return http.Response(
          jsonEncode({
            'tag_name': 'v5.6.0',
            'html_url': 'https://github.com/picccassso/Ariami/releases/tag/v5.6.0',
            'draft': false,
            'prerelease': false,
          }),
          200,
        );
      });

      final checker = ServerUpdateChecker(
        client: client,
        now: () => currentTime,
      );

      final first = await checker.check(currentVersion: '5.5.0');
      final second = await checker.check(currentVersion: '5.5.0');

      expect(requests, 1);
      expect(first?.latestVersion, '5.6.0');
      expect(first?.updateAvailable, isTrue);
      expect(
        first?.releaseUrl,
        'https://github.com/picccassso/Ariami/releases/tag/v5.6.0',
      );
      expect(second, first);
    });

    test('falls back to R2 feed when GitHub fails or returns a prerelease',
        () async {
      final hitHosts = <String>[];
      final client = MockClient((request) async {
        hitHosts.add(request.url.host);
        if (request.url.host == 'api.github.com') {
          return http.Response('{"message":"rate limited"}', 403);
        }
        return http.Response(jsonEncode({'version': '5.6.1'}), 200);
      });

      final checker = ServerUpdateChecker(client: client);
      final info = await checker.check(currentVersion: '5.5.0');

      expect(hitHosts, ['api.github.com', 'updates.ariami.xyz']);
      expect(info?.latestVersion, '5.6.1');
      expect(info?.releaseUrl, kDefaultAriamiReleasesUrl);
      expect(info?.updateAvailable, isTrue);
    });

    test('skips draft and prerelease GitHub entries and returns null on failure',
        () async {
      final client = MockClient((request) async {
        if (request.url.host == 'api.github.com') {
          return http.Response(
            jsonEncode({'tag_name': 'v5.7.0-beta.1', 'prerelease': true}),
            200,
          );
        }
        return http.Response('unavailable', 503);
      });

      final checker = ServerUpdateChecker(client: client);
      expect(await checker.check(currentVersion: '5.5.0'), isNull);
    });
  });
}
