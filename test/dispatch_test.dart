import 'dart:convert';

import 'package:is_airlock_api/is_airlock_api.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:test/test.dart';

final pool = DriverPoolName.parse('file-driver-suit-1')!;
final run = UnitRun.parse('0123456789abcdef0123456789abcdef')!;

JsonObject throughText(JsonObject json) => JsonObject.decode(jsonEncode(json));

void main() {
  test("an untaken allow ends as NothingRan, its why the loop's text", () {
    expect(
      [for (final why in WhyAnUntakenAllowEnded.values) why.outcome.why],
      ['closed', 'expired'],
    );
    expect(WhyAnUntakenAllowEnded.expired.outcome, isA<NothingRan>());
  });

  test('a unit run is 32 lowercase hexadecimal digits', () {
    expect(UnitRun.parse('0123456789ABCDEF0123456789abcdef'), isNull);
    expect(UnitRun.parse('0123456789abcdef'), isNull);
    expect(UnitRun.parse(run.id), run);
  });

  test('serving and stopped read back as written', () {
    final serving = DriverPoolServing.fromJson(
      throughText(DriverPoolServing(pool: pool, run: run).toJson()),
    );
    expect((serving.pool, serving.run), (pool, run));
    final stopped = DriverPoolStopped.fromJson(
      throughText(
        DriverPoolStopped(
          pool: pool,
          run: run,
          result: ServiceResult.exitCode,
        ).toJson(),
      ),
    );
    expect(
      (stopped.pool, stopped.run, stopped.result),
      (pool, run, ServiceResult.exitCode),
    );
    expect(
      DriverPoolStopped(
        pool: pool,
        run: run,
        result: ServiceResult.oomKill,
      ).toJson()['result'],
      'oom-kill',
    );
  });

  test('serving and stopped are read strictly, naming the part', () {
    for (final (json, said) in [
      ({'pool': 'a pool', 'run': run.id}, 'serving.pool'),
      ({'pool': pool.name, 'run': 'x'}, 'serving.run'),
      ({'pool': pool.name, 'run': run.id, 'suit': 'suit-1'}, 'serving'),
    ]) {
      expect(
        () => DriverPoolServing.fromJson(JsonObject.of(json)),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            startsWith(said),
          ),
        ),
      );
    }
    expect(
      () => DriverPoolStopped.fromJson(
        JsonObject.of({'pool': pool.name, 'run': run.id, 'result': 'crashed'}),
      ),
      throwsA(
        isA<FormatException>().having(
          (e) => e.message,
          'message',
          startsWith('stopped.result'),
        ),
      ),
    );
  });
}
