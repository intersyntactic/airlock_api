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

/// [json] as the decision on [reach], the reach recorded beside it, under
/// [head], the lines the logbook read before it: an allow is addressed by
/// an [AllowHead] and a deny has none, and either without its own is
/// refused.
Decision _decisionFromJson(
  JsonObject json,
  Reach reach,
  DecisionHead head,
  String field,
) => _at(field, () {
  final reliedOn = [
    for (final (i, hex) in (json.stringsOrNull('reliedOn') ?? []).indexed)
      EntryId.parse(hex) ??
          (throw FormatException('$field.reliedOn[$i]: not an entry id')),
  ];
  final AllowHead addressedTo;
  switch ((json.boolean('allow'), head)) {
    case (false, DenyHead()):
      _exactly(field, json, const {'allow', 'why', 'reliedOn'});
      _noNulls(field, json);
      return Deny(
        _denialFromJson(json.raw('why'), '$field.why'),
        reliedOn: reliedOn,
      );
    case (false, AllowHead()):
      throw FormatException('$field: a deny under a pool line');
    case (true, DenyHead()):
      throw FormatException('$field: an allow with no pool line');
    case (true, final AllowHead allowHead):
      addressedTo = allowHead;
  }
  {
    _exactly(field, json, const {
      'allow',
      'by',
      'reliedOn',
      'grantedRedirects',
      'grantedReply',
      'grantedCall',
    });
    _noNulls(field, json);
    if (json.raw('grantedCall') case final call?) {
      if (json.raw('by') != null ||
          json.raw('grantedRedirects') != null ||
          json.raw('grantedReply') != null) {
        throw FormatException('$field: grants a model call and something else');
      }
      return Allow.toCallTheModel(
        _callSettingsFromJson(call, '$field.grantedCall'),
        addressedTo: addressedTo,
        reliedOn: reliedOn,
      );
    }
    final by = switch (json.raw('by')) {
      null => null,
      final raw => _allowedByFromJson(raw, '$field.by'),
    };
    final redirects = switch (json.listOrNull('grantedRedirects')) {
      null => null,
      final list => [
        for (final (i, raw) in list.indexed)
          decodeRedirectRule(raw, '$field.grantedRedirects[$i]'),
      ],
    };
    final reply = json.objectOrNull('grantedReply');
    if (reply == null) {
      final allowedBy = switch (by) {
        final AllowedByRowOrPerson by => by,
        null => null,
        AllowedByStartingModel() => throw FormatException(
          '$field.by: only a model call is allowed by the starting model',
        ),
      };
      if (redirects == null) {
        return Allow.withNoWebRequests(
          addressedTo: addressedTo,
          by: allowedBy,
          reliedOn: reliedOn,
        );
      }
      return Allow._web(
        _grantedWebFromJson(reach, redirects, '$field.grantedRedirects'),
        addressedTo: addressedTo,
        by: allowedBy,
        reliedOn: reliedOn,
      );
    }
    if (redirects != null) {
      throw FormatException('$field: grants both redirect rules and a reply');
    }
    return Allow.toReplyTo(
      _grantedReplyFromJson(reply, '$field.grantedReply'),
      by: switch (by) {
        final AllowedByRow row => row,
        AllowedByStartingModel() ||
        AllowedByPerson() ||
        null => throw FormatException('$field.by: a reply is allowed by a row'),
      },
      addressedTo: addressedTo,
      reliedOn: reliedOn,
    );
  }
});

/// [json] read back as [_grantedReplyToJson] wrote it, through the `of`
/// of its endpoint's case, so a reader builds exactly the requests the
/// airlock decided on. Throws a [FormatException] naming the part when a
/// key isn't its case's, or `of` refuses what was drawn.
GrantedReply _grantedReplyFromJson(JsonObject json, String field) {
  final to = decodeReplyEndpoint(json.raw('to'), '$field.to');
  final asSignIn = decodeSignIn(json.raw('asSignIn'), '$field.asSignIn');
  List<ReplyText> pieces() => [
    for (final (i, text) in (json.stringsOrNull('pieces') ?? []).indexed)
      ReplyText.parse(text) ??
          (throw FormatException('$field.pieces[$i]: not reply text')),
  ];
  return switch (to) {
        RepliesUnderWebAddress() => () {
          _exactly(field, json, const {'to', 'asSignIn', 'drawn'});
          return GrantedReplyUnderWebAddress.of(
            to,
            asSignIn: asSignIn,
            drawn: [
              for (final (i, raw) in (json.listOrNull('drawn') ?? []).indexed)
                decodeProposedRequest(raw, '$field.drawn[$i]'),
            ],
          );
        }(),
        RepliesWithPinnedBodyFields() => () {
          _exactly(field, json, const {'to', 'asSignIn', 'pieces'});
          return GrantedReplyWithPinnedBody.of(
            to,
            asSignIn: asSignIn,
            pieces: pieces(),
          );
        }(),
        RepliesThroughDriverToAddress() => () {
          _exactly(field, json, const {'to', 'asSignIn', 'pieces'});
          return GrantedReplyThroughDriver.of(
            to,
            asSignIn: asSignIn,
            pieces: pieces(),
          );
        }(),
      } ??
      (throw FormatException('$field: not a reply its endpoint can be sent'));
}

/// [rules], recorded one per request of [reach] in order, bound to those
/// requests. Throws a [FormatException] naming [field] when [reach] makes
/// no web request, the counts differ, or [GrantedRequest.under] refuses a
/// rule for its request.
GrantedWeb _grantedWebFromJson(
  Reach reach,
  List<RedirectRule> rules,
  String field,
) {
  GrantedRequest bound(ProposedRequest request, int i) =>
      GrantedRequest.under(request, rules[i]) ??
      (throw FormatException('$field[$i]: cannot be granted to its request'));
  void counts(int requests) {
    if (rules.length != requests) {
      throw FormatException('$field: not one rule for each request');
    }
  }

  switch (reach) {
    case MakesWebRequests(:final requests):
      counts(requests.length);
      return GrantedWebRequests._(reach, [
        for (final (i, request) in requests.indexed) bound(request, i),
      ]);
    case FetchesFromWeb(:final fetch):
      counts(1);
      return GrantedFetch._(reach, bound(fetch.asRequest, 0));
    case Reads() ||
        Writes() ||
        Starts() ||
        CallsTheModel() ||
        RepliesToOwnConversation():
      throw FormatException('$field: granted to a reach with no web request');
  }
}

/// The one case [raw] names, a bare word in [words] or an object with
/// exactly one key, and that key's value; a [FormatException] naming
/// [field] otherwise.
(String, Object?) _soleCase(Object? raw, String field, Set<String> words) {
  if (raw is String) {
    if (words.contains(raw)) return (raw, null);
    throw FormatException('$field: not a case: $raw');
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
  return (key, object.raw(key));
}

/// [raw] read back as `_allowedByToJson` wrote it.
AllowedBy _allowedByFromJson(Object? raw, String field) =>
    // wire-ok: reads the case name a recorded decision's JSON carries
    switch (_soleCase(raw, field, const {'person'})) {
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
      (final other, _) => throw FormatException('$field: not a case: $other'),
    };

/// [raw] read back as `_denialToJson` wrote it.
// wire-ok: reads the case name a recorded decision's JSON carries
DenialReason _denialFromJson(Object? raw, String field) => switch (_soleCase(
  raw,
  field,
  const {'noRulesEntry'},
)) {
  ('noRulesEntry', _) => const NoRulesEntry(),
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
  ('refusedByRules', final String why) => RefusedByRules(why),
  ('refusedByPerson', final String why) => RefusedByPerson(why),
  ('refusedByRules' || 'refusedByPerson', _) => throw FormatException(
    '$field: its words are not a string',
  ),
  (final other, _) => throw FormatException('$field: not a case: $other'),
};

/// What [read] reads from an object at [field], a field of the wrong shape
/// named by its dotted path from [field]: checked_json names it by its key
/// alone.
T _at<T>(String field, T Function() read) {
  try {
    return read();
  } on JsonFieldException catch (e) {
    throw FormatException('$field.${e.field}: not ${e.wanted}');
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
    throw FormatException('$field: unexpected $unexpected');
  }
}

/// [raw] read back as `_whatAnActionChangesToJson` wrote it.
WhatAnActionChanges _whatAnActionChangesFromJson(Object? raw, String field) =>
    // wire-ok: reads the case name a recorded decision's JSON carries
    switch (_soleCase(raw, field, const {})) {
      ('origin', final value) => ChangesAtOrigin(
        decodeOrigin(value, '$field.origin'),
      ),
      ('program', final String value) => ChangesThroughProgram(
        ProgramName.parse(value) ??
            (throw FormatException('$field.program: not a program')),
      ),
      ('program', _) => throw FormatException('$field.program: not a string'),
      ('file', final value) => ChangesFileAt(
        _namingField(RelativePath.fromJson)(value, '$field.file'),
      ),
      (final other, _) => throw FormatException('$field: not a case: $other'),
    };
