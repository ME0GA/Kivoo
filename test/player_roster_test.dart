import 'package:flutter_test/flutter_test.dart';
import 'package:kivoo/services/player_roster.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// KIVOO_ROSTER: the غمزة roster comes back after a cold start, and a list the
/// host emptied stays empty instead of being refilled from the account copy.
///
/// The Firestore half of PlayerRoster is deliberately not exercised here: a
/// test has no Firebase app, so those calls fail and are swallowed, which is
/// the behaviour the device copy has to survive.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  test('the names saved on the device come back on the next load', () async {
    const List<String> names = <String>['مي', 'سلمى', 'رامي', 'نور'];
    await PlayerRoster.save(PlayerRoster.ghamza, names);
    expect(await PlayerRoster.load(PlayerRoster.ghamza), names);
  });

  test('a list the host emptied stays empty', () async {
    await PlayerRoster.save(PlayerRoster.ghamza, <String>['مي', 'سلمى']);
    await PlayerRoster.save(PlayerRoster.ghamza, <String>[]);
    expect(await PlayerRoster.load(PlayerRoster.ghamza), isEmpty);
  });

  test('sanitize trims, drops repeats and blanks, and caps the table', () {
    expect(
      PlayerRoster.sanitize(<String>[' مي ', 'مي', '', 'نور']),
      <String>['مي', 'نور'],
    );
    final List<String> many = List<String>.generate(20, (int i) => 'لاعب$i');
    expect(PlayerRoster.sanitize(many).length, PlayerRoster.maxNames);
  });
}
