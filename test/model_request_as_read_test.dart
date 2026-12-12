import 'dart:convert';

import 'package:is_airlock_api/is_airlock_api.dart';
import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_shapes/is_shapes.dart' show EntryId;
import 'package:is_shapes/testing.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

void main() {
  final call = ModelRequestEntryId(request: fixtureEntryId('a model request'));
  final entries = modelRequestOf(
    ['You are terse.'],
    ['Say hi.', ' The secret is 42.'],
  );
  final systemPiece = entries.systemPromptPieces.single;
  final secondPiece = entries.requestPieces[1];

  ModelRequestReading of({
    StoredEntry? request,
    bool requestMissing = false,
    Map<EntryId, StoredEntry?> replacing = const {},
  }) => ModelRequestAsRead.of(
    call,
    request: requestMissing ? null : request ?? entries.request,
    pieces: {
      for (final MapEntry(:key, :value) in entries.pieces.entries)
        if (!replacing.containsKey(key))
          key: value
        else if (replacing[key] case final StoredEntry replaced)
          key: replaced,
    },
  );

  StoredEntry pieceSaying(String text) =>
      (kind: ModelRequestPiece.kind, body: jsonEncode({'text': text}));

  test('a request read as named lists the request, then the system '
      "prompt's pieces, then the request's", () {
    final read = of() as ModelRequestAsRead; // cast-ok: read as named
    expect(read.call.request, call.request);
    expect(read.reads.toList(), [
      call.request,
      ...entries.systemPromptPieces,
      ...entries.requestPieces,
    ]);
  });

  test('a piece named twice is listed once, as its head reads it back', () {
    final hi = fixtureEntryId('hi');
    TextFromPieces sayingHi() =>
        TextFromPieces(pieces: [hi], sha256: ObjectId.of(utf8.encode('Hi.')));
    final named = ModelRequestFromPieces(
      systemPrompt: sayingHi(),
      request: sayingHi(),
    );
    final read = ModelRequestAsRead.of(
      call,
      request: (
        kind: ModelRequestFromPieces.kind,
        body: jsonEncode(named.toJson()),
      ),
      pieces: {hi: pieceSaying('Hi.')},
    ) as ModelRequestAsRead; // cast-ok: read as named
    expect(read.pieces, [hi]);
    expect(read.reads.toList(), [call.request, hi]);
  });

  test('each way an entry fails names that entry, and only it', () {
    for (final (reading, failed, kind) in [
      (of(requestMissing: true), call.request, ModelRequestEntryMissing),
      (
        of(replacing: {secondPiece: null}),
        secondPiece,
        ModelRequestEntryMissing,
      ),
      (
        of(request: (kind: 'model-request-piece', body: entries.request.body)),
        call.request,
        ModelRequestEntryOfWrongKind,
      ),
      (
        of(
          replacing: {
            systemPiece: (kind: 'model-request', body: '{"text": "x"}'),
          },
        ),
        systemPiece,
        ModelRequestEntryOfWrongKind,
      ),
      (
        of(request: (kind: 'model-request', body: 'not json')),
        call.request,
        ModelRequestEntryUnreadable,
      ),
      (
        of(
          replacing: {
            secondPiece: (kind: 'model-request-piece', body: '{"text": 1}'),
          },
        ),
        secondPiece,
        ModelRequestEntryUnreadable,
      ),
      (
        of(replacing: {secondPiece: pieceSaying(' The secret is 43.')}),
        call.request,
        ModelRequestTextDoesNotMatchHash,
      ),
    ]) {
      final refused =
          reading as ModelRequestNotAsNamed; // cast-ok: each case refuses
      expect(refused.runtimeType, kind, reason: '$failed');
      expect(refused.entry, failed, reason: '$kind');
    }
  });

  test('a text that does not match its hash says which text', () {
    expect(
      (of(replacing: {systemPiece: pieceSaying('You are verbose.')})
              as ModelRequestTextDoesNotMatchHash) // cast-ok: it refuses
          .text,
      TextOfModelRequest.systemPrompt,
    );
    expect(
      (of(replacing: {secondPiece: pieceSaying(' The secret is 43.')})
              as ModelRequestTextDoesNotMatchHash) // cast-ok: it refuses
          .text,
      TextOfModelRequest.request,
    );
  });

  test('the first entry to fail, in reads order, is the one named', () {
    final refused = of(
      replacing: {systemPiece: (kind: 'other', body: '{}'), secondPiece: null},
    ) as ModelRequestNotAsNamed; // cast-ok: it refuses
    expect(refused.entry, systemPiece);
  });

  test("a refusal's words never hold what an entry holds", () {
    for (final reading in [
      of(replacing: {secondPiece: null}),
      of(replacing: {secondPiece: pieceSaying(' The secret is 43.')}),
      of(
        replacing: {
          secondPiece: (kind: 'model-request-piece', body: '{"text": 1}'),
        },
      ),
    ]) {
      final why = (reading as ModelRequestNotAsNamed).why; // cast-ok: refuses
      expect(why, isNot(contains('secret')));
      expect(why, isNot(contains('42')));
      expect(why, isNot(contains(secondPiece.hex)));
    }
  });
}
