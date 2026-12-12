part of 'action.dart';

// A model call is an action the loop proposes for itself, decided by the
// airlock like any other (https://github.com/enspyrco/intersyntactic/pull/1168).
// What a step sends is in the logbook before it is sent: the loop writes
// each text it drew from its messages, the system prompt and the request, as
// pieces, byte ranges of the exact bytes sent, whole when a text won't
// split, then a [ModelRequestFromPieces] naming them. The airlock joins each text's
// pieces, checks the join against its sha256, and hands the model driver
// exactly those bytes, so what it allows is what is sent.

/// One run of a text a model request sends, in the order
/// [TextFromPieces.pieces] names it: an entry of its own in the logbook, and
/// named by that entry, so the request shows the logbook accepted each
/// piece, from a sender it allows, before it was sent. A
/// piece repeated from an earlier request (the history so far) is a new
/// entry with a new id, since an entry's id hashes its previous too, but its
/// bytes are kept once: the logbook stores an entry's content as an object,
/// by sha256, however many entries name it.
///
/// Its text is a run of the exact text the loop drew from its messages: of
/// the system prompt, or of the request (the API's JSON, or the message a
/// program reads). A message's entry is never a piece, since its bytes are not
/// the text's.
final class ModelRequestPiece {
  const ModelRequestPiece(this.text);

  /// The entry's kind in the logbook.
  static const kind = 'model-request-piece';

  /// [json] read back, strictly: anything but exactly a `text` throws a
  /// [FormatException] naming the part.
  static ModelRequestPiece fromJson(
    JsonObject json, [
    String field = 'modelRequestPiece',
  ]) => _at(field, () {
    _exactly(field, json, const {'text'});
    return ModelRequestPiece(json.string('text'));
  });

  final String text;

  Object? toJson() => {'text': text};
}

/// One text a model request sends, as the logbook keeps it: the
/// [ModelRequestPiece] entries it is made of, in order, and the sha256 of
/// its UTF-8 bytes, which is what is sent.
final class TextFromPieces {
  TextFromPieces({required Iterable<EntryId> pieces, required this.sha256})
    : pieces = List.unmodifiable(pieces) {
    if (this.pieces.isEmpty) {
      throw ArgumentError.value(pieces, 'pieces', 'a text has a piece');
    }
  }

  /// [json] read back, strictly, as [ModelRequestFromPieces.fromJson] reads its
  /// parts.
  static TextFromPieces fromJson(JsonObject json, String field) =>
      _at(field, () {
        _exactly(field, json, const {'pieces', 'sha256'});
        final pieces = _entryIds('$field.pieces', json.strings('pieces'));
        if (pieces.isEmpty) throw FormatException('$field.pieces: none');
        return TextFromPieces(
          pieces: pieces,
          sha256:
              ObjectId.parse(json.string('sha256')) ??
              (throw FormatException('$field.sha256: not a sha256')),
        );
      });

  /// The [ModelRequestPiece] entries, in order; one, when the text is not
  /// split.
  final List<EntryId> pieces;

  /// The sha256 of the text's UTF-8 bytes: what [join] checks the pieces
  /// against.
  final ObjectId sha256;

  /// The text, from [texts], the text of each of [pieces] in order, joined;
  /// or [NothingRan] with why it is not the text this names. The airlock gives
  /// the model driver nothing else.
  Outcome<String> join(List<String> texts) {
    if (texts.length != pieces.length) {
      return NothingRan(
        '${texts.length} pieces given, the request names ${pieces.length}',
      );
    }
    final joined = texts.join();
    return ObjectId.of(utf8.encode(joined)) == sha256
        ? Ran(joined)
        : const NothingRan(
            'the pieces do not join to the text the request names',
          );
  }

  Object? toJson() => {
    'pieces': [for (final id in pieces) id.hex],
    'sha256': sha256.hex,
  };
}

/// What a step sends the model, written to the logbook before it is sent:
/// its [systemPrompt] and its [request], each as a [TextFromPieces], and the
/// messages they were drawn from.
///
/// Written by the loop on its trajectory's chain, which only its loop user
/// writes, so it names no trajectory, as an [ActionProposedByAgentLoop]
/// names none.
final class ModelRequestFromPieces {
  ModelRequestFromPieces({
    required this.systemPrompt,
    required this.request,
    Iterable<EntryId> builtFrom = const [],
  }) : builtFrom = List.unmodifiable(builtFrom);

  /// The entry's kind in the logbook.
  static const kind = 'model-request';

  /// [json] read back, strictly: a key it does not know, or a part that is
  /// not what it names, throws a [FormatException] naming the part.
  static ModelRequestFromPieces fromJson(
    JsonObject json, [
    String field = 'modelRequest',
  ]) => _at(field, () {
    _exactly(field, json, const {'systemPrompt', 'request', 'builtFrom'});
    return ModelRequestFromPieces(
      systemPrompt: TextFromPieces.fromJson(
        json.object('systemPrompt'),
        '$field.systemPrompt',
      ),
      request: TextFromPieces.fromJson(
        json.object('request'),
        '$field.request',
      ),
      builtFrom: _entryIds('$field.builtFrom', json.strings('builtFrom')),
    );
  });

  /// The system prompt the model is given in place of its own.
  final TextFromPieces systemPrompt;

  /// What it is asked: the API's JSON, or the one message a program reads.
  final TextFromPieces request;

  /// The messages the texts were drawn from, in order: where they came
  /// from, for a reader of the logbook. Not checked here: the texts are what
  /// is sent.
  final List<EntryId> builtFrom;

  Object? toJson() => {
    'systemPrompt': systemPrompt.toJson(),
    'request': request.toJson(),
    'builtFrom': [for (final id in builtFrom) id.hex],
  };
}

List<EntryId> _entryIds(String field, List<String> hexes) => [
  for (final (i, hex) in hexes.indexed)
    EntryId.parse(hex) ??
        (throw FormatException('$field[$i]: not an entry id')),
];

/// One of the two texts a [ModelRequestFromPieces] names.
enum TextOfModelRequest { systemPrompt, request }

/// What checking a model call's entries came to: [ModelRequestAsRead], or
/// a [ModelRequestNotAsNamed] saying which entry failed and how.
sealed class ModelRequestReading {}

/// A model call whose [ModelRequestFromPieces] entry and every piece it
/// names were read, each of its kind and readable, and each text joining
/// to its sha256: what an [AllowedModelCall] holds.
///
/// It holds ids only, each worked out from the bytes it was checked
/// against, so the entries [reads] names are the ones checked. Only [of]
/// checks: one read back from a decision is as the airlock recorded it,
/// and nothing outside this library can build an allow from one. It names
/// no trajectory: the caller reads the entries through a reader that
/// already checks they are on the call's own trajectory (the airlock's
/// `EntryIndex.entryOn`).
final class ModelRequestAsRead implements ModelRequestReading {
  ModelRequestAsRead._(this.call, Iterable<EntryId> pieces)
    : pieces = List.unmodifiable(pieces.toSet());

  /// [call] checked against [stored], entries as the logbook stores them
  /// (`<kind>`, `<previous>`, then the body), each named by [ObjectId.of]
  /// its bytes, never by an id passed in. The request is the entry named
  /// [ModelRequestEntryId.request], and each piece the entry its id names;
  /// one not among [stored], as one not on the call's trajectory is, is
  /// missing. Bytes that don't split into those three, or aren't UTF-8,
  /// are unreadable. Entries the request doesn't name are ignored. The
  /// first entry that fails, in [reads] order, is the one named; then a
  /// text whose pieces don't join to its sha256, the system prompt first.
  static ModelRequestReading of(
    ModelRequestEntryId call,
    Iterable<Uint8List> stored,
  ) {
    final byId = {
      for (final bytes in stored)
        EntryId.parse(ObjectId.of(bytes).hex)!: // same digest
        _kindAndBody(
          bytes,
        ),
    };
    final id = call.request;
    if (!byId.containsKey(id)) return ModelRequestEntryMissing._(id);
    final request = byId[id];
    if (request == null) return ModelRequestEntryUnreadable._(id);
    if (request.kind != ModelRequestFromPieces.kind) {
      return ModelRequestEntryOfWrongKind._(id);
    }
    final ModelRequestFromPieces named;
    try {
      named = ModelRequestFromPieces.fromJson(JsonObject.decode(request.body));
    } on FormatException {
      return ModelRequestEntryUnreadable._(id);
    }

    final systemPromptTexts = <String>[];
    final requestTexts = <String>[];
    final refused =
        _readPieces(named.systemPrompt, byId, systemPromptTexts) ??
        _readPieces(named.request, byId, requestTexts);
    if (refused != null) return refused;
    if (named.systemPrompt.join(systemPromptTexts) is! Ran<String>) {
      return ModelRequestTextDoesNotMatchHash._(
        id,
        TextOfModelRequest.systemPrompt,
      );
    }
    if (named.request.join(requestTexts) is! Ran<String>) {
      return ModelRequestTextDoesNotMatchHash._(id, TextOfModelRequest.request);
    }
    return ModelRequestAsRead._(call, [
      ...named.systemPrompt.pieces,
      ...named.request.pieces,
    ]);
  }

  /// [bytes] as the logbook stores an entry, split into its kind and body;
  /// null when they don't split into kind, previous and body, or aren't
  /// UTF-8.
  static ({String kind, String body})? _kindAndBody(Uint8List bytes) {
    final first = bytes.indexOf(0x0a);
    final second = first < 0 ? -1 : bytes.indexOf(0x0a, first + 1);
    if (second < 0) return null;
    try {
      // The previous line is decoded only to refuse bytes that aren't UTF-8.
      utf8.decode(Uint8List.sublistView(bytes, first + 1, second));
      return (
        kind: utf8.decode(Uint8List.sublistView(bytes, 0, first)),
        body: utf8.decode(Uint8List.sublistView(bytes, second + 1)),
      );
    } on FormatException {
      return null;
    }
  }

  /// Adds the text of each of [text]'s pieces, read from [byId] (a null
  /// value is unreadable), to [texts] in order; the refusal naming the
  /// first that fails, or null.
  static ModelRequestNotAsNamed? _readPieces(
    TextFromPieces text,
    Map<EntryId, ({String kind, String body})?> byId,
    List<String> texts,
  ) {
    for (final piece in text.pieces) {
      if (!byId.containsKey(piece)) return ModelRequestEntryMissing._(piece);
      final entry = byId[piece];
      if (entry == null) return ModelRequestEntryUnreadable._(piece);
      if (entry.kind != ModelRequestPiece.kind) {
        return ModelRequestEntryOfWrongKind._(piece);
      }
      try {
        texts.add(
          ModelRequestPiece.fromJson(JsonObject.decode(entry.body)).text,
        );
      } on FormatException {
        return ModelRequestEntryUnreadable._(piece);
      }
    }
    return null;
  }

  /// The call, whose request entry was read.
  final ModelRequestEntryId call;

  /// The pieces read: the system prompt's, then the request's, in order,
  /// each once, so a decision read back from its head's `reads` holds the
  /// same list.
  final List<EntryId> pieces;

  /// The entries the model driver may read: the request, then [pieces],
  /// each once, in that order.
  Set<EntryId> get reads => {call.request, ...pieces};
}

/// A model call refused because an entry it names, [entry], is not as
/// named. It names ids only, never what an entry holds.
sealed class ModelRequestNotAsNamed extends DenialReason
    implements ModelRequestReading {
  const ModelRequestNotAsNamed();

  /// The request or piece entry that failed.
  EntryId get entry;
}

/// [entry] is not in the logbook, or not on the call's trajectory.
final class ModelRequestEntryMissing extends ModelRequestNotAsNamed {
  const ModelRequestEntryMissing._(this.entry);

  @override
  final EntryId entry;

  @override
  String get why => 'an entry the model request names is missing';
}

/// [entry] is not of the kind the model request needs there.
final class ModelRequestEntryOfWrongKind extends ModelRequestNotAsNamed {
  const ModelRequestEntryOfWrongKind._(this.entry);

  @override
  final EntryId entry;

  @override
  String get why => 'an entry the model request names is not of its kind';
}

/// [entry] is of its kind, but its body can't be read as one.
final class ModelRequestEntryUnreadable extends ModelRequestNotAsNamed {
  const ModelRequestEntryUnreadable._(this.entry);

  @override
  final EntryId entry;

  @override
  String get why => 'an entry the model request names can not be read';
}

/// The [text] that the request entry [entry] names doesn't join, from its
/// pieces, to the sha256 it names.
final class ModelRequestTextDoesNotMatchHash extends ModelRequestNotAsNamed {
  const ModelRequestTextDoesNotMatchHash._(this.entry, this.text);

  @override
  final EntryId entry;

  final TextOfModelRequest text;

  @override
  String get why => 'a model request text does not match its hash';
}
