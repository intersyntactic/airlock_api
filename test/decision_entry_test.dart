import 'dart:convert';

import 'package:is_airlock_api/is_airlock_api.dart';
import 'package:is_logbook_format/is_logbook_format.dart'
    show DecisionBody, DenyHead;
import 'package:is_shapes/testing.dart';
import 'package:is_file_request_vocabulary/is_file_request_vocabulary.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show Effort, ModelAndSignIn, ModelName, ModelSignInName;
import 'package:is_program_request_vocabulary/is_program_request_vocabulary.dart';
import 'package:is_relative_path_vocabulary/is_relative_path_vocabulary.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart';
import 'package:test/test.dart';

import 'fixtures.dart'
    show
        addressed,
        byRow,
        conversation,
        hart,
        replyToWhatsApp,
        idOf,
        ownWhatsApp,
        rules,
        sonnet,
        teams,
        teamsMessageOf,
        teamsPost;

/// [json] as the logbook would hold it and give it back: JSON text.
JsonObject throughText(Object? json) => JsonObject.decode(jsonEncode(json));

/// One reach of each kind.
final reaches = <Reach>[
  Reads(RelativePath('a.dart')),
  Writes(FileText(RelativePath('a.dart'), 'void main() {}')),
  Starts(ProgramName.parse('dart')!, Args(['format', 'a.dart'])),
  MakesWebRequests(
    ChangingRequests.of([
      ProposedRequest.change(
        teams,
        method: ChangingMethod.post,
        path: WebPath.parse('/v3/conversations/c/activities')!,
        signIn: hart,
        body: RequestBody(teamsMessageOf('done'), ContentType.json),
      ),
    ])!,
  ),
  CallsTheModel(
    ModelRequestEntryId(request: fixtureEntryId('a model request')),
  ),
  Reads(RelativePath('report.docx'), as: ReadsAs.bytes),
  FetchesFromWeb(
    WebFetch(
      Origin.parse('https://graph.microsoft.com')!,
      path: WebPath.parse('/v1.0/drives/d/items/i/content')!,
      signIn: hart,
      keep: BodyToKeep.bytes,
    ),
  ),
  RepliesToOwnConversation(
    ReplyContent(
      text: ReplyText.parse(' hello ')!,
      footer: ReplyText.parse('turn 3'),
    ),
  ),
];

final ownSlack = RepliesWithPinnedBodyFields.at(
  origin: Origin.parse('https://slack.com')!,
  path: WebPath.parse('/api/chat.postMessage')!,
  pinned: PinnedBodyFields.pinning({
    BodyFieldName.parse('channel')!: 'C123',
    BodyFieldName.parse('thread_ts')!: '1700000000.000100',
  }, textField: BodyFieldName.parse('text')!)!,
)!;

/// A reply to [ownSlack] as [hart], drawn as one piece.
final replyToSlack = GrantedReplyWithPinnedBody.of(
  ownSlack,
  asSignIn: hart,
  pieces: [ReplyText.parse('hello')!],
)!;

/// A reply under Teams' conversation, drawn as one POST.
final replyToTeams = GrantedReplyUnderWebAddress.of(
  RepliesUnderWebAddress(
    AddressPrefix.of(teams, PathPrefix.parse('/v3/conversations/c/')!),
  ),
  asSignIn: hart,
  drawn: [
    ProposedRequest.change(
      teams,
      method: ChangingMethod.post,
      path: conversation,
      body: RequestBody('{"type":"message"}', ContentType.json),
    ),
  ],
)!;

final PlaceInTrajectory place = ProposedForAnIntent.at(3, 0, 1);

/// One of each case of [WhatAnActionChanges].
final changedTargets = <WhatAnActionChanges>[
  ChangesAtOrigin(teams),
  ChangesThroughProgram(ProgramName.parse('dart')!),
  ChangesFileAt(RelativePath('a.dart')),
];
final everyoneSonnet = RuleName.parse('everyone-sonnet')!;
final opus = ModelAndSignIn(
  signIn: ModelSignInName.parse('nick-claude-team')!,
  model: ModelName.parse('claude-opus-5-5')!,
);
final choiceDecision = fixtureEntryId('an allowed choice');
final allowedChoice = AirlockAllowedCallSettingsChoice(
  trajectoryId: idOf('started root'),
  choice: fixtureEntryId('a settings choice'),
  chooser: ActorId.parse('teams:t/hart')!,
  person: PersonName.parse('hart')!,
  row: everyoneSonnet,
  rules: rules,
  settings: opus,
  effortChosen: Effort.high,
);
final proposed = fixtureEntryId('a proposal');
final lease = fixtureEntryId('a lease');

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

/// [d]'s entry body, its lines after the head.
List<String> linesAfterHead(AirlockDecisionOnAction<PlaceInTrajectory> d) {
  final rest = utf8.decode(
    DecisionBody.parse(d.toEntryBody((p) => p.toJson()))!.rest,
  );
  return rest.substring(0, rest.length - 1).split('\n');
}

/// The JSON line of [d]'s entry body.
Object? written(AirlockDecisionOnAction<PlaceInTrajectory> d) =>
    JsonObject.decode(linesAfterHead(d)[1]);

/// [json] as a decision entry's JSON line, read back through
/// [AirlockDecisionOnAction.fromEntryBody] under the head its `allow`
/// calls for, after the person's line.
AirlockDecisionOnAction<PlaceInTrajectory> readBack(Object? json) {
  final allows = switch (json) {
    {'decision': {'allow': true}} => true,
    _ => false,
  };
  return AirlockDecisionOnAction.fromEntryBody(
    DecisionBody(
      ObjectId.parse(proposed.hex)!,
      allows ? addressed : DenyHead.deny,
      utf8.encode('a line for a person\n${jsonEncode(json)}\n'),
    ).encode(),
    PlaceInTrajectory.parse,
  );
}

final _underConversations = RedirectsStayUnder(
  AddressPrefix.of(teams, PathPrefix.parse('/v3/conversations/')!),
);

/// The web allows [reach] can be granted, built from it; none for a reach
/// that makes no web request.
List<Allow> webAllowsOf(Reach reach) => switch (reach) {
  MakesWebRequests() => [
    Allow.toMakeWebRequests(
      reach,
      addressedTo: addressed,
      by: byRow,
      ruleFor: (_) => _underConversations,
    )!,
    Allow.toMakeWebRequests(
      reach,
      addressedTo: addressed,
      by: null,
      ruleFor: (_) => const FollowsNoRedirect(),
    )!,
  ],
  FetchesFromWeb() => [
    Allow.toFetch(
      reach,
      addressedTo: addressed,
      by: byRow,
      rule: RedirectsTo.of([Origin.parse('https://downloads.example')!])!,
    )!,
  ],
  Reads() ||
  Writes() ||
  Starts() ||
  CallsTheModel() ||
  RepliesToOwnConversation() => [],
};

void main() {
  test('an allowed web action is recorded as the requests its allow sends, '
      'whatever reach is passed beside it', () {
    final sent = reaches.whereType<MakesWebRequests>().single;
    final other = MakesWebRequests(
      ChangingRequests.of([teamsPost('something else')])!,
    );
    final allow = Allow.toMakeWebRequests(
      sent,
      addressedTo: addressed,
      by: null,
      ruleFor: (_) => const FollowsNoRedirect(),
    )!;
    final d = decided(other, allow);
    expect(d.reach, same(sent));
    final back = readBack(written(d));
    expect(
      (back.reach as MakesWebRequests) // cast-ok: written from sent above
          .requests
          .single
          .body
          ?.text,
      sent.requests.single.body?.text,
    );
    expect(
      decided(
        other,
        Allow.withNoWebRequests(addressedTo: addressed, by: null),
      ).reach,
      same(other),
    );
  });

  test('a recorded web grant must fit the reach recorded beside it', () {
    final web = reaches.whereType<MakesWebRequests>().single;
    final read = reaches.whereType<Reads>().first;
    Object? entryWith(Reach reach, Object? rules) => {
      ...switch (written(
        decided(
          reach,
          Allow.withNoWebRequests(addressedTo: addressed, by: null),
        ),
      )) {
        final Map<String, Object?> json => json,
        _ => throw StateError('a decision is written as an object'),
      },
      'decision': {'allow': true, 'grantedRedirects': rules},
    };
    String? whyNot(Object? json) {
      try {
        readBack(json);
        return null;
      } on FormatException catch (e) {
        return e.message;
      }
    }

    const none = {'rule': 'none'};
    expect(whyNot(entryWith(web, [none])), isNull);
    expect(
      whyNot(entryWith(web, [none, none])),
      startsWith(
        'decided.decision.grantedRedirects: not one rule for each request',
      ),
    );
    expect(
      whyNot(entryWith(web, <Object?>[])),
      startsWith(
        'decided.decision.grantedRedirects: not one rule for each request',
      ),
    );
    expect(
      whyNot(
        entryWith(web, [
          {
            'rule': 'stayUnder',
            'under': {'origin': '$teams', 'pathPrefix': '/elsewhere/'},
          },
        ]),
      ),
      startsWith(
        'decided.decision.grantedRedirects[0]: cannot be granted to its '
        'request',
      ),
    );
    expect(
      whyNot(entryWith(read, [none])),
      startsWith(
        'decided.decision.grantedRedirects: granted to a reach with no web '
        'request',
      ),
    );
  });

  test('a decision of every reach reads back as it was written, to the same '
      'bytes', () {
    for (final reach in reaches) {
      for (final decision in [
        Allow.withNoWebRequests(addressedTo: addressed, by: byRow),
        Allow.withNoWebRequests(addressedTo: addressed, by: null),
        Allow.withNoWebRequests(addressedTo: addressed, by: AllowedByPerson()),
        ...webAllowsOf(reach),
        Deny(const RefusedByRules('leased elsewhere'), reliedOn: [lease]),
        const Deny(RefusedByPerson('stopped')),
        Deny(NoRowCovers(rules: rules)),
        Deny(
          GrantWithdrawn(everyoneSonnet, allowedBefore: lease, rules: rules),
        ),
        const Deny(NoRulesEntry()),
        Deny(UnreadableRules(entry: rules)),
        for (final target in changedTargets)
          Deny(MayHaveRunBefore(target, previous: lease)),
        Allow.toReplyTo(replyToSlack, addressedTo: addressed, by: byRow),
        Allow.toReplyTo(replyToTeams, addressedTo: addressed, by: byRow),
        Allow.toReplyTo(replyToWhatsApp, addressedTo: addressed, by: byRow),
        Allow.toCallTheModel(
          CallGoesAsStartingModel(sonnet, rules: rules),
          addressedTo: addressed,
        ),
        Allow.toCallTheModel(
          CallGoesAsChoice.of(
            allowedChoice,
            decision: choiceDecision,
            rules: rules,
          ),
          addressedTo: addressed,
          reliedOn: [choiceDecision],
        ),
        Allow.toCallTheModel(
          CallGoesAsStartingModelAfterWithdrawal(
            sonnet,
            withdrawn: choiceDecision,
            rules: rules,
          ),
          addressedTo: addressed,
        ),
      ]) {
        final d = decided(reach, decision);
        final back = readBack(written(d));
        final why = '${reach.runtimeType} ${decision.runtimeType}';
        expect(back.trajectoryId, d.trajectoryId, reason: why);
        expect(back.place, place, reason: why);
        expect(back.reach.runtimeType, reach.runtimeType, reason: why);
        expect(back.decision.runtimeType, decision.runtimeType, reason: why);
        expect(byOf(back.decision), byOf(decision), reason: why);
        expect(back.decision.reliedOn, decision.reliedOn, reason: why);
        if (decision case Allow(:final grantedWeb)) {
          final backWeb =
              (back.decision as Allow) // cast-ok: same type checked above
                  .grantedWeb;
          expect(backWeb.runtimeType, grantedWeb.runtimeType, reason: why);
          expect(
            [
              for (final g in backWeb?.requests ?? <GrantedRequest>[])
                g.redirects,
            ],
            [
              for (final g in grantedWeb?.requests ?? <GrantedRequest>[])
                g.redirects,
            ],
            reason: why,
          );
          // Its contents are compared by the bytes written, below.
          expect(
            (back.decision as Allow) // cast-ok: same type checked above
                .grantedReply
                .runtimeType,
            decision.grantedReply.runtimeType,
            reason: why,
          );
        }
        expect(back.proposed, proposed, reason: why);
        expect(jsonEncode(written(back)), jsonEncode(written(d)), reason: why);
      }
    }
  });

  test('a reply granted to a driver reads back to that address', () {
    final back = readBack(
      written(
        decided(
          reaches.last,
          Allow.toReplyTo(replyToWhatsApp, addressedTo: addressed, by: byRow),
        ),
      ),
    );
    final granted =
        (back.decision as Allow) // cast-ok: an allow was written
                .grantedReply!
            as GrantedReplyThroughDriver; // cast-ok: written as one
    expect((granted.to, granted.asSignIn), (ownWhatsApp, hart));
    expect([for (final p in granted.pieces) p.value], ['done']);
  });

  test('a reply sends exactly the requests built from what its writer drew, '
      'rebuilt the same way when read back', () {
    List<(String, String, String?, String?)> sent(GrantedReply? g) => [
      for (final r in switch (g) {
        GrantedReplyUnderWebAddress(:final requests) ||
        GrantedReplyWithPinnedBody(:final requests) => requests,
        _ => <GrantedRequest>[],
      })
        (
          '${r.proposed.origin}${r.proposed.path}',
          r.proposed.method.name,
          r.proposed.signIn?.name,
          r.proposed.body?.text,
        ),
    ];
    for (final granted in [replyToSlack, replyToTeams]) {
      final back = readBack(
        written(
          decided(
            reaches.last,
            Allow.toReplyTo(granted, addressedTo: addressed, by: byRow),
          ),
        ),
      );
      expect(
        sent(
          (back.decision as Allow).grantedReply,
        ), // cast-ok: an allow was written
        sent(granted),
      );
    }
    expect(sent(replyToSlack), [
      (
        'https://slack.com/api/chat.postMessage',
        'post',
        'hart-bot',
        '{"channel":"C123","thread_ts":"1700000000.000100","text":"hello"}',
      ),
    ]);
    expect(sent(replyToTeams).single.$3, 'hart-bot');
    expect(
      replyToSlack.requests.single.proposed.body?.contentType.value,
      'application/json; charset=utf-8',
    );
  });

  test("a reply's grant refuses what its endpoint can't send", () {
    final teamsEndpoint = RepliesUnderWebAddress(
      AddressPrefix.of(teams, PathPrefix.parse('/v3/conversations/c/')!),
    );
    final elsewhere = ProposedRequest.change(
      teams,
      method: ChangingMethod.post,
      path: WebPath.parse('/v3/conversations/other/activities')!,
    );
    final namesItsOwnSignIn = ProposedRequest.change(
      teams,
      method: ChangingMethod.post,
      path: WebPath.parse('/v3/conversations/c/activities')!,
      signIn: hart,
    );
    for (final (why, drawn) in [
      ('nothing drawn', <ProposedRequest>[]),
      ('outside the prefix', [elsewhere]),
      ('names its own sign-in', [namesItsOwnSignIn]),
      ('a GET', [ProposedRequest.get(teams, path: conversation)]),
    ]) {
      expect(
        GrantedReplyUnderWebAddress.of(
          teamsEndpoint,
          asSignIn: hart,
          drawn: drawn,
        ),
        isNull,
        reason: why,
      );
    }
    expect(
      GrantedReplyWithPinnedBody.of(ownSlack, asSignIn: hart, pieces: []),
      isNull,
    );
    expect(
      GrantedReplyThroughDriver.of(ownWhatsApp, asSignIn: hart, pieces: []),
      isNull,
    );
  });

  test("a decision's reach is written as the program and input that make "
      'it, as a proposal writes them', () {
    Object? reachOf(Reach r) => throughText(
      written(
        decided(r, Allow.withNoWebRequests(addressedTo: addressed, by: byRow)),
      ),
    ).asUncheckedMap()['reach'];
    expect(reachOf(reaches[0]), {'program': 'read', 'input': 'a.dart'});
    expect(reachOf(reaches[5]), {
      'program': 'read-bytes',
      'input': 'report.docx',
    });
    expect(
      readBack(
        written(
          decided(
            reaches[5],
            Allow.withNoWebRequests(addressedTo: addressed, by: byRow),
          ),
        ),
      ).reach,
      isA<Reads>().having((r) => r.as, 'as', ReadsAs.bytes),
    );
    expect(
      readBack(
        written(
          decided(
            reaches[6],
            Allow.withNoWebRequests(addressedTo: addressed, by: byRow),
          ),
        ),
      ).reach,
      isA<FetchesFromWeb>()
          .having((r) => r.path.value, 'path', '/v1.0/drives/d/items/i/content')
          .having((r) => r.signIn, 'signIn', hart)
          .having((r) => r.fetch.keep, 'keep', BodyToKeep.bytes),
    );
    expect(
      reachOf(reaches[2]),
      allOf(
        containsPair('program', 'start'),
        containsPair('executable', 'dart'),
      ),
    );
    final back = readBack(
      written(
        decided(
          reaches[3],
          Allow.withNoWebRequests(addressedTo: addressed, by: byRow),
        ),
      ),
    );
    expect(
      back.reach,
      isA<MakesWebRequests>()
          .having(
            (r) => r.requests.single.body?.text,
            'body',
            teamsMessageOf('done'),
          )
          .having((r) => r.requests.single.signIn, 'signIn', hart)
          .having(
            (r) => r.requests.single.body?.contentType,
            'contentType',
            ContentType.json,
          ),
    );
    expect(
      readBack(
        written(
          decided(
            reaches[4],
            Allow.withNoWebRequests(addressedTo: addressed, by: byRow),
          ),
        ),
      ).reach,
      isA<CallsTheModel>().having(
        (r) => r.call.request,
        'request',
        fixtureEntryId('a model request'),
      ),
    );
  });

  test('an allow granting no path writes no prefixes, so it keeps the bytes '
      'it had before prefixes existed', () {
    expect(
      throughText(
        written(
          decided(
            reaches[0],
            Allow.withNoWebRequests(addressedTo: addressed, by: byRow),
          ),
        ),
      ).asUncheckedMap()['decision'],
      {
        'allow': true,
        'by': {
          'row': {'rule': 'everyone-sonnet', 'rules': rules.hex},
        },
      },
    );
  });

  test('an allow no rule governs writes no by, and reads back as null', () {
    final json = throughText(
      written(
        decided(
          reaches[0],
          Allow.withNoWebRequests(addressedTo: addressed, by: null),
        ),
      ),
    ).asUncheckedMap();
    expect(json['decision'], {'allow': true});
    expect(byOf(readBack(json).decision), isNull);
  });

  test(
    'a model call reads back to the settings, effort and row it went as',
    () {
      ({ModelAndSignIn settings, Effort? effort, Object? by})? asWent(
        Decision decision,
      ) => switch (readBack(written(decided(reaches[4], decision))).decision) {
        Allow(grantedCall: final call?, :final by) => (
          settings: call.settings,
          effort: call.effort,
          by: by,
        ),
        Allow() || Deny() => null,
      };

      expect(
        asWent(
          Allow.toCallTheModel(
            CallGoesAsChoice.of(
              allowedChoice,
              decision: choiceDecision,
              rules: rules,
            ),
            addressedTo: addressed,
          ),
        ),
        (settings: opus, effort: Effort.high, by: byRow),
      );
      expect(
        asWent(
          Allow.toCallTheModel(
            CallGoesAsStartingModel(sonnet, rules: rules),
            addressedTo: addressed,
          ),
        ),
        (
          settings: sonnet,
          effort: null,
          by: AllowedByStartingModel(rules: rules),
        ),
      );
      expect(
        asWent(
          Allow.toCallTheModel(
            CallGoesAsStartingModelAfterWithdrawal(
              sonnet,
              withdrawn: choiceDecision,
              rules: rules,
            ),
            addressedTo: addressed,
          ),
        ),
        (
          settings: sonnet,
          effort: null,
          by: AllowedByStartingModel(rules: rules),
        ),
      );
    },
  );

  test('a model call writes what it went as once, in grantedCall', () {
    expect(
      throughText(
        written(
          decided(
            reaches[4],
            Allow.toCallTheModel(
              CallGoesAsStartingModel(sonnet, rules: rules),
              addressedTo: addressed,
            ),
          ),
        ),
      ).asUncheckedMap()['decision'],
      {
        'allow': true,
        'grantedCall': {
          'startingModel': {
            'settings': {
              'signIn': 'nick-claude-team',
              'model': 'claude-sonnet-5-5',
            },
            'rules': rules.hex,
          },
        },
      },
    );
  });

  test('what each reach changes: nothing for a read, a model call or a '
      'reply; its origins, program or file otherwise', () {
    expect(
      [for (final reach in reaches) WhatAnActionChanges.of(reach)],
      [
        <WhatAnActionChanges>{},
        {ChangesFileAt(RelativePath('a.dart'))},
        {ChangesThroughProgram(ProgramName.parse('dart')!)},
        {ChangesAtOrigin(teams)},
        <WhatAnActionChanges>{},
        <WhatAnActionChanges>{},
        {ChangesAtOrigin(Origin.parse('https://graph.microsoft.com')!)},
        <WhatAnActionChanges>{},
      ],
    );
  });

  test(
    'a malformed may-have-run-before target is refused, naming the part',
    () {
      String? whyNot(Object? target) {
        try {
          readBack({
            ...throughText(
              written(
                decided(
                  reaches[0],
                  Deny(MayHaveRunBefore(changedTargets[0], previous: lease)),
                ),
              ),
            ).asUncheckedMap(),
            'decision': {
              'allow': false,
              'why': {
                'mayHaveRunBefore': {'target': target, 'previous': lease.hex},
              },
            },
          });
          return null;
        } on FormatException catch (e) {
          return e.message;
        }
      }

      const at = 'decided.decision.why.mayHaveRunBefore.target';
      expect(whyNot({'file': 'a.dart'}), isNull);
      for (final (target, said) in [
        ({'room': 'a'}, '$at: not a case: room'),
        ({'file': 'a.dart', 'program': 'dart'}, '$at: not one case'),
        ({'program': 42}, '$at.program: not a string'),
        ({'program': 'not a program'}, '$at.program: not a program'),
        ({'origin': 'ftp://x'}, '$at.origin'),
        ('file', '$at: not a case: file'),
      ]) {
        expect(whyNot(target), startsWith(said), reason: '$target');
      }
    },
  );

  test('a denial reads back to its reason and the words the model is told', () {
    for (final (reason, words) in [
      (NoRowCovers(rules: rules), 'no rule covers it'),
      (
        GrantWithdrawn(everyoneSonnet, allowedBefore: lease, rules: rules),
        'rule everyone-sonnet no longer covers it',
      ),
      (const NoRulesEntry(), 'no rules for this trajectory yet'),
      (
        MayHaveRunBefore(changedTargets[0], previous: lease),
        'an earlier action on https://smba.trafficmanager.net may have run '
            'partway, so a person must allow this one',
      ),
      (const RefusedByPerson('stopped'), 'stopped'),
    ]) {
      final back = readBack(written(decided(reaches[0], Deny(reason))));
      expect(
        switch (back.decision) {
          Deny(:final reason, :final why, :final by) => (
            reason.runtimeType,
            why,
            by,
          ),
          Allow() => null,
        },
        (reason.runtimeType, words, reason.by),
      );
    }
  });

  test('an allowed settings choice reads back as it was written, strictly', () {
    final json = throughText(allowedChoice.toJson());
    final back = AirlockAllowedCallSettingsChoice.fromJson(json);
    expect(jsonEncode(back.toJson()), jsonEncode(allowedChoice.toJson()));
    expect(back.effortChosen, Effort.high);
    expect(back.person, PersonName.parse('hart'));
    String? whyNot(String key, Object? value) {
      try {
        AirlockAllowedCallSettingsChoice.fromJson(
          throughText({...json.asUncheckedMap(), key: value}),
        );
        return null;
      } on FormatException catch (e) {
        return e.message;
      }
    }

    for (final (key, value, said) in [
      ('effortChosen', null, 'allowedChoice.effortChosen'),
      ('effortChosen', 'HIGH', 'allowedChoice.effortChosen: not an effort'),
      ('chooser', 'no colon', 'allowedChoice.chooser: not an actor'),
      ('row', '', 'allowedChoice.row: not a rule name'),
      ('settings', {'model': 'claude-opus-5-5'}, 'allowedChoice.settings'),
      ('extra', 1, 'allowedChoice: unexpected'),
    ]) {
      expect(whyNot(key, value), startsWith(said), reason: '$key: $value');
    }
  });

  test('a refused settings choice reads back as it was written, in each '
      'case', () {
    for (final reason in <ChoiceRefusal>[
      ChooserIsOnNoList(rules: rules),
      NoRowLetsPersonChoose(PersonName.parse('hart')!, rules: rules),
      const NoRulesEntry(),
      UnreadableRules(entry: rules),
    ]) {
      final refused = AirlockRefusedCallSettingsChoice(
        trajectoryId: idOf('started root'),
        choice: fixtureEntryId('a settings choice'),
        chooser: ActorId.parse('teams:t/hart')!,
        reason: reason,
      );
      final back = AirlockRefusedCallSettingsChoice.fromJson(
        throughText(refused.toJson()),
      );
      expect(jsonEncode(back.toJson()), jsonEncode(refused.toJson()));
      expect(back.reason.runtimeType, reason.runtimeType);
      expect(back.reason.why, reason.why);
    }
  });

  test('a withdrawn settings choice reads back as it was written, '
      'strictly', () {
    final withdrew = AirlockWithdrewCallSettingsChoice(
      trajectoryId: idOf('started root'),
      withdrawn: choiceDecision,
      rules: rules,
      settings: sonnet,
    );
    final json = throughText(withdrew.toJson());
    final back = AirlockWithdrewCallSettingsChoice.fromJson(json);
    expect(jsonEncode(back.toJson()), jsonEncode(withdrew.toJson()));
    expect(back.withdrawn, choiceDecision);
    String? whyNot(String key, Object? value) {
      try {
        AirlockWithdrewCallSettingsChoice.fromJson(
          throughText({...json.asUncheckedMap(), key: value}),
        );
        return null;
      } on FormatException catch (e) {
        return e.message;
      }
    }

    for (final (key, value, said) in [
      ('withdrawn', 'not hex', 'withdrewChoice.withdrawn: not an entry id'),
      ('rules', null, 'withdrewChoice.rules'),
      ('trajectory', '', 'withdrewChoice.trajectory: not a trajectory'),
      ('settings', {'model': 'claude-opus-5-5'}, 'withdrewChoice.settings'),
      ('extra', 1, 'withdrewChoice: unexpected'),
    ]) {
      expect(whyNot(key, value), startsWith(said), reason: '$key: $value');
    }
  });

  test('a malformed refused settings choice is refused, naming the part', () {
    final json = throughText(
      AirlockRefusedCallSettingsChoice(
        trajectoryId: idOf('started root'),
        choice: fixtureEntryId('a settings choice'),
        chooser: ActorId.parse('teams:t/hart')!,
        reason: NoRowLetsPersonChoose(PersonName.parse('hart')!, rules: rules),
      ).toJson(),
    );
    String? whyNot(String key, Object? value) {
      try {
        AirlockRefusedCallSettingsChoice.fromJson(
          throughText({...json.asUncheckedMap(), key: value}),
        );
        return null;
      } on FormatException catch (e) {
        return e.message;
      }
    }

    for (final (key, value, said) in [
      ('chooser', 'no colon', 'refusedChoice.chooser: not an actor'),
      ('choice', 'not hex', 'refusedChoice.choice: not an entry id'),
      ('reason', 'noRowLetsPersonChoose', 'refusedChoice.reason: not a case'),
      (
        'reason',
        {'noRulesEntry': <String, Object?>{}},
        'refusedChoice.reason.noRulesEntry',
      ),
      (
        'reason',
        {'noRowCovers': <String, Object?>{}},
        'refusedChoice.reason: not a case',
      ),
      (
        'reason',
        {
          'noRowLetsPersonChoose': {'person': '', 'rules': rules.hex},
        },
        'refusedChoice.reason.noRowLetsPersonChoose.person: not a person',
      ),
      (
        'reason',
        {
          'chooserIsOnNoList': {'rules': rules.hex, 'extra': 1},
        },
        'refusedChoice.reason.chooserIsOnNoList: unexpected',
      ),
      ('extra', 1, 'refusedChoice: unexpected'),
    ]) {
      expect(whyNot(key, value), startsWith(said), reason: '$key: $value');
    }
  });

  test('a malformed decision is refused, naming the part', () {
    final json = throughText(
      written(
        decided(
          reaches[0],
          Allow.withNoWebRequests(addressedTo: addressed, by: byRow),
        ),
      ),
    ).asUncheckedMap();
    String? whyNot(String key, Object? value) {
      try {
        readBack({...json, key: value});
        return null;
      } on FormatException catch (e) {
        return e.message;
      }
    }

    expect(whyNot('place', [3, 0, 1]), isNull);
    expect(whyNot('place', [3, 'reply', 1]), isNull);
    expect(whyNot('place', [3, 'model-call']), isNull);
    for (final (key, value, said) in [
      ('trajectory', 'x', 'decided.trajectory'),
      ('place', 3, 'decided.place: not a place'),
      ('place', [3, 0, -1], 'decided.place: not a place'),
      // As 0.14 wrote a place.
      ('place', [3, 1], 'decided.place: not a place'),
      // The proposal is the entry's parent line, never a key.
      ('proposed', proposed.hex, 'decided: unexpected (proposed)'),
      ('reach', {'program': 'delete', 'input': 'a'}, 'decided.reach.program'),
      ('reach', {'program': 'read', 'input': 42}, 'decided.reach.input'),
      ('reach', 'read a.dart', 'decided.reach'),
      (
        'reach',
        {'program': 'read', 'input': 'a.dart', 'as': 'root'},
        'decided.reach: unexpected',
      ),
      ('signedBy', 'the airlock', 'decided: unexpected'),
      ('decision', {'allow': true, 'by': 'robot'}, 'decided.decision.by'),
      (
        'decision',
        {'allow': false, 'why': 'no'},
        'decided.decision.why: not a case: no',
      ),
      (
        'decision',
        {'allow': false, 'why': 'noRulesEntry', 'by': 'rules'},
        'decided.decision: unexpected',
      ),
      (
        'decision',
        {
          'allow': true,
          'by': 'person',
          'grantedCall': {
            'startingModel': {'settings': sonnet.toJson(), 'rules': rules.hex},
          },
        },
        'decided.decision: grants a model call and something else',
      ),
      (
        'decision',
        {
          'allow': true,
          'grantedCall': {
            'choice': {
              'decision': choiceDecision.hex,
              'settings': opus.toJson(),
              'row': 'everyone-sonnet',
              'rules': rules.hex,
            },
          },
        },
        'decided.decision.grantedCall.choice.effort',
      ),
      (
        'decision',
        {
          'allow': true,
          'grantedCall': {'chosenByRobot': <String, Object?>{}},
        },
        'decided.decision.grantedCall: not a case: chosenByRobot',
      ),
      (
        'decision',
        {
          'allow': true,
          'by': 'person',
          'grantedReply': {
            'to': encodeReplyEndpoint(ownSlack),
            'asSignIn': 'hart-bot',
            'pieces': ['hello'],
          },
        },
        'decided.decision.by: a reply is allowed by a row',
      ),
      (
        'decision',
        {
          'allow': true,
          'by': {
            'person': <String, Object?>{'until': 'tomorrow'},
          },
        },
        'decided.decision.by.person: carries no value',
      ),
      (
        'decision',
        {
          'allow': false,
          'why': {
            'noRulesEntry': <String, Object?>{'rules': rules.hex},
          },
        },
        'decided.decision.why.noRulesEntry: carries no value',
      ),
      (
        'decision',
        {
          'allow': false,
          'why': {'refusedByRules': 3},
        },
        'decided.decision.why: its words are not a string',
      ),
      (
        'decision',
        {
          'allow': true,
          'by': {
            'startingModel': {'rules': rules.hex},
          },
        },
        'decided.decision.by: only a model call is allowed by the starting '
            'model',
      ),
      (
        'decision',
        {
          'allow': true,
          'by': {
            'row': {'rule': 'everyone-sonnet', 'rules': rules.hex},
          },
          'grantedReply': {
            'to': encodeReplyEndpoint(ownSlack),
            'asSignIn': 'hart-bot',
            'until': 'tomorrow',
          },
        },
        'decided.decision.grantedReply: unexpected',
      ),
      (
        'decision',
        {
          'allow': true,
          'grantedCall': null,
          'by': {
            'row': {'rule': 'everyone-sonnet', 'rules': rules.hex},
          },
        },
        'decided.decision.grantedCall: null',
      ),
      ('decision', {'allow': true, 'by': null}, 'decided.decision.by: null'),
      (
        'decision',
        {'allow': false, 'why': 'noRulesEntry', 'reliedOn': null},
        'decided.decision.reliedOn: null',
      ),
      (
        'decision',
        {
          'allow': true,
          'grantedRedirects': [
            {'rule': 'none'},
          ],
          'grantedReply': {
            'to': encodeReplyEndpoint(ownSlack),
            'asSignIn': 'hart-bot',
          },
        },
        'decided.decision: grants both redirect rules and a reply',
      ),
      (
        'decision',
        {
          'allow': true,
          'grantedReply': {'to': encodeReplyEndpoint(ownSlack)},
        },
        'decided.decision.grantedReply.asSignIn',
      ),
      (
        'decision',
        {
          'allow': true,
          'by': 'person',
          'grantedRedirects': [
            {'rule': 'to', 'to': 'http://downloads.example'},
          ],
        },
        'decided.decision.grantedRedirects[0].to',
      ),
      (
        'decision',
        {
          'allow': true,
          'by': 'person',
          'grantedPathPrefixes': ['/v3/'],
        },
        'decided.decision: unexpected (grantedPathPrefixes)',
      ),
    ]) {
      expect(whyNot(key, value), startsWith(said), reason: '$key: $value');
    }
  });
}

/// What [decision] was made by; null for an allow no rule governs.
Object? byOf(Decision decision) => switch (decision) {
  Allow(:final by) => by,
  Deny(:final by) => by,
};
