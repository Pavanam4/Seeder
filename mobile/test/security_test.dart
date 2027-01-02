import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:seeder_player/services/logout_lock_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('LogoutLockService security regression tests', () {
    setUp(() {
      SharedPreferences.setMockInitialValues({});
    });

    test('stores salted v3 hash and rejects wrong keys', () async {
      final lock = LogoutLockService();
      const uid = 'google:testuser@example.com';

      await lock.setLogoutKey(uid, 'Secret123');
      final stored = await lock.getStoredHash(uid);
      expect(stored, isNotNull);
      expect(stored!.startsWith('v3:'), isTrue);
      expect(stored.split(':').length, 3);

      expect(await lock.verifyLogoutKey(uid, 'Secret123'), isTrue);
      expect(await lock.verifyLogoutKey(uid, 'WrongKey'), isFalse);
    });

    test('produces distinct hashes for identical keys due to random salt', () async {
      final lock = LogoutLockService();
      await lock.setLogoutKey('google:u1@example.com', 'SamePass');
      final h1 = await lock.getStoredHash('google:u1@example.com');

      await lock.setLogoutKey('google:u2@example.com', 'SamePass');
      final h2 = await lock.getStoredHash('google:u2@example.com');

      expect(h1, isNotNull);
      expect(h2, isNotNull);
      expect(h1, isNot(equals(h2)));
    });
  });
}
