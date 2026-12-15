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
      switch (_at(
        '$field[$i]',
        () => decodeProposedRequest(JsonValue.parse(json)),
      )) {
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
        for (final (i, r) in list.indexed)
          _at('$field[$i]', () => decodeWebResponse(JsonValue.parse(r))),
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
        const keys = {'reach', 'why', 'reliedOn'};
        _exactly(field, json, keys);
        _noNulls(field, json, keys);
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
  final (kind, value) = _soleCase(raw, field, _AllowCase.values);
  final at = '$field.${kind.name}';
  return _at(at, () {
    if (kind != _AllowCase.model && head.reads.isNotEmpty) {
      throw FormatException('$at: only a model call reads entries');
    }
    final json = _object(at, value);
    void exactly(Set<String> keys) {
      _exactly(at, json, keys);
      _noNulls(at, json, keys);
    }

    final validUntil = head.validUntil;
    // Read on first use, inside a case, after its keys are checked.
    late final reliedOn = _reliedOnFromJson(json, at);
    T driverOf<T extends Driver>(T? driver) =>
        driver ??
        (throw FormatException('$at: addressed to a driver not of its kind'));
    AllowedByRowOrPerson? rowOrPerson(String part) => switch (json.raw(part)) {
      null => null,
      final by => switch (_allowedByFromJson(by, '$at.$part')) {
        final AllowedByRowOrPerson by => by,
        AllowedByStartingModel() || AllowedByMakeup() => throw FormatException(
          '$at.$part: not a row or the person',
        ),
      },
    };
    switch (kind) {
      case _AllowCase.read || _AllowCase.readBytes:
        exactly(const {'path', 'by', 'reliedOn'});
        final path = _namingField(RelativePath.fromJson)(
          json.raw('path'),
          '$at.path',
        );
        final driver = driverOf(FileDriver.named(head.driver));
        return kind == _AllowCase.read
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
      case _AllowCase.write:
        exactly(const {'file', 'by', 'reliedOn'});
        return AllowedWrite._(
          _namingField(FileText.fromJson)(json.raw('file'), '$at.file'),
          by: rowOrPerson('by'),
          driver: driverOf(FileDriver.named(head.driver)),
          validUntil: validUntil,
          reliedOn: reliedOn,
        );
      case _AllowCase.run:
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
      case _AllowCase.makeWebRequests:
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
              final request = decodeProposedRequest(one.value('request'));
              final keeps = decodeResponseBodyRule(one.value('keeps'));
              if (!keeps.pairsWith(request.keep)) {
                throw FormatException(
                  '$path.keeps: can not be granted to its request',
                );
              }
              return (
                request: request,
                rule: decodeRedirectRule(one.value('redirects')),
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
      case _AllowCase.fetch:
        exactly(const {'request', 'redirects', 'keeps', 'by', 'reliedOn'});
        driverOf(WebDriver.named(head.driver));
        final fetch = _webFetchFromJson(json.raw('request'), '$at.request');
        final keeps = decodeResponseBodyRule(json.value('keeps'));
        if (!keeps.pairsWith(fetch.keep)) {
          throw FormatException('$at.keeps: can not be granted to its fetch');
        }
        return AllowedFetch._(
          GrantedFetch._of(
                fetch,
                decodeRedirectRule(json.value('redirects')),
                keeps,
                _rowOrPersonRequired(json.raw('by'), '$at.by'),
              ) ??
              (throw FormatException(
                '$at.redirects: can not be granted to its fetch',
              )),
          validUntil: validUntil,
          reliedOn: reliedOn,
        );
      case _AllowCase.model:
        exactly(const {'request', 'granted', 'reliedOn'});
        final request = _entryId(json, 'request', at);
        final reads = [
          for (final id in head.reads) EntryId.parse(id.hex)!, // same digest
        ];
        if (reads.firstOrNull != request) {
          throw FormatException(
            '$at: its head does not read its request first',
          );
        }
        return AllowedModelCall._(
          ModelRequestAsRead._(
            ModelRequestEntryId(request: request),
            reads.skip(1),
          ),
          _callSettingsFromJson(json.raw('granted'), '$at.granted'),
          driver: driverOf(ModelDriver.named(head.driver)),
          validUntil: validUntil,
          reliedOn: reliedOn,
        );
      case _AllowCase.reply:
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
    }
  });
}

/// The cases [_allowFromJson] reads, each an object.
enum _AllowCase implements _WireCase {
  read,
  readBytes,
  write,
  run,
  makeWebRequests,
  fetch,
  model,
  reply;

  @override
  bool get bare => false;
}

/// [json] read back as `_grantedReplyToJson` wrote it, through the `of` of
/// its endpoint's case, so a reader builds exactly the requests the airlock
/// decided on. A reply through a driver is refused: the web driver sends
/// every allowed reply, and none is sent through a driver.
GrantedReply _grantedReplyFromJson(JsonObject json, String field) {
  final to = _namingField(_fromPlain(decodeReplyEndpoint))(
    json.raw('to'),
    '$field.to',
  );
  final asSignIn = decodeSignIn(json.raw('asSignIn'), '$field.asSignIn');
  return switch (to) {
        RepliesUnderWebAddress() => () {
          _exactly(field, json, const {
            'to',
            'asSignIn',
            'drawn',
            'readingRule',
          });
          return GrantedReplyUnderWebAddress.of(
            to,
            asSignIn: asSignIn,
            drawn: [
              for (final request in json.value('drawn').asList())
                decodeProposedRequest(request),
            ],
            readingRule: CreationReadingRule.fromJson(
              json.value('readingRule'),
            ),
          );
        }(),
        RepliesWithPinnedBodyFields() => () {
          _exactly(field, json, const {
            'to',
            'asSignIn',
            'pieces',
            'readingRule',
          });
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
            readingRule: CreationReadingRule.fromJson(
              json.value('readingRule'),
            ),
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

/// One case of a sealed type as the logbook names it: its [name] is the
/// wire key, and a [bare] case is written as that word alone, carrying
/// nothing.
abstract interface class _WireCase implements Enum {
  bool get bare;
}

/// The one case of [cases] that [raw] names, a bare word or an object with
/// exactly one key, and that key's value; a [FormatException] naming
/// [field] otherwise. A path is only ever built from a case in [cases], so
/// no refusal repeats what was read.
(C, Object?) _soleCase<C extends _WireCase>(
  Object? raw,
  String field,
  List<C> cases,
) {
  final byName = cases.asNameMap();
  if (raw is String) {
    return switch (byName[raw]) {
      final C c when c.bare => (c, null),
      _ => throw FormatException('$field: not a case'),
    };
  }
  final object = _object(field, raw);
  if (object.keys.length != 1) {
    throw FormatException('$field: not one case');
  }
  return switch (byName[object.keys.single]) {
    null => throw FormatException('$field: not a case'),
    // A bare case carries nothing, so as an object its value would be
    // dropped on reading.
    final C c when c.bare => throw FormatException(
      '$field.${c.name}: carries no value, so is a bare word',
    ),
    final C c => (c, object.raw(c.name)),
  };
}

/// The cases [_allowedByFromJson] reads.
enum _AllowedByCase implements _WireCase {
  person(bare: true),
  row(),
  startingModel(),
  makeup();

  const _AllowedByCase({this.bare = false});

  @override
  final bool bare;
}

/// [raw] read back as `_allowedByToJson` wrote it.
AllowedBy _allowedByFromJson(Object? raw, String field) => switch (_soleCase(
  raw,
  field,
  _AllowedByCase.values,
)) {
  (_AllowedByCase.person, _) => const AllowedByPerson(),
  (_AllowedByCase.row, final body) => _at('$field.row', () {
    final json = _object('$field.row', body);
    _exactly('$field.row', json, const {'rule', 'rules'});
    return AllowedByRow(
      _ruleName(json, 'rule', '$field.row'),
      rules: _entryId(json, 'rules', '$field.row'),
    );
  }),
  (_AllowedByCase.startingModel, final body) => _at('$field.startingModel', () {
    final json = _object('$field.startingModel', body);
    _exactly('$field.startingModel', json, const {'rules'});
    return AllowedByStartingModel(
      rules: _entryId(json, 'rules', '$field.startingModel'),
    );
  }),
  (_AllowedByCase.makeup, final body) => _at('$field.makeup', () {
    final json = _object('$field.makeup', body);
    _exactly('$field.makeup', json, const {'admission'});
    return AllowedByMakeup(
      admission: _entryId(json, 'admission', '$field.makeup'),
    );
  }),
};

/// [raw] read back as `_denialToJson` wrote it.
DenialReason _denialFromJson(Object? raw, String field) => switch (_soleCase(
  raw,
  field,
  _DenialCase.values,
)) {
  (_DenialCase.noRulesEntry, _) => const NoRulesEntry(),
  (_DenialCase.redirectRuleDoesNotFit, _) => const RedirectRuleDoesNotFit(),
  (_DenialCase.keepRuleDoesNotFit, _) => const KeepRuleDoesNotFit(),
  (_DenialCase.replyDoesNotFitEndpoint, _) => const ReplyDoesNotFitEndpoint(),
  (_DenialCase.noDriverForReplyEndpoint, _) => const NoDriverForReplyEndpoint(),
  (_DenialCase.noModelDriverForSignIn, final body) => _at(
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
  (_DenialCase.noRowCovers, final body) => _at('$field.noRowCovers', () {
    final json = _object('$field.noRowCovers', body);
    _exactly('$field.noRowCovers', json, const {'rules'});
    return NoRowCovers(rules: _entryId(json, 'rules', '$field.noRowCovers'));
  }),
  (_DenialCase.grantWithdrawn, final body) => _at('$field.grantWithdrawn', () {
    final at = '$field.grantWithdrawn';
    final json = _object(at, body);
    _exactly(at, json, const {'rule', 'allowedBefore', 'rules'});
    return GrantWithdrawn(
      _ruleName(json, 'rule', at),
      allowedBefore: _entryId(json, 'allowedBefore', at),
      rules: _entryId(json, 'rules', at),
    );
  }),
  (_DenialCase.unreadableRules, final body) => _at(
    '$field.unreadableRules',
    () {
      final json = _object('$field.unreadableRules', body);
      _exactly('$field.unreadableRules', json, const {'entry'});
      return UnreadableRules(
        entry: _entryId(json, 'entry', '$field.unreadableRules'),
      );
    },
  ),
  (_DenialCase.mayHaveRunBefore, final body) => _at(
    '$field.mayHaveRunBefore',
    () {
      final at = '$field.mayHaveRunBefore';
      final json = _object(at, body);
      _exactly(at, json, const {'target', 'previous'});
      return MayHaveRunBefore(
        _whatAnActionChangesFromJson(json.raw('target'), '$at.target'),
        previous: _entryId(json, 'previous', at),
      );
    },
  ),
  (_DenialCase.waitsOn, final body) => _at('$field.waitsOn', () {
    final at = '$field.waitsOn';
    final json = _object(at, body);
    _exactly(at, json, const {'target', 'allow'});
    return WaitsOn(
      _whatAnActionChangesFromJson(json.raw('target'), '$at.target'),
      allow: _entryId(json, 'allow', at),
    );
  }),
  (_DenialCase.hopsSpent, final body) => _at('$field.hopsSpent', () {
    final json = _object('$field.hopsSpent', body);
    _exactly('$field.hopsSpent', json, const {'spentAt'});
    return HopsSpent(spentAt: _entryId(json, 'spentAt', '$field.hopsSpent'));
  }),
  (_DenialCase.modelRequestEntryMissing, final body) =>
    ModelRequestEntryMissing._(
      _modelRequestEntry(body, '$field.modelRequestEntryMissing'),
    ),
  (_DenialCase.modelRequestEntryOfWrongKind, final body) =>
    ModelRequestEntryOfWrongKind._(
      _modelRequestEntry(body, '$field.modelRequestEntryOfWrongKind'),
    ),
  (_DenialCase.modelRequestEntryUnreadable, final body) =>
    ModelRequestEntryUnreadable._(
      _modelRequestEntry(body, '$field.modelRequestEntryUnreadable'),
    ),
  (_DenialCase.modelRequestTextDoesNotMatchHash, final body) => _at(
    '$field.modelRequestTextDoesNotMatchHash',
    () {
      final at = '$field.modelRequestTextDoesNotMatchHash';
      final json = _object(at, body);
      _exactly(at, json, const {'entry', 'text'});
      return ModelRequestTextDoesNotMatchHash._(
        _entryId(json, 'entry', at),
        TextOfModelRequest.values.asNameMap()[json.string('text')] ??
            (throw FormatException('$at.text: not a text of a model request')),
      );
    },
  ),
  (_DenialCase.refusedByRules, final String why) => RefusedByRules(why),
  (_DenialCase.refusedByPerson, final String why) => RefusedByPerson(why),
  (_DenialCase.refusedByRules || _DenialCase.refusedByPerson, _) =>
    throw FormatException('$field: its words are not a string'),
};

/// The `entry` of a model request refusal's [body], at [at].
EntryId _modelRequestEntry(Object? body, String at) => _at(at, () {
  final json = _object(at, body);
  _exactly(at, json, const {'entry'});
  return _entryId(json, 'entry', at);
});

/// The cases [_denialFromJson] reads.
enum _DenialCase implements _WireCase {
  noRulesEntry(bare: true),
  redirectRuleDoesNotFit(bare: true),
  keepRuleDoesNotFit(bare: true),
  replyDoesNotFitEndpoint(bare: true),
  noDriverForReplyEndpoint(bare: true),
  noModelDriverForSignIn(),
  noRowCovers(),
  grantWithdrawn(),
  unreadableRules(),
  mayHaveRunBefore(),
  waitsOn(),
  hopsSpent(),
  modelRequestEntryMissing(),
  modelRequestEntryOfWrongKind(),
  modelRequestEntryUnreadable(),
  modelRequestTextDoesNotMatchHash(),
  refusedByRules(),
  refusedByPerson();

  const _DenialCase({this.bare = false});

  @override
  final bool bare;
}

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

/// Throws when one of [keys] is written as null in [json]: a reader can't
/// tell it from an absent key, so the writer never writes one. Only [keys]
/// are looked at, so a refusal only ever names a key this package wrote.
void _noNulls(String field, JsonObject json, Set<String> keys) {
  for (final key in keys) {
    if (json.has(key) && json.raw(key) == null) {
      throw FormatException('$field.$key: null');
    }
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
    switch (_soleCase(raw, field, _WhatAnActionChangesCase.values)) {
      (_WhatAnActionChangesCase.anyOrigin, _) => const ChangesAtAnyOrigin(),
      (_WhatAnActionChangesCase.anything, _) => const ChangesAnything(),
      (_WhatAnActionChangesCase.origin, final value) => ChangesAtOrigin(
        _decodeOrigin(value, '$field.origin'),
      ),
      (_WhatAnActionChangesCase.program, final String value) =>
        ChangesThroughProgram(
          ProgramName.parse(value) ??
              (throw FormatException('$field.program: not a program')),
        ),
      (_WhatAnActionChangesCase.program, _) => throw FormatException(
        '$field.program: not a string',
      ),
      (_WhatAnActionChangesCase.file, final value) => ChangesFileAt(
        _namingField(RelativePath.fromJson)(value, '$field.file'),
      ),
    };

/// The cases [_whatAnActionChangesFromJson] reads.
enum _WhatAnActionChangesCase implements _WireCase {
  anyOrigin(bare: true),
  anything(bare: true),
  origin(),
  program(),
  file();

  const _WhatAnActionChangesCase({this.bare = false});

  @override
  final bool bare;
}
