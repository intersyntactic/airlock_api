import 'dart:convert';
import 'dart:typed_data';

import 'package:is_airlock_api/is_airlock_api.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_file_request_vocabulary/is_file_request_vocabulary.dart';
import 'package:is_logbook_format/is_logbook_format.dart'
    show DecisionBody, DenyHead;
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_pool_user_vocabulary/is_pool_user_vocabulary.dart' show Suit;
import 'package:is_program_request_vocabulary/is_program_request_vocabulary.dart';
import 'package:is_relative_path_vocabulary/is_relative_path_vocabulary.dart';
import 'package:is_shapes/testing.dart';
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

final suit = Suit.parse('suit-1')!;
final otherSuit = Suit.parse('suit-2')!;
final trajectoryId = idOf('started root');
final PlaceInTrajectory place = ProposedForAnIntent.at(3, 0, 1);
final until = DateTime.utc(2026, 12, 7, 12);
final admission = fixtureEntryId('the admission');
final makeup = AllowedByMakeup(admission: admission);
final claudeCodeDriver = DriverPoolName.parse('claude-code-driver')!;

final notes = FileText(RelativePath('notes.txt'), 'the secret text');
final git = ProgramName.parse('git')!;
final downloads = Origin.parse('https://downloads.example')!;
final modelCall = ModelRequestEntryId(
  request: fixtureEntryId('a model request'),
);
final content = ReplyContent(text: ReplyText.parse('done')!);

final teamsEndpoint = RepliesUnderWebAddress(
  AddressPrefix.of(teams, PathPrefix.parse('/v3/conversations/c/')!),
);
final slackEndpoint = RepliesWithPinnedBodyFields.at(
  origin: Origin.parse('https://slack.com')!,
  path: WebPath.parse('/api/chat.postMessage')!,
  pinned: PinnedBodyFields.pinning({
    BodyFieldName.parse('channel')!: 'C123',
  }, textField: BodyFieldName.parse('text')!)!,
)!;

/// Draws one Teams message of the reply's text.
final class _TeamsWriter
    implements WritesReplyRequests<RepliesUnderWebAddress> {
  @override
  List<ProposedRequest> draw(
    RepliesUnderWebAddress to,
    TrajectoryId trajectory,
    ReplyContent content,
  ) => [
    ProposedRequest.change(
      teams,
      method: ChangingMethod.post,
      path: conversation,
      body: RequestBody(teamsMessageOf(content.text.value), ContentType.json),
    ),
  ];

  @override
  Outcome<ServerAssignedMessageId> posted(WebResponse response) =>
      const NothingRan('not posted in a test');
}

/// Draws the reply's text as one Slack message.
final class _SlackWriter implements WritesPinnedBodyReplyRequests {
  @override
  Set<({Origin origin, WebPath path})> get addresses => {
    (origin: slackEndpoint.origin, path: slackEndpoint.path),
  };

  @override
  List<ReplyText> draw(
    RepliesWithPinnedBodyFields to,
    TrajectoryId trajectory,
    ReplyContent content,
  ) => [content.text];

  @override
  Outcome<ServerAssignedMessageId> posted(WebResponse response) =>
      const NothingRan('not posted in a test');
}

final toTeams = UnderWebAddressWithWriter(teamsEndpoint, _TeamsWriter());
final toSlack = PinnedBodyWithWriter(slackEndpoint, _SlackWriter());

/// [program] on [input] as the logbook stores the proposal.
Uint8List stored<I, O>(Program<I, O> program, I input) => utf8.encode(
  '${ActionProposedByAgentLoop.kind}\n-\n${program.proposal(input, at: place)}',
);

/// [program] on [input] read as a proposal on this test's trajectory.
ProposalToDecide proposalOf<I, O>(
  Program<I, O> program,
  I input, {
  ReplyEndpointWithWriter? reply,
  Suit? on,
}) => switch (ProposalToDecide.read(stored(program, input), (
  id: trajectoryId,
  suit: on ?? suit,
  reply: reply,
))) {
  final ProposalToDecide proposal => proposal,
  NotAProposalToDecide(:final why) => fail('not a proposal: $why'),
};

/// The model driver for the one sign-in this test deploys one for.
DriverPoolName? modelPools(ModelSignInName signIn) =>
    signIn.name == 'nick-claude-team' ? claudeCodeDriver : null;

/// [proposal] decided with every callback granting, unless given.
AirlockDecisionOnAction decide(
  ProposalToDecide proposal, {
  Blocked? blocked,
  ReadRuling? read,
  StartRuling? start,
  WebRequestsRuling? web,
  FetchRuling? fetch,
  ModelCallRuling? model,
  DriverPoolName? Function(ModelSignInName signIn)? modelPoolOf,
}) => proposal.decided(
  validUntil: until,
  blocked: blocked ?? {},
  modelPoolOf: modelPoolOf ?? modelPools,
  onRead: (_) => read ?? const GrantRead(by: null),
  onWrite: (_) => GrantWrite(by: byRow),
  onStart: (_) => start ?? GrantStart(by: makeup),
  onWebRequests: (_) =>
      web ??
      GrantWebRequests(
        ruleFor: (_) => (rule: const FollowsNoRedirect(), by: byRow),
      ),
  onFetch: (_) =>
      fetch ??
      const GrantFetch(rule: FollowsNoRedirect(), by: AllowedByPerson()),
  onModelCall: (_) =>
      model ?? GrantModelCall(CallGoesAsStartingModel(sonnet, rules: rules)),
  onReply: (_) => GrantReply(signIn: hart, by: byRow),
);

/// One proposal of each case.
List<ProposalToDecide> eachCase() => [
  proposalOf(Program.read, RelativePath('a.dart')),
  proposalOf(Program.readBytes, RelativePath('a.docx')),
  proposalOf(Program.write, notes),
  proposalOf(Executable(git), const Args(['status'])),
  proposalOf(Program.makeWebRequests, ChangingRequests.of([teamsPost('hi')])!),
  proposalOf(Program.fetch, WebFetch(teams, keep: BodyToKeep.text)),
  proposalOf(Program.askTheModel, modelCall),
  proposalOf(Program.replyToOwnConversation, content, reply: toTeams),
  proposalOf(Program.replyToOwnConversation, content, reply: toSlack),
];

/// [d] read back from its own entry body.
AirlockDecisionOnAction throughBody(
  AirlockDecisionOnAction d, {
  DriverPool? servedBy,
}) =>
    AirlockDecisionOnAction.fromEntryBody(d.toEntryBody(), servedBy: servedBy);

/// Why [body] is refused; null when it reads.
String? whyNot(Uint8List body, {DriverPool? servedBy}) {
  try {
    AirlockDecisionOnAction.fromEntryBody(body, servedBy: servedBy);
    return null;
  } on FormatException catch (e) {
    return e.message;
  }
}

/// [d]'s body with its JSON line's `decision` replaced by [decision], and
/// its head's pool by [pool] when given.
Uint8List rewritten(
  AirlockDecisionOnAction d,
  Object? decision, {
  DriverPoolName? pool,
}) {
  final parsed = DecisionBody.parse(d.toEntryBody())!;
  final json = jsonDecode(
    utf8.decode(parsed.rest),
  ) as Map<String, Object?>; // cast-ok: a test reads back the object it wrote
  return DecisionBody(parsed.proposal, switch ((parsed.head, pool)) {
    (final AllowHead head, final pool?) => AllowHead(pool, head.validUntil),
    (final head, _) => head,
  }, utf8.encode('${jsonEncode({...json, 'decision': decision})}\n')).encode();
}

/// [d]'s decision as its JSON line holds it.
Map<String, Object?> decisionJson(AirlockDecisionOnAction d) {
  final parsed = DecisionBody.parse(d.toEntryBody())!;
  final json = jsonDecode(
    utf8.decode(parsed.rest),
  ) as Map<String, Object?>; // cast-ok: a test reads back the object it wrote
  return json['decision']! as Map<String, Object?>; // cast-ok: as written above
}

/// Records each method it is handed and what with.
final class _Records implements CarriesOutEachProgram {
  final handed = <String>[];

  Future<Outcome<T>> _record<T>(String what) async {
    handed.add(what);
    return const NothingRan('recorded');
  }

  @override
  Future<Outcome<ReadResult>> readFile(RelativePath path) =>
      _record('readFile ${path.value}');

  @override
  Future<Outcome<BytesReadResult>> readFileBytes(RelativePath path) =>
      _record('readFileBytes ${path.value}');

  @override
  Future<Outcome<Wrote>> writeFile(FileText file) =>
      _record('writeFile ${file.path.value}');

  @override
  Future<Outcome<ExecResult>> runExecutable(ProgramName program, Args args) =>
      _record('runExecutable ${program.value} ${args.args}');

  @override
  Future<Outcome<List<WebResponse>>> makeWebRequests(
    List<GrantedRequest> requests,
  ) => _record(
    'makeWebRequests ${[for (final r in requests) r.proposed.origin.value]}',
  );

  @override
  Future<Outcome<WebResponse>> fetchFromWeb(GrantedRequest fetch) =>
      _record('fetchFromWeb ${fetch.proposed.origin.value}');

  @override
  Future<Outcome<ModelReply>> askTheModel(
    ModelRequestEntryId call,
    CallSettingsGranted granted,
  ) => _record('askTheModel ${granted.settings.model.value}');

  @override
  Future<Outcome<List<PostedMessage>>> replyToOwnConversation(
    GrantedReply granted,
  ) => _record('replyToOwnConversation ${granted.asSignIn.name}');
}

void main() {
  test('each case is built from its proposal and addressed to its kind of '
      'pool', () async {
    final decided = [for (final p in eachCase()) decide(p).decision];
    expect(
      [for (final d in decided) d.runtimeType],
      [
        AllowedRead,
        AllowedReadBytes,
        AllowedWrite,
        AllowedStart,
        AllowedWebRequests,
        AllowedFetch,
        AllowedModelCall,
        AllowedReply,
        AllowedReply,
      ],
    );
    expect(
      [
        for (final d in decided)
          switch (d) {
            final Allow<Object?> allow => allow.addressedTo.pool.name,
            Deny() => 'deny',
          },
      ],
      [
        'file-driver-suit-1',
        'file-driver-suit-1',
        'file-driver-suit-1',
        'program-driver-suit-1',
        'web-driver',
        'web-driver',
        'claude-code-driver',
        'web-driver',
        'web-driver',
      ],
    );
    final by = _Records();
    for (final d in decided) {
      if (d case final Allow<Object?> allow) await allow.carryOut(by);
    }
    expect(by.handed, [
      'readFile a.dart',
      'readFileBytes a.docx',
      'writeFile notes.txt',
      'runExecutable git [status]',
      'makeWebRequests [https://smba.trafficmanager.net]',
      'fetchFromWeb https://smba.trafficmanager.net',
      'askTheModel claude-sonnet-5-5',
      'replyToOwnConversation hart-bot',
      'replyToOwnConversation hart-bot',
    ]);
  });

  test('every decision reads back to the same bytes, its head saying allow '
      'or deny', () {
    final decisions = [
      for (final p in eachCase()) decide(p),
      decide(
        proposalOf(Program.read, RelativePath('a.dart')),
        read: Refuse(NoRowCovers(rules: rules), reliedOn: [admission]),
      ),
    ];
    for (final d in decisions) {
      final body = d.toEntryBody();
      final back = AirlockDecisionOnAction.fromEntryBody(body);
      expect(back.toEntryBody(), body, reason: d.describe());
      expect(back.trajectoryId, trajectoryId);
      expect(back.place, place);
      expect(back.decision.runtimeType, d.decision.runtimeType);
      expect(
        DecisionBody.parse(body)!.head,
        d.decision is Deny ? same(DenyHead.deny) : isA<AllowHead>(),
      );
    }
    final denied = decisions.last.decision;
    expect(denied, isA<Deny>());
    expect(denied.reliedOn, [admission]);
  });

  test('an allow keeps exactly what its proposal asked: the write, the '
      'program and its args, each request', () {
    final write = decide(proposalOf(Program.write, notes)).decision;
    expect(write, isA<AllowedWrite>());
    final written = (write as AllowedWrite).file; // cast-ok: checked above
    expect((written.path, written.text), (notes.path, notes.text));
    final start =
        decide(proposalOf(Executable(git), const Args(['log', '-1']))).decision
            as AllowedStart; // cast-ok: a start proposal decided granting
    expect((start.program, start.by), (git, makeup));
    expect(start.args.args, ['log', '-1']);
    final web =
        decide(
              proposalOf(
                Program.makeWebRequests,
                ChangingRequests.of([teamsPost('a'), teamsPost('b')])!,
              ),
            ).decision
            as AllowedWebRequests; // cast-ok: a web proposal decided granting
    expect(
      [for (final r in web.granted.requests) r.request.proposed.body?.text],
      [teamsMessageOf('a'), teamsMessageOf('b')],
    );
    expect([for (final r in web.granted.requests) r.by], [byRow, byRow]);
  });

  test('a driver reads only an allow addressed to its own pool, and no '
      'deny', () {
    final write = decide(proposalOf(Program.write, notes));
    expect(
      throughBody(write, servedBy: FilePool(suit)).decision,
      isA<AllowedWrite>(),
    );
    expect(
      whyNot(write.toEntryBody(), servedBy: FilePool(otherSuit)),
      'decided: addressed to file-driver-suit-1, not file-driver-suit-2',
    );
    expect(
      whyNot(write.toEntryBody(), servedBy: WebPool.web),
      'decided: addressed to file-driver-suit-1, not web-driver',
    );
    final model = decide(proposalOf(Program.askTheModel, modelCall));
    expect(
      throughBody(model, servedBy: ModelPool.named(claudeCodeDriver)).decision,
      isA<AllowedModelCall>(),
    );
    final denied = decide(
      proposalOf(Program.write, notes),
      blocked: {
        StoppedPartwayAt(admission, {ChangesFileAt(notes.path)}),
      },
    );
    expect(
      whyNot(denied.toEntryBody(), servedBy: FilePool(suit)),
      'decided: a deny, which no driver takes',
    );
  });

  test('a cross-kind mix has no encoding', () {
    final write = decide(proposalOf(Program.write, notes));
    final json = decisionJson(write);
    final writeCase =
        json['write']! as Map<String, Object?>; // cast-ok: as written
    final fetch = decide(
      proposalOf(Program.fetch, WebFetch(teams, keep: BodyToKeep.text)),
    );
    final fetchCase = decisionJson(fetch)['fetch'];
    for (final (body, said) in [
      // A write under the web pool.
      (
        rewritten(write, json, pool: WebPool.web.name),
        'decided.decision.write: addressed to web-driver, which is not a pool '
            'of its kind',
      ),
      // A model call under a suit's file pool.
      (
        rewritten(
          decide(proposalOf(Program.askTheModel, modelCall)),
          decisionJson(decide(proposalOf(Program.askTheModel, modelCall))),
          pool: filePoolOf(suit),
        ),
        'decided.decision.model: addressed to file-driver-suit-1, which is '
            'not a pool of its kind',
      ),
      // A write carrying a fetch's request.
      (
        rewritten(write, {
          'write': {...writeCase, 'request': fetchCase},
        }),
        'decided.decision.write: unexpected',
      ),
      // Two cases in one decision.
      (
        rewritten(write, {'write': writeCase, 'fetch': fetchCase}),
        'decided.decision: not one case',
      ),
      // A start's by on a write.
      (
        rewritten(write, {
          'write': {
            ...writeCase,
            'by': {
              'makeup': {'admission': admission.hex},
            },
          },
        }),
        'decided.decision.write.by: not a row or the person',
      ),
    ]) {
      expect(whyNot(body), startsWith(said));
    }
  });

  test('a model call goes to the driver its sign-in maps to, and one no '
      'driver serves is denied as a grant that does not fit', () {
    final noDriver = decide(
      proposalOf(Program.askTheModel, modelCall),
      modelPoolOf: (_) => null,
    ).decision;
    expect(noDriver, isA<Deny>());
    expect(
      (noDriver as Deny).reason, // cast-ok: checked above
      isA<GrantDoesNotFit>(),
    );
    expect(noDriver.why, contains('nick-claude-team'));
    // A deployment map naming a suit's file pool names no model driver.
    final notAModelPool = decide(
      proposalOf(Program.askTheModel, modelCall),
      modelPoolOf: (_) => filePoolOf(suit),
    ).decision;
    expect(notAModelPool, isA<Deny>());
  });

  test('a reply is drawn from its own content to the endpoint on record, as '
      'the ruling\'s sign-in', () {
    final teamsReply =
        decide(
              proposalOf(
                Program.replyToOwnConversation,
                content,
                reply: toTeams,
              ),
            ).decision
            as AllowedReply; // cast-ok: a reply decided granting
    final granted =
        teamsReply.granted
            as GrantedReplyUnderWebAddress; // cast-ok: a Teams endpoint
    expect(granted.to, same(teamsEndpoint));
    expect(
      [
        for (final r in granted.requests)
          (r.proposed.signIn, r.proposed.body?.text),
      ],
      [(hart, teamsMessageOf('done'))],
    );
    expect(teamsReply.by, byRow);
  });

  test('a reply through a driver is denied as a grant that does not fit, '
      'and a trajectory with no endpoint is refused', () {
    final whatsApp = decide(
      proposalOf(
        Program.replyToOwnConversation,
        content,
        reply: ThroughDriverEndpoint(ownWhatsApp),
      ),
    ).decision;
    expect(switch (whatsApp) {
      Deny(:final reason) => reason,
      Allow<Object?>() => null,
    }, isA<GrantDoesNotFit>());
    expect(
      (whatsApp as Deny).why,
      'no driver sends a reply to this endpoint',
    ); // cast-ok: checked above
    final none = decide(proposalOf(Program.replyToOwnConversation, content))
        .decision;
    expect(
      (none as Deny).reason,
      isA<RefusedByRules>(),
    ); // cast-ok: no endpoint
    expect(none.why, 'no reply endpoint');
  });

  test('a reply never blocks and is never blocked', () {
    final reply = decide(
      proposalOf(Program.replyToOwnConversation, content, reply: toTeams),
      blocked: {
        StoppedPartwayAt(admission, {
          ChangesAtOrigin(teams),
          const ChangesAnything(),
        }),
      },
    ).decision;
    expect(reply, isA<AllowedReply>());
    expect(changesOf(reply), isEmpty);
  });

  group('blocking', () {
    final first = fixtureEntryId('the first partial');
    final second = fixtureEntryId('the second partial');
    final inFlight = fixtureEntryId('an allow in flight');
    final file = ChangesFileAt(notes.path);

    Decision writeUnder(Blocked blocked) =>
        decide(proposalOf(Program.write, notes), blocked: blocked).decision;

    test('two partials on one target: clearing one leaves it blocked', () {
      final both = {
        StoppedPartwayAt(first, {file}),
        StoppedPartwayAt(second, {file}),
      };
      expect(both, hasLength(2));
      expect(switch (writeUnder(both)) {
        Deny(reason: MayHaveRunBefore(:final previous)) => previous,
        _ => null,
      }, first);
      final firstCleared = {...both}..remove(StoppedPartwayAt(first, {}));
      expect(switch (writeUnder(firstCleared)) {
        Deny(reason: MayHaveRunBefore(:final previous)) => previous,
        _ => null,
      }, second);
      expect(writeUnder({}), isA<AllowedWrite>());
    });

    test('an allow in flight gives WaitsOn, and a partial run comes first', () {
      expect(
        switch (writeUnder({
          InFlight(inFlight, {file}),
        })) {
          Deny(reason: WaitsOn(:final allow, :final target)) => (allow, target),
          _ => null,
        },
        (inFlight, file),
      );
      expect(switch (writeUnder({
        InFlight(inFlight, {file}),
        StoppedPartwayAt(first, {file}),
      })) {
        Deny(:final reason) => reason,
        Allow<Object?>() => null,
      }, isA<MayHaveRunBefore>());
      // Another file isn't blocked.
      expect(
        writeUnder({
          InFlight(inFlight, {ChangesFileAt(RelativePath('other.txt'))}),
        }),
        isA<AllowedWrite>(),
      );
    });

    test('a start that stopped partway blocks every change', () {
      final startPartial = {
        StoppedPartwayAt(first, {
          ChangesThroughProgram(git),
          const ChangesAnything(),
        }),
      };
      expect(writeUnder(startPartial), isA<Deny>());
      expect(
        decide(
          proposalOf(Program.fetch, WebFetch(teams, keep: BodyToKeep.text)),
          blocked: startPartial,
        ).decision,
        isA<Deny>(),
      );
      expect(
        decide(
          proposalOf(Executable(git), const Args(['status'])),
          blocked: startPartial,
        ).decision,
        isA<Deny>(),
      );
    });

    test('a start is blocked only through its own program', () {
      final start = proposalOf(Executable(git), const Args(['status']));
      expect(
        decide(
          start,
          blocked: {
            StoppedPartwayAt(first, {file, ChangesAtOrigin(teams)}),
            InFlight(inFlight, {const ChangesAtAnyOrigin()}),
          },
        ).decision,
        isA<AllowedStart>(),
      );
      expect(switch (decide(
        start,
        blocked: {
          StoppedPartwayAt(first, {ChangesThroughProgram(git)}),
        },
      ).decision) {
        Deny(reason: MayHaveRunBefore(:final target)) => target,
        _ => null,
      }, ChangesThroughProgram(git));
    });

    test('ChangesAnything blocks every target and is blocked by none', () {
      const anything = ChangesAnything();
      final targets = <WhatAnActionChanges>[
        file,
        ChangesAtOrigin(teams),
        ChangesThroughProgram(git),
        const ChangesAtAnyOrigin(),
        anything,
      ];
      expect([for (final t in targets) anything.blocks(t)], everyElement(true));
      expect([
        for (final t in targets.take(4)) t.blocks(anything),
      ], everyElement(false));
    });

    test('any origin blocks every origin, both ways, and no file', () {
      const any = ChangesAtAnyOrigin();
      expect(any.blocks(ChangesAtOrigin(teams)), isTrue);
      expect(ChangesAtOrigin(teams).blocks(any), isTrue);
      expect(any.blocks(file), isFalse);
      expect(
        ChangesAtOrigin(teams).blocks(ChangesAtOrigin(downloads)),
        isFalse,
      );
    });
  });

  test('what an allow changes counts every origin its redirect rules can '
      'reach', () {
    final toDownloads = decide(
      proposalOf(
        Program.makeWebRequests,
        ChangingRequests.of([teamsPost('a')])!,
      ),
      web: GrantWebRequests(
        ruleFor: (_) => (rule: RedirectsTo.of([downloads])!, by: byRow),
      ),
    ).decision;
    expect(changesOf(toDownloads), {
      ChangesAtOrigin(teams),
      ChangesAtOrigin(downloads),
    });
    final anywhere = decide(
      proposalOf(Program.fetch, WebFetch(downloads, keep: BodyToKeep.text)),
      fetch: const GrantFetch(
        rule: RedirectsToAnyPublicSite(),
        by: AllowedByPerson(),
      ),
    ).decision;
    expect(changesOf(anywhere), {
      ChangesAtOrigin(downloads),
      const ChangesAtAnyOrigin(),
    });
    expect(
      changesOf(decide(proposalOf(Program.read, RelativePath('a'))).decision),
      isEmpty,
    );
  });

  test('a redirect rule its request can not follow is a grant that does not '
      'fit, never an allow', () {
    // Any public site is never paired with a request that has a sign-in.
    final signed = decide(
      proposalOf(
        Program.makeWebRequests,
        ChangingRequests.of([teamsPost('a')])!,
      ),
      web: GrantWebRequests(
        ruleFor: (_) => (rule: const RedirectsToAnyPublicSite(), by: byRow),
      ),
    ).decision;
    expect(
      (signed as Deny).reason,
      isA<GrantDoesNotFit>(),
    ); // cast-ok: checked by type
  });

  test("a proposal's id is the hash of what the logbook stored, header and "
      'body', () {
    final bytes = stored(Program.read, RelativePath('a.dart'));
    final read = ProposalToDecide.read(bytes, (
      id: trajectoryId,
      suit: suit,
      reply: null,
    ));
    expect(read.id.hex, ObjectId.of(bytes).hex);
    final elsewhere = utf8.encode(
      '${ActionProposedByAgentLoop.kind}\n${read.id.hex}\n'
      '${Program.read.proposal(RelativePath('a.dart'), at: place)}',
    );
    expect(
      ProposalToDecide.read(elsewhere, (
        id: trajectoryId,
        suit: suit,
        reply: null,
      )).id,
      isNot(read.id),
    );
    for (final (bytes, why) in [
      (utf8.encode('no header'), 'not a logbook request'),
      (utf8.encode('other-kind\n-\n{}'), 'not a proposal'),
      (
        utf8.encode('${ActionProposedByAgentLoop.kind}\n-\n{"program": 1}'),
        'not a proposal',
      ),
    ]) {
      expect(switch (ProposalToDecide.read(bytes, (
        id: trajectoryId,
        suit: suit,
        reply: null,
      ))) {
        NotAProposalToDecide(:final why) => why,
        ProposalToDecide() => null,
      }, why);
    }
  });

  test("a deny's reason reads back, the new cases among them", () {
    for (final reason in <DenialReason>[
      MayHaveRunBefore(const ChangesAnything(), previous: admission),
      MayHaveRunBefore(const ChangesAtAnyOrigin(), previous: admission),
      WaitsOn(ChangesFileAt(notes.path), allow: admission),
      const GrantDoesNotFit('a redirect rule can not be granted'),
      NoRowCovers(rules: rules),
      const RefusedByPerson('stopped'),
    ]) {
      final d = decide(
        proposalOf(Program.read, RelativePath('a.dart')),
        read: Refuse(reason),
      );
      final back =
          throughBody(d).decision as Deny; // cast-ok: decided as a deny
      expect(
        (back.reason.runtimeType, back.why, back.by),
        (reason.runtimeType, reason.why, reason.by),
      );
      expect(back.reach, isA<Reads>());
    }
  });

  test('a program argument cannot forge a pool line', () {
    final forging = decide(
      proposalOf(
        Executable(git),
        const Args(['x\npool other-pool\nvalid-until 0\n{"forged": true}']),
      ),
    );
    final head =
        DecisionBody.parse(forging.toEntryBody())!.head
            as AllowHead; // cast-ok: decided as an allow
    expect(head.pool, programPoolOf(suit));
    expect(head.validUntil, until);
  });

  test("describing a decision never prints a write's text", () {
    final line = decide(proposalOf(Program.write, notes)).describe();
    expect(line, contains('notes.txt'));
    expect(line, isNot(contains(notes.text)));
  });

  test('a malformed decision is refused, naming the part', () {
    final read = decide(proposalOf(Program.read, RelativePath('a.dart')));
    final readCase =
        decisionJson(read)['read']!
            as Map<String, Object?>; // cast-ok: as written
    for (final (decision, said) in [
      ({'remove': readCase}, 'decided.decision: not a case: remove'),
      ('read', 'decided.decision: not a case: read'),
      (
        {
          'read': {...readCase, 'path': 42},
        },
        'decided.decision.read.path',
      ),
      (
        {
          'read': {...readCase, 'by': null},
        },
        'decided.decision.read.by: null',
      ),
      (
        {
          'read': {
            ...readCase,
            'by': {
              'startingModel': {'rules': rules.hex},
            },
          },
        },
        'decided.decision.read.by: not a row or the person',
      ),
      (
        {
          'read': {
            ...readCase,
            'reliedOn': ['not hex'],
          },
        },
        'decided.decision.read.reliedOn[0]: not an entry id',
      ),
    ]) {
      expect(whyNot(rewritten(read, decision)), startsWith(said));
    }
  });

  test('changing requests are never empty and never a GET', () {
    expect(ChangingRequests.of([]), isNull);
    expect(
      ChangingRequests.of([
        teamsPost('a'),
        ProposedRequest.get(teams, path: conversation),
      ]),
      isNull,
    );
    final post = teamsPost('a');
    expect(ChangingRequests.of([post])?.requests.single, same(post));
  });
}
