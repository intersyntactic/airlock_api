import 'dart:convert';

import 'package:checked_json/checked_json.dart';
import 'package:is_airlock_api/is_airlock_api.dart';
import 'package:is_shapes/is_shapes.dart';
import 'package:is_shapes/testing.dart';
import 'package:test/test.dart';

void main() {
  final path = TrajectoryId.startedBy(fixtureEntryId('started root'));

  test('a waiting-to-start entry reads back as it was written', () {
    final back = WaitingToStart.fromJson(
      JsonObject.decode(jsonEncode(WaitingToStart(path).toJson())),
    );
    expect(back.trajectory, path);
    expect(WaitingToStart.kind, 'waiting-to-start');
  });

  test('a waiting-to-start entry is read strictly', () {
    for (final json in [
      null,
      'waiting-to-start',
      <String, Object?>{},
      {'trajectory': 'nope'},
      {'trajectory': 7},
      {'trajectory': path.hex, 'why': 'headroom'},
    ]) {
      expect(
        () => WaitingToStart.fromJson(JsonObject.decode(jsonEncode(json))),
        throwsFormatException,
        reason: '$json',
      );
    }
  });
}
