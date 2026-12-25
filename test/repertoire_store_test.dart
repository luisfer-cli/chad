import 'package:chad/services/repertoire_store.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('guarda repertorios por bando y programa los repasos', () async {
    final store = RepertoireStore();
    final now = DateTime.utc(2025, 1, 1);
    expect(await store.add('1. e4 *', 'white', now: now), isTrue);
    expect(await store.add('1. e4 *', 'white', now: now), isFalse);
    expect(await store.add('1. e4 *', 'black', now: now), isTrue);
    final first = (await store.all()).first;
    await store.grade(first.id, remembered: true, now: now);
    expect((await store.all()).first.due, now.add(const Duration(days: 1)));
    await store.grade(first.id, remembered: true, now: now);
    expect((await store.all()).first.intervalDays, 3);
    await store.grade(first.id, remembered: false, now: now);
    expect((await store.all()).first.intervalDays, 1);
    await store.remove(first.id);
    expect(await store.all(), hasLength(1));
  });
}
