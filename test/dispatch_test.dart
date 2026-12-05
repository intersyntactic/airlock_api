import 'dart:convert';
import 'dart:typed_data';

import 'package:is_airlock_api/is_airlock_api.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_pool_user_vocabulary/is_pool_user_vocabulary.dart' show Suit;
import 'package:is_program_request_vocabulary/is_program_request_vocabulary.dart';
import 'package:test/test.dart';

final webPool = DriverPoolName.parse('web-driver')!;
final suit3 = Suit.parse('suit-3')!;
final run = UnitRun.parse('0123456789abcdef0123456789abcdef')!;

JsonObject throughText(JsonObject json) => JsonObject.decode(jsonEncode(json));

Matcher refusedAt(String part) => throwsA(
  isA<FormatException>().having((e) => e.message, 'message', startsWith(part)),
);

void main() {
  test("an untaken allow ends as NothingRan, its why the loop's text", () {
    expect(
      [for (final why in WhyAnUntakenAllowEnded.values) why.outcome.why],
      ['closed', 'expired'],
    );
    expect(WhyAnUntakenAllowEnded.expired.outcome, isA<NothingRan>());
  });

  test('a unit run is 32 lowercase hexadecimal digits, read from '
      'INVOCATION_ID', () {
    expect(UnitRun.parse('0123456789ABCDEF0123456789abcdef'), isNull);
    expect(UnitRun.parse('0123456789abcdef'), isNull);
    expect(UnitRun.parse(run.id), run);
    expect(UnitRun.fromEnvironment({'INVOCATION_ID': run.id}), run);
    expect(UnitRun.fromEnvironment({}), isNull);
    expect(UnitRun.fromEnvironment({'INVOCATION_ID': 'not one'}), isNull);
  });

  test("a suit's program and file pools are named once, and the program "
      'pool reads back to its suit', () {
    expect(programPoolOf(suit3).name, 'program-driver-suit-3');
    expect(filePoolOf(suit3).name, 'file-driver-suit-3');
    expect(suitOfProgramPool(programPoolOf(suit3))?.name, 'suit-3');
    expect(suitOfProgramPool(webPool), isNull);
    expect(suitOfProgramPool(filePoolOf(suit3)), isNull);
  });

  test('serving reads back as written, the pool only from its line', () {
    final plain = DriverPoolServing.fromJson(
      webPool,
      throughText(PoolServing.of(webPool, run)!.toJson()),
    );
    expect(plain, isA<PoolServing>());
    expect((plain.pool, plain.run), (webPool, run));

    final git = ProgramName.parse('git')!;
    final program = DriverPoolServing.fromJson(
      programPoolOf(suit3),
      throughText(
        ProgramPoolServing(
          suit: suit3,
          run: run,
          installedPrograms: {git},
        ).toJson(),
      ),
    );
    final served = program as ProgramPoolServing; // cast-ok: written as one
    expect(served.suit.name, 'suit-3');
    expect(served.installedPrograms, [git]);
    expect(program.pool, programPoolOf(suit3));
    expect(
      ProgramPoolServing(
        suit: suit3,
        run: run,
        installedPrograms: {git},
      ).toJson().containsKey('suit'),
      isFalse,
    );
  });

  test("a suit's program pool serves only with its installed programs, "
      'chosen by the pool line alone', () {
    expect(PoolServing.of(programPoolOf(suit3), run), isNull);
    expect(
      () => DriverPoolServing.fromJson(
        programPoolOf(suit3),
        JsonObject.of({'run': run.id}),
      ),
      refusedAt('serving'),
    );
    final none = DriverPoolServing.fromJson(
      programPoolOf(suit3),
      JsonObject.of({'run': run.id, 'installedPrograms': <String>[]}),
    );
    expect(
      (none as ProgramPoolServing).installedPrograms,
      isEmpty,
    ); // cast-ok: a program pool
  });

  test('installed programs are kept once each, sorted and frozen', () {
    final [git, dart, ls] = [
      for (final n in ['git', 'dart', 'ls']) ProgramName.parse(n)!,
    ];
    final given = {git, dart};
    final serving = ProgramPoolServing(
      suit: suit3,
      run: run,
      installedPrograms: [...given, git],
    );
    given.add(ls);
    expect(
      [for (final p in serving.installedPrograms) p.value],
      ['dart', 'git'],
    );
    expect(() => serving.installedPrograms.add(ls), throwsUnsupportedError);
    expect(serving.toJson()['installedPrograms'], ['dart', 'git']);
  });

  test("serving and stopped are written as is_logbook_format's pool line, "
      'then one line of JSON, and read back the same way', () {
    final git = ProgramName.parse('git')!;
    final serving = ProgramPoolServing(
      suit: suit3,
      run: run,
      installedPrograms: {git},
    );
    final body = serving.toEntryBody();
    expect(
      utf8.decode(body),
      'pool program-driver-suit-3\n'
      '{"run":"${run.id}","installedPrograms":["git"]}\n',
    );
    final back = DriverPoolServing.fromEntryBody(
      body,
    ) as ProgramPoolServing; // cast-ok: written as one
    expect((back.suit.name, back.run), ('suit-3', run));

    final stopped = DriverPoolStopped(
      pool: webPool,
      run: run,
      result: ServiceResult.parse('success')!,
    );
    final stoppedBack = DriverPoolStopped.fromEntryBody(stopped.toEntryBody());
    expect((stoppedBack.pool, stoppedBack.run), (webPool, run));
    expect(DriverPoolServing.kind, 'driver-pool-serving');
    expect(DriverPoolStopped.kind, 'driver-pool-stopped');

    for (final (why, bad) in [
      ('no pool line', '{"run":"${run.id}"}\n'),
      ('two lines', 'pool web-driver\n{"run":"${run.id}"}\n{}\n'),
      ('no newline', 'pool web-driver\n{"run":"${run.id}"}'),
      (
        'programs under a pool no suit has',
        'pool web-driver\n{"run":"${run.id}","installedPrograms":[]}\n',
      ),
    ]) {
      expect(
        () => DriverPoolServing.fromEntryBody(
          Uint8List.fromList(utf8.encode(bad)),
        ),
        throwsFormatException,
        reason: why,
      );
    }
  });

  test('a body whose JSON line is not JSON is refused, naming the entry', () {
    expect(
      () => DriverPoolServing.fromEntryBody(
        Uint8List.fromList(utf8.encode('pool web-driver\n{not json\n')),
      ),
      refusedAt('serving: not a JSON object'),
    );
  });

  test('serving is read strictly, naming the part', () {
    expect(
      () => DriverPoolServing.fromJson(
        webPool,
        JsonObject.of({'run': run.id, 'pool': 'web-driver'}),
      ),
      refusedAt('serving'),
    );
    expect(
      () => DriverPoolServing.fromJson(webPool, JsonObject.of({'run': 'x'})),
      refusedAt('serving.run'),
    );
    expect(
      () => DriverPoolServing.fromJson(
        webPool,
        JsonObject.of({
          'run': run.id,
          'installedPrograms': ['git'],
        }),
      ),
      refusedAt('serving: unexpected (installedPrograms)'),
    );
  });

  test("stopped reads back as written, and a result systemd adds later "
      'still reads', () {
    final stopped = DriverPoolStopped.fromJson(
      webPool,
      throughText(
        DriverPoolStopped(
          pool: webPool,
          run: run,
          result: ServiceResult.parse('exit-code')!,
        ).toJson(),
      ),
    );
    expect((stopped.pool, stopped.run), (webPool, run));
    expect(
      stopped.result,
      const KnownServiceResult(SystemdServiceResult.exitCode),
    );
    expect(
      ServiceResult.parse('exec-condition'),
      isA<UnrecognisedServiceResult>(),
    );
    expect(ServiceResult.parse('exec-condition')!.wire, 'exec-condition');
    expect(ServiceResult.parse('Exit Code'), isNull);
    expect(
      () => DriverPoolStopped.fromJson(
        webPool,
        JsonObject.of({'run': run.id, 'result': 'Exit Code'}),
      ),
      refusedAt('stopped.result'),
    );
  });
}
