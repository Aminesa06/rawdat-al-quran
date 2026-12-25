import 'package:flutter_test/flutter_test.dart';
import 'package:rawdat_al_quran/features/dashboard/presentation/role_home_providers.dart';

void main() {
  test('home refresh creates one seven-day query per group', () {
    final queries = roleHomeSessionQueries(
      ['group-1', 'group-2'],
      DateTime(2025, 3, 12, 18),
    );

    expect(queries, hasLength(2));
    expect(queries.first.groupId, 'group-1');
    expect(queries.first.fromDate, DateTime(2025, 3, 12));
    expect(queries.first.toDate, DateTime(2025, 3, 18));
    expect(queries.last.groupId, 'group-2');
  });
}
