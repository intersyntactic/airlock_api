import 'dart:convert';
import 'dart:typed_data';

import 'package:is_airlock_api/is_airlock_api.dart';
import 'package:is_logbook_format/is_logbook_format.dart'
    show DecisionBody, DenyHead;
import 'package:is_program_request_vocabulary/is_program_request_vocabulary.dart';
import 'package:is_relative_path_vocabulary/is_relative_path_vocabulary.dart';
import 'package:is_shapes/testing.dart';
import 'package:test/test.dart';

import 'fixtures.dart' show addressed, idOf;

final PlaceInTrajectory place = ProposedForAnIntent.at(3, 0, 1);
final proposed = fixtureEntryId('a proposal');

AirlockDecisionOnAction<PlaceInTrajectory> decided(
  Reach reach,
  Decision decision,
) => AirlockDecisionOnAction(
  idOf('started root'),
  place,
  reach,
  decision,
  proposed: proposed,
);

Uint8List bodyOf(AirlockDecisionOnAction<PlaceInTrajectory> d) =>
    d.toEntryBody((p) => p.toJson());

AirlockDecisionOnAction<PlaceInTrajectory> read(Uint8List body) =>
    AirlockDecisionOnAction.fromEntryBody(body, PlaceInTrajectory.parse);

/// The lines after [body]'s head, as the logbook's parse leaves them.
List<String> linesAfterHead(Uint8List body) =>
    utf8.decode(DecisionBody.parse(body)!.rest).split('\n');

/// [body] with its lines after the head replaced by [lines].
Uint8List withLines(Uint8List body, String lines) {
  final parsed = DecisionBody.parse(body)!;
  return DecisionBody(
    parsed.proposal,
    parsed.head,
    utf8.encode(lines),
  ).encode();
}

final reads = Reads(RelativePath.parse('a.dart')!);

/// A program argument built to forge a pool line and a JSON line.
final forging = Starts(
  ProgramName.parse('git')!,
  const Args(['x\npool other-pool\nvalid-until 0\n{"forged": true}']),
);

void main() {
  test("an allow's head is its address, read back by the logbook's own "
      'parse', () {
    final body = bodyOf(
      decided(reads, Allow.withNoWebRequests(addressedTo: addressed, by: null)),
    );
    final parsed = DecisionBody.parse(body)!;
    expect(parsed.proposal.hex, proposed.hex);
    final head = parsed.head as AllowHead; // cast-ok: an allow was written
    expect(head.pool, addressed.pool);
    expect(head.validUntil, addressed.validUntil);
    final back = read(body).decision as Allow; // cast-ok: an allow was written
    expect(back.addressedTo.pool, addressed.pool);
    expect(back.addressedTo.validUntil, addressed.validUntil);
  });

  test("a deny's head has no lines", () {
    final body = bodyOf(decided(reads, const Deny(RefusedByPerson('no'))));
    expect(DecisionBody.parse(body)!.head, DenyHead.deny);
    expect(read(body).decision, isA<Deny>());
  });

  test('after the head comes exactly one line of JSON, which begins `{` '
      'and keeps what the action holds, newlines and all', () {
    for (final decision in [
      Allow.withNoWebRequests(addressedTo: addressed, by: null),
      const Deny(RefusedByRules('one line\nand another')),
    ]) {
      final body = bodyOf(decided(forging, decision));
      final lines = linesAfterHead(body);
      expect(lines, hasLength(2), reason: 'one line, ending in \\n');
      expect(lines.last, isEmpty);
      expect(lines.first, startsWith('{'));
      expect(
        (read(body).reach as Starts).args.args, // cast-ok: forging is a Starts
        forging.args.args,
      );
    }
  });

  test('the JSON line never names the proposal: the parent line does', () {
    final body = bodyOf(
      decided(reads, Allow.withNoWebRequests(addressedTo: addressed, by: null)),
    );
    expect(
      (jsonDecode(linesAfterHead(body).first)
              as Map<String, Object?>) // cast-ok: a JSON object
          .containsKey('proposed'),
      isFalse,
    );
    expect(read(body).proposed, proposed);
  });

  test('a body is refused unless its head and its line are as written', () {
    final allowBody = bodyOf(
      decided(reads, Allow.withNoWebRequests(addressedTo: addressed, by: null)),
    );
    final denyBody = bodyOf(decided(reads, const Deny(RefusedByPerson('no'))));
    final [json, _] = linesAfterHead(allowBody);
    final [denyJson, _] = linesAfterHead(denyBody);
    for (final (why, body) in [
      ('no newline after the JSON', withLines(allowBody, json)),
      ('a second line', withLines(allowBody, '$json\nmore\n')),
      (
        'not UTF-8',
        DecisionBody(
          ObjectId.parse(proposed.hex)!,
          addressed,
          Uint8List.fromList([0xff, 0x0a]),
        ).encode(),
      ),
      (
        'an allow with no pool line',
        DecisionBody(
          ObjectId.parse(proposed.hex)!,
          DenyHead.deny,
          utf8.encode('$json\n'),
        ).encode(),
      ),
      (
        'a deny under a pool line',
        DecisionBody(
          ObjectId.parse(proposed.hex)!,
          addressed,
          utf8.encode('$denyJson\n'),
        ).encode(),
      ),
      ('no parent line', Uint8List.fromList(utf8.encode('not an id\n'))),
    ]) {
      expect(
        () => read(body),
        throwsA(
          isA<FormatException>().having(
            (e) => e.message,
            'message',
            startsWith('decided'),
          ),
        ),
        reason: why,
      );
    }
  });
}
