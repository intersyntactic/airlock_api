part of 'action.dart';

Object? _requestsToJson(ChangingRequests requests) => [
  for (final r in requests.requests) encodeProposedRequest(r),
];

/// [input] as the requests to send, each read by is_web_request_vocabulary's own codec,
/// which refuses headers and a granted redirect rule, since only a grant
/// gives one; then refused when it is a GET, which is a [FetchFromWeb], and
/// refused when there are none. Throws a [FormatException] naming the part.
ChangingRequests _requestsFromJson(Object? input, [String field = 'requests']) {
  if (input is! List<Object?>) throw FormatException('$field: not a list');
  if (input.isEmpty) throw FormatException('$field: no requests');
  final requests = [
    for (final (i, json) in input.indexed)
      switch (decodeProposedRequest(json, '$field[$i]')) {
        ProposedRequest(:final method) when method.changing == null =>
          throw FormatException('$field[$i].method: a GET is a fetch'),
        final request => request,
      },
  ];
  return ChangingRequests.of(requests) ??
      (throw FormatException('$field: not requests that change anything'));
}

Object? _webResponsesToJson(List<WebResponse> responses) => [
  for (final r in responses) encodeWebResponse(r),
];

List<WebResponse> _webResponsesFromJson(Object? json, [String field = '']) =>
    switch (json) {
      final List<Object?> list => [
        for (final (i, r) in list.indexed) decodeWebResponse(r, '$field[$i]'),
      ],
      _ => throw FormatException('$field: not a list'),
    };

/// [raw] as the decision under [head], the lines the logbook read before
/// it, which alone say allow or deny. Under a [DenyHead], the reach and
/// why. Under an [AllowHead], one object whose one key names the case, its
/// keys required and no others, rebuilt through the same validators it was
/// decided with, and addressed to the head's driver only when that driver is of
/// the case's kind.
Decision _decisionFromJson(Object? raw, DecisionHead head, String field) =>
    switch (head) {
      DenyHead() => _at(field, () {
        final json = _object(field, raw);
        _exactly(field, json, const {'reach', 'why', 'reliedOn'});
        _noNulls(field, json);
        return Deny._(
          _reachFromJson(json.object('reach'), '$field.reach'),
          _denialFromJson(json.raw('why'), '$field.why'),
          _reliedOnFromJson(json, field),
        );
      }),
      final AllowHead head => _allowFromJson(raw, head, field),
    };

/// [raw] as the allow [_decisionToJson] wrote under [head].
Allow<Object> _allowFromJson(Object? raw, AllowHead head, String field) {
  final (key, value) = _soleCase(raw, field, const {}, const {
    'read',
    'readBytes',
    'write',
    'start',
    'makeWebRequests',
    'fetch',
    'model',
    'reply',
  });
  final at = '$field.$key';
  return _at(at, () {
    final json = _object(at, value);
    // Keys are checked before nulls, so a null is only named by a key this
    // package wrote.
    void exactly(Set<String> keys) {
      _exactly(at, json, keys);
      _noNulls(at, json);
    }

    final validUntil = head.validUntil;
    final reliedOn = _reliedOnFromJson(json, at);
    T driverOf<T extends Driver>(T? driver) =>
        driver ??
        (throw FormatException(
          '$at: addressed to ${head.driver}, which is not a driver of its kind',
        ));
    AllowedByRowOrPerson? rowOrPerson(String part) => switch (json.raw(part)) {
      null => null,
      final by => switch (_allowedByFromJson(by, '$at.$part')) {
        final AllowedByRowOrPerson by => by,
        AllowedByStartingModel() || AllowedByMakeup() => throw FormatException(
          '$at.$part: not a row or the person',
        ),
      },
    };
    // wire-ok: the case key a recorded decision's JSON carries, read once here.
    switch (key) {
      case 'read' || 'readBytes':
        exactly(const {'path', 'by', 'reliedOn'});
        final path = _namingField(RelativePath.fromJson)(
          json.raw('path'),
          '$at.path',
        );
        final driver = driverOf(FileDriver.named(head.driver));
        return key == 'read'
            ? AllowedRead._(
                path,
                by: rowOrPerson('by'),
                driver: driver,
                validUntil: validUntil,
                reliedOn: reliedOn,
              )
            : AllowedReadBytes._(
                path,
                by: rowOrPerson('by'),
                driver: driver,
                validUntil: validUntil,
                reliedOn: reliedOn,
              );
      case 'write':
        exactly(const {'file', 'by', 'reliedOn'});
        return AllowedWrite._(
          _namingField(FileText.fromJson)(json.raw('file'), '$at.file'),
          by: rowOrPerson('by'),
          driver: driverOf(FileDriver.named(head.driver)),
          validUntil: validUntil,
          reliedOn: reliedOn,
        );
      case 'start':
        exactly(const {'program', 'args', 'by', 'reliedOn'});
        return AllowedStart._(
          ProgramName.parse(json.string('program')) ??
              (throw FormatException('$at.program: not a program')),
          _namingField(_fromPlain(Args.fromJson))(json.raw('args'), '$at.args'),
          by: switch (_allowedByFromJson(json.raw('by'), '$at.by')) {
            final AllowedStartBy by => by,
            AllowedByStartingModel() => throw FormatException(
              '$at.by: not a row, the person or the makeup',
            ),
          },
          driver: driverOf(ProgramDriver.named(head.driver)),
          validUntil: validUntil,
          reliedOn: reliedOn,
        );
      case 'makeWebRequests':
        exactly(const {'requests', 'reliedOn'});
        driverOf(WebDriver.named(head.driver));
        final asked = [
          for (final (i, r) in json.list('requests').indexed)
            _at('$at.requests[$i]', () {
              final one = _object('$at.requests[$i]', r);
              final path = '$at.requests[$i]';
              _exactly(path, one, const {
                'request',
                'redirects',
                'keeps',
                'by',
              });
              final request = decodeProposedRequest(
                one.raw('request'),
                '$path.request',
              );
              final keeps = decodeResponseBodyRule(
                one.raw('keeps'),
                '$path.keeps',
              );
              if (!keeps.pairsWith(request.keep)) {
                throw FormatException(
                  '$path.keeps: can not be granted to its request',
                );
              }
              return (
                request: request,
                rule: decodeRedirectRule(
                  one.raw('redirects'),
                  '$path.redirects',
                ),
                keeps: keeps,
                by: _rowOrPersonRequired(one.raw('by'), '$path.by'),
              );
            }),
        ];
        return AllowedWebRequests._(
          GrantedWebRequests._of(asked) ??
              (throw FormatException(
                '$at.requests: not changing requests each granted its '
                'redirect rule',
              )),
          validUntil: validUntil,
          reliedOn: reliedOn,
        );
      case 'fetch':
        exactly(const {'request', 'redirects', 'keeps', 'by', 'reliedOn'});
        driverOf(WebDriver.named(head.driver));
        final fetch = _webFetchFromJson(json.raw('request'), '$at.request');
        final keeps = decodeResponseBodyRule(json.raw('keeps'), '$at.keeps');
        if (!keeps.pairsWith(fetch.keep)) {
          throw FormatException('$at.keeps: can not be granted to its fetch');
        }
        return AllowedFetch._(
          GrantedFetch._of(
                fetch,
                decodeRedirectRule(json.raw('redirects'), '$at.redirects'),
                keeps,
                _rowOrPersonRequired(json.raw('by'), '$at.by'),
              ) ??
              (throw FormatException(
                '$at.redirects: can not be granted to its fetch',
              )),
          validUntil: validUntil,
          reliedOn: reliedOn,
        );
      case 'model':
        exactly(const {'request', 'granted', 'reliedOn'});
        return AllowedModelCall._(
          ModelRequestEntryId(request: _entryId(json, 'request', at)),
          _callSettingsFromJson(json.raw('granted'), '$at.granted'),
          driver: driverOf(ModelDriver.named(head.driver)),
          validUntil: validUntil,
          reliedOn: reliedOn,
        );
      case 'reply':
        exactly(const {'granted', 'by', 'reliedOn'});
        driverOf(WebDriver.named(head.driver));
        return AllowedReply._(
          _grantedReplyFromJson(json.object('granted'), '$at.granted'),
          by: switch (_allowedByFromJson(json.raw('by'), '$at.by')) {
            final AllowedByRow row => row,
            AllowedByStartingModel() ||
            AllowedByMakeup() ||
            AllowedByPerson() => throw FormatException(
              '$at.by: a reply is allowed by a row',
            ),
          },
          validUntil: validUntil,
          reliedOn: reliedOn,
        );
      default:
        throw FormatException('$field: not a case');
    }
  });
}

/// [json] read back as `_grantedReplyToJson` wrote it, through the `of` of
/// its endpoint's case, so a reader builds exactly the requests the airlock
/// decided on. A reply through a driver is refused: the web driver sends
/// every allowed reply, and none is sent through a driver.
GrantedReply _grantedReplyFromJson(JsonObject json, String field) {
  final to = decodeReplyEndpoint(json.raw('to'), '$field.to');
  final asSignIn = decodeSignIn(json.raw('asSignIn'), '$field.asSignIn');
  return switch (to) {
        RepliesUnderWebAddress() => () {
          _exactly(field, json, const {'to', 'asSignIn', 'drawn'});
          return GrantedReplyUnderWebAddress.of(
            to,
            asSignIn: asSignIn,
            drawn: [
              for (final (i, raw) in json.list('drawn').indexed)
                decodeProposedRequest(raw, '$field.drawn[$i]'),
            ],
          );
        }(),
        RepliesWithPinnedBodyFields() => () {
          _exactly(field, json, const {'to', 'asSignIn', 'pieces'});
          return GrantedReplyWithPinnedBody.of(
            to,
            asSignIn: asSignIn,
            pieces: [
              for (final (i, text) in json.strings('pieces').indexed)
                ReplyText.parse(text) ??
                    (throw FormatException(
                      '$field.pieces[$i]: not reply text',
                    )),
            ],
          );
        }(),
        RepliesThroughDriverToAddress() => throw FormatException(
          '$field.to: no driver sends a reply to this endpoint',
        ),
      } ??
      (throw FormatException('$field: not a reply its endpoint can be sent'));
}

/// [raw] as a row or the person, which it must be.
AllowedByRowOrPerson _rowOrPersonRequired(Object? raw, String field) =>
    switch (_allowedByFromJson(raw, field)) {
      final AllowedByRowOrPerson by => by,
      AllowedByStartingModel() || AllowedByMakeup() => throw FormatException(
        '$field: not a row or the person',
      ),
    };

/// [json]'s `reliedOn`, absent when empty.
List<EntryId> _reliedOnFromJson(JsonObject json, String field) => [
  for (final (i, hex) in (json.stringsOrNull('reliedOn') ?? []).indexed)
    EntryId.parse(hex) ??
        (throw FormatException('$field.reliedOn[$i]: not an entry id')),
];

/// The one case [raw] names, a bare word in [words] or an object whose one
/// key is in [carrying], and that key's value; a [FormatException] naming
/// [field] otherwise. The name is checked here, so a path is only ever built
/// from a case this package wrote, and no refusal repeats what was read.
(String, Object?) _soleCase(
  Object? raw,
  String field,
  Set<String> words,
  Set<String> carrying,
) {
  if (raw is String) {
    if (words.contains(raw)) return (raw, null);
    throw FormatException('$field: not a case');
  }
  final object = _object(field, raw);
  if (object.keys.length != 1) {
    throw FormatException('$field: not one case');
  }
  final key = object.keys.single;
  // A case in [words] carries nothing, so it is only ever the bare word: as
  // an object, its value would be dropped on reading.
  if (words.contains(key)) {
    throw FormatException('$field.$key: carries no value, so is a bare word');
  }
  if (!carrying.contains(key)) throw FormatException('$field: not a case');
  return (key, object.raw(key));
}

/// [raw] read back as `_allowedByToJson` wrote it.
AllowedBy _allowedByFromJson(Object? raw, String field) =>
    // wire-ok: reads the case name a recorded decision's JSON carries
    switch (_soleCase(
      raw,
      field,
      const {'person'},
      const {'row', 'startingModel', 'makeup'},
    )) {
      ('person', _) => const AllowedByPerson(),
      ('row', final body) => _at('$field.row', () {
        final json = _object('$field.row', body);
        _exactly('$field.row', json, const {'rule', 'rules'});
        return AllowedByRow(
          _ruleName(json, 'rule', '$field.row'),
          rules: _entryId(json, 'rules', '$field.row'),
        );
      }),
      ('startingModel', final body) => _at('$field.startingModel', () {
        final json = _object('$field.startingModel', body);
        _exactly('$field.startingModel', json, const {'rules'});
        return AllowedByStartingModel(
          rules: _entryId(json, 'rules', '$field.startingModel'),
        );
      }),
      ('makeup', final body) => _at('$field.makeup', () {
        final json = _object('$field.makeup', body);
        _exactly('$field.makeup', json, const {'admission'});
        return AllowedByMakeup(
          admission: _entryId(json, 'admission', '$field.makeup'),
        );
      }),
      _ => throw FormatException('$field: not a case'),
    };

/// [raw] read back as `_denialToJson` wrote it.
// wire-ok: reads the case name a recorded decision's JSON carries
DenialReason _denialFromJson(Object? raw, String field) => switch (_soleCase(
  raw,
  field,
  const {
    'noRulesEntry',
    'redirectRuleDoesNotFit',
    'keepRuleDoesNotFit',
    'replyDoesNotFitEndpoint',
    'noDriverForReplyEndpoint',
  },
  const {
    'noModelDriverForSignIn',
    'noRowCovers',
    'grantWithdrawn',
    'unreadableRules',
    'mayHaveRunBefore',
    'waitsOn',
    'refusedByRules',
    'refusedByPerson',
  },
)) {
  ('noRulesEntry', _) => const NoRulesEntry(),
  ('redirectRuleDoesNotFit', _) => const RedirectRuleDoesNotFit(),
  ('keepRuleDoesNotFit', _) => const KeepRuleDoesNotFit(),
  ('replyDoesNotFitEndpoint', _) => const ReplyDoesNotFitEndpoint(),
  ('noDriverForReplyEndpoint', _) => const NoDriverForReplyEndpoint(),
  ('noModelDriverForSignIn', final body) => _at(
    '$field.noModelDriverForSignIn',
    () {
      final at = '$field.noModelDriverForSignIn';
      final json = _object(at, body);
      _exactly(at, json, const {'signIn'});
      return NoModelDriverForSignIn(
        ModelSignInName.parse(json.string('signIn')) ??
            (throw FormatException('$at.signIn: not a model sign-in')),
      );
    },
  ),
  ('noRowCovers', final body) => _at('$field.noRowCovers', () {
    final json = _object('$field.noRowCovers', body);
    _exactly('$field.noRowCovers', json, const {'rules'});
    return NoRowCovers(rules: _entryId(json, 'rules', '$field.noRowCovers'));
  }),
  ('grantWithdrawn', final body) => _at('$field.grantWithdrawn', () {
    final at = '$field.grantWithdrawn';
    final json = _object(at, body);
    _exactly(at, json, const {'rule', 'allowedBefore', 'rules'});
    return GrantWithdrawn(
      _ruleName(json, 'rule', at),
      allowedBefore: _entryId(json, 'allowedBefore', at),
      rules: _entryId(json, 'rules', at),
    );
  }),
  ('unreadableRules', final body) => _at('$field.unreadableRules', () {
    final json = _object('$field.unreadableRules', body);
    _exactly('$field.unreadableRules', json, const {'entry'});
    return UnreadableRules(
      entry: _entryId(json, 'entry', '$field.unreadableRules'),
    );
  }),
  ('mayHaveRunBefore', final body) => _at('$field.mayHaveRunBefore', () {
    final at = '$field.mayHaveRunBefore';
    final json = _object(at, body);
    _exactly(at, json, const {'target', 'previous'});
    return MayHaveRunBefore(
      _whatAnActionChangesFromJson(json.raw('target'), '$at.target'),
      previous: _entryId(json, 'previous', at),
    );
  }),
  ('waitsOn', final body) => _at('$field.waitsOn', () {
    final at = '$field.waitsOn';
    final json = _object(at, body);
    _exactly(at, json, const {'target', 'allow'});
    return WaitsOn(
      _whatAnActionChangesFromJson(json.raw('target'), '$at.target'),
      allow: _entryId(json, 'allow', at),
    );
  }),
  ('refusedByRules', final String why) => RefusedByRules(why),
  ('refusedByPerson', final String why) => RefusedByPerson(why),
  ('refusedByRules' || 'refusedByPerson', _) => throw FormatException(
    '$field: its words are not a string',
  ),
  _ => throw FormatException('$field: not a case'),
};

/// What [read] reads from an object at [field], a field of the wrong shape
/// named by its dotted path from [field]: checked_json names it by its key
/// alone.
T _at<T>(String field, T Function() read) {
  try {
    return read();
  } on JsonFieldException catch (e) {
    throw FormatException(
      '${e.path.isEmpty ? field : '$field.${e.path}'}: not ${e.wanted}',
    );
  }
}

/// [json] as an object at [field], for a value an action vocabulary's codec hands
/// over undecoded.
JsonObject _object(String field, Object? json) =>
    JsonObject.parse(json) ?? (throw FormatException('$field: not an object'));

/// Throws when a key of [json] is written as null: a reader can't tell it
/// from an absent key, so the writer never writes one.
void _noNulls(String field, JsonObject json) {
  for (final key in json.keys) {
    if (json.raw(key) == null) throw FormatException('$field.$key: null');
  }
}

/// Throws unless every key of [json] is one of [keys].
void _exactly(String field, JsonObject json, Set<String> keys) {
  final unexpected = json.keys.where((k) => !keys.contains(k));
  if (unexpected.isNotEmpty) {
    throw FormatException('$field: carries a key not expected here');
  }
}

/// [raw] read back as `_whatAnActionChangesToJson` wrote it.
WhatAnActionChanges _whatAnActionChangesFromJson(Object? raw, String field) =>
    // wire-ok: reads the case name a recorded decision's JSON carries
    switch (_soleCase(
      raw,
      field,
      const {'anyOrigin', 'anything'},
      const {'origin', 'program', 'file'},
    )) {
      ('anyOrigin', _) => const ChangesAtAnyOrigin(),
      ('anything', _) => const ChangesAnything(),
      ('origin', final value) => ChangesAtOrigin(
        _decodeOrigin(value, '$field.origin'),
      ),
      ('program', final String value) => ChangesThroughProgram(
        ProgramName.parse(value) ??
            (throw FormatException('$field.program: not a program')),
      ),
      ('program', _) => throw FormatException('$field.program: not a string'),
      ('file', final value) => ChangesFileAt(
        _namingField(RelativePath.fromJson)(value, '$field.file'),
      ),
      _ => throw FormatException('$field: not a case'),
    };
