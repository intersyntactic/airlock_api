import 'dart:convert';
import 'dart:typed_data';

import 'package:is_airlock_api/is_airlock_api.dart';
import 'package:is_content_id/is_content_id.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_file_request_vocabulary/is_file_request_vocabulary.dart';
import 'package:is_logbook_format/is_logbook_format.dart'
    show AllowHead, DecisionBody, DenyHead, DriverName;
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_pool_user_vocabulary/is_pool_user_vocabulary.dart' show Suit;
import 'package:is_program_request_vocabulary/is_program_request_vocabulary.dart';
import 'package:is_relative_path_vocabulary/is_relative_path_vocabulary.dart';
import 'package:is_shapes/is_shapes.dart';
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
final claudeCodeDriver = DriverName.parse('claude-code-driver')!;

final notes = FileText(RelativePath('notes.txt'), 'the secret text');
final git = ProgramName.parse('git')!;
final downloads = Origin.parse('https://downloads.example')!;
final modelEntries = modelRequestOf(['You are terse.'], ['Say hi.', ' Now.']);
final modelCall = modelEntries.call;
final modelRead = ModelRequestAsRead.of(
  modelCall,
  modelEntries.entries,
) as ModelRequestAsRead; // cast-ok: its entries are as named

/// One refusal of each kind: a request missing, of another kind, or
/// unreadable; a piece missing; and a text not matching its hash.
List<ModelRequestNotAsNamed> modelRequestRefusals() {
  final system = pieceSaying('You are terse.');
  final hi = pieceSaying('Say hi.');
  ModelRequestNotAsNamed refused(
    ({ModelRequestEntryId call, Uint8List request}) named,
    List<Uint8List> pieces,
  ) =>
      ModelRequestAsRead.of(named.call, [named.request, ...pieces])
          as ModelRequestNotAsNamed; // cast-ok: each one is spoiled
  ({ModelRequestEntryId call, Uint8List request}) naming({
    String requestText = 'Say hi.',
    String kind = ModelRequestFromPieces.kind,
  }) => requestNaming(
    systemPrompt: [system],
    systemPromptText: 'You are terse.',
    request: [hi],
    requestText: requestText,
    kind: kind,
  );
  final unreadable = storedEntry(ModelRequestFromPieces.kind, '[]');
  return [
    ModelRequestAsRead.of(naming().call, [system, hi])
        as ModelRequestNotAsNamed, // cast-ok: its request is missing
    refused(naming(kind: 'other'), [system, hi]),
    refused((
      call: ModelRequestEntryId(request: idOfStored(unreadable)),
      request: unreadable,
    ), []),
    refused(naming(), [system]),
    refused(naming(requestText: 'Say bye.'), [system, hi]),
  ];
}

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
      keep: BodyToKeep.text,
    ),
  ];

  @override
  CreationReadingRule get readingRule => teamsReadingRule;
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
  CreationReadingRule get readingRule => slackReadingRule;
}

final toTeams = UnderWebAddressWithWriter(teamsEndpoint, _TeamsWriter());
final toSlack = PinnedBodyWithWriter(slackEndpoint, _SlackWriter());

/// [program] on [input] as the logbook stores the proposal.
Uint8List stored<I, O extends Object>(
  Program<I, O> program,
  I input,
) => utf8.encode(
  '${ActionProposedByAgentLoop.kind}\n-\n${program.proposal(input, at: place)}',
);

/// [program] on [input] read as a proposal on this test's trajectory.
ProposalToDecide proposalOf<I, O extends Object>(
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
ModelDriver? modelDrivers(ModelSignInName signIn) =>
    signIn.name == 'nick-claude-team'
    ? ModelDriver.named(claudeCodeDriver)
    : null;

/// [proposal] decided with every callback granting, unless given.
AirlockDecisionOnAction decide(
  ProposalToDecide proposal, {
  Blocked? blocked,
  ReadRuling? read,
  StartRuling? start,
  WebRequestsRuling? web,
  FetchRuling? fetch,
  ModelCallRuling? model,
  ModelDriver? Function(ModelSignInName signIn)? modelDriverOf,
}) => proposal.decided(
  validUntil: until,
  blocked: blocked ?? {},
  modelDriverOf: modelDriverOf ?? modelDrivers,
  onRead: (_) => read ?? const GrantRead(by: null),
  onWrite: (_) => GrantWrite(by: byRow),
  onStart: (_) => start ?? GrantStart(by: makeup),
  onWebRequests: (_) =>
      web ??
      GrantWebRequests(
        ruleFor: (_) => (
          rule: const FollowsNoRedirect(),
          keeps: const KeepsWholeBody(),
          by: byRow,
        ),
      ),
  onFetch: (_) =>
      fetch ??
      const GrantFetch(
        rule: FollowsNoRedirect(),
        keeps: KeepsWholeBody(),
        by: AllowedByPerson(),
      ),
  onModelCall: (_) =>
      model ??
      GrantModelCall(
        CallGoesAsStartingModel(sonnet, rules: rules),
        entries: modelEntries.entries,
      ),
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

/// [body] read back as the airlock's history reads it, which must be a
/// decision on a proposal.
AirlockDecisionOnAction historyOf(Uint8List body) =>
    switch (AirlockDecisionEntry.readFromHistory(body)) {
      final AirlockDecisionOnAction d => d,
      AirlockRefusalOfUndecidedEntry() => fail('a refusal, not a decision'),
    };

/// [d] read back from its own entry body, as the airlock's history reads it.
AirlockDecisionOnAction throughBody(AirlockDecisionOnAction d) =>
    historyOf(d.toEntryBody());

/// Why [body] is refused; null when it reads.
String? whyNot(Uint8List body) {
  try {
    AirlockDecisionEntry.readFromHistory(body);
    return null;
  } on FormatException catch (e) {
    return e.message;
  }
}

/// [d]'s body with its JSON line's `decision` replaced by [decision], and
/// its head's driver by [driver] when given.
Uint8List rewritten(
  AirlockDecisionOnAction d,
  Object? decision, {
  DriverName? driver,
}) {
  final parsed = DecisionBody.parse(d.toEntryBody())!;
  final json = jsonDecode(
    utf8.decode(parsed.rest),
  ) as Map<String, Object?>; // cast-ok: a test reads back the object it wrote
  return DecisionBody(parsed.proposal, switch ((parsed.head, driver)) {
    (final AllowHead head, final driver?) => AllowHead(
      driver,
      head.validUntil,
      reads: head.reads.toSet(),
    ),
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

  Future<Outcome<T>> _record<T extends Object>(String what) async {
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
      'driver', () async {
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
            final Allow<Object> allow => allow.addressedTo.driver.name,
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
      if (d case final Allow<Object> allow) await allow.carryOut(by);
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
      final back = historyOf(body);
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

  test("a driver's read returns only an allow addressed to its own driver; "
      'a deny or another driver is nothing for it, not a throw', () {
    final write = decide(proposalOf(Program.write, notes));
    final forFiles = AirlockDecisionOnAction.readForDriver(
      write.toEntryBody(),
      FileDriver(suit),
    );
    expect(
      switch (forFiles) {
        ForThisDriver(:final allow, :final entry) => (
          allow.runtimeType,
          entry.proposed,
        ),
        NotForThisDriver() => null,
      },
      (AllowedWrite, write.proposed),
    );
    for (final driver in <Driver>[
      FileDriver(otherSuit),
      ProgramDriver(suit),
      WebDriver.web,
      ModelDriver.named(claudeCodeDriver)!,
    ]) {
      expect(
        AirlockDecisionOnAction.readForDriver(write.toEntryBody(), driver),
        isA<NotForThisDriver>(),
        reason: '$driver',
      );
    }
    final model = decide(proposalOf(Program.askTheModel, modelCall));
    expect(
      AirlockDecisionOnAction.readForDriver(
        model.toEntryBody(),
        ModelDriver.named(claudeCodeDriver)!,
      ),
      isA<ForThisDriver>(),
    );
    final denied = decide(
      proposalOf(Program.write, notes),
      blocked: {
        StoppedPartwayAt(admission, {ChangesFileAt(notes.path)}),
      },
    );
    expect(
      AirlockDecisionOnAction.readForDriver(
        denied.toEntryBody(),
        FileDriver(suit),
      ),
      isA<NotForThisDriver>(),
    );
    // Malformed bytes still throw.
    expect(
      () => AirlockDecisionOnAction.readForDriver(
        Uint8List.fromList(utf8.encode('not a body')),
        FileDriver(suit),
      ),
      throwsFormatException,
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
      // A write under the web driver.
      (
        rewritten(write, json, driver: WebDriver.web.name),
        'decided.decision.write: addressed to a driver not of its kind',
      ),
      // A model call under a suit's file driver.
      (
        rewritten(
          decide(proposalOf(Program.askTheModel, modelCall)),
          decisionJson(decide(proposalOf(Program.askTheModel, modelCall))),
          driver: fileDriverOf(suit),
        ),
        'decided.decision.model: addressed to a driver not of its kind',
      ),
      // A write carrying a fetch's request.
      (
        rewritten(write, {
          'write': {...writeCase, 'request': fetchCase},
        }),
        'decided.decision.write: carries a key not expected here',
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
      modelDriverOf: (_) => null,
    ).decision;
    expect(switch (noDriver) {
      Deny(reason: NoModelDriverForSignIn(:final signIn)) => signIn,
      _ => null,
    }, sonnet.signIn);
    // The model is told no sign-in.
    expect(
      (noDriver as Deny).why,
      isNot(contains('nick-claude-team')),
    ); // cast-ok: checked above
    // A file, program or web driver's name is no model driver's.
    for (final name in [
      fileDriverOf(suit),
      programDriverOf(suit),
      WebDriver.web.name,
    ]) {
      expect(ModelDriver.named(name), isNull, reason: '$name');
    }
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
      Allow<Object>() => null,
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
        Allow<Object>() => null,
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

    test('a start is blocked by any earlier change, partial or in flight', () {
      final start = proposalOf(Executable(git), const Args(['status']));
      Object? blockedBy(Blocked blocked) =>
          switch (decide(start, blocked: blocked).decision) {
            Deny(reason: MayHaveRunBefore(:final target)) => target,
            Deny(reason: WaitsOn(:final target)) => target,
            _ => null,
          };
      expect(
        blockedBy({
          StoppedPartwayAt(first, {file}),
        }),
        file,
      );
      expect(
        blockedBy({
          InFlight(inFlight, {ChangesAtOrigin(teams)}),
        }),
        ChangesAtOrigin(teams),
      );
      expect(decide(start, blocked: {}).decision, isA<AllowedStart>());
    });

    test("a deny names the blocking entry's target, not the proposed "
        'change', () {
      // A partial start blocks a write through its ChangesAnything.
      expect(switch (writeUnder({
        StoppedPartwayAt(first, {
          ChangesThroughProgram(git),
          const ChangesAnything(),
        }),
      })) {
        Deny(reason: MayHaveRunBefore(:final target)) => target,
        _ => null,
      }, const ChangesAnything());
    });

    test('ChangesAnything meets every target, both ways', () {
      const anything = ChangesAnything();
      final targets = <WhatAnActionChanges>[
        file,
        ChangesAtOrigin(teams),
        ChangesThroughProgram(git),
        const ChangesAtAnyOrigin(),
        anything,
      ];
      expect([for (final t in targets) anything.blocks(t)], everyElement(true));
      expect([for (final t in targets) t.blocks(anything)], everyElement(true));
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
        ruleFor: (_) => (
          rule: RedirectsTo.of([HttpsOrigin.of(downloads)!])!,
          keeps: const KeepsWholeBody(),
          by: byRow,
        ),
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
        keeps: KeepsWholeBody(),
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
        ruleFor: (_) => (
          rule: const RedirectsToAnyPublicSite(),
          keeps: const KeepsWholeBody(),
          by: byRow,
        ),
      ),
    ).decision;
    expect(
      (signed as Deny).reason,
      isA<GrantDoesNotFit>(),
    ); // cast-ok: checked by type
  });

  final onlyIds = KeepsJsonFields(
    JsonFieldsToKeep.of({JsonFieldName.parse('id')!: const KeptScalar()})!,
  );

  test('a keep rule its fetch can not pair with is denied as a keep rule that '
      'does not fit, never an allow', () {
    final bytes = decide(
      proposalOf(Program.fetch, WebFetch(downloads, keep: BodyToKeep.bytes)),
      fetch: GrantFetch(
        rule: const FollowsNoRedirect(),
        keeps: onlyIds,
        by: const AllowedByPerson(),
      ),
    );
    expect(
      (bytes.decision as Deny).reason,
      isA<KeepRuleDoesNotFit>(),
    ); // cast-ok: checked by type
    final back = historyOf(bytes.toEntryBody());
    expect(
      (back.decision as Deny).reason,
      isA<KeepRuleDoesNotFit>(),
    ); // cast-ok: checked by type
  });

  final postKeepingBytes = ProposedRequest.change(
    teams,
    method: ChangingMethod.post,
    path: conversation,
    signIn: hart,
    body: RequestBody(teamsMessageOf('hi'), ContentType.json),
    keep: BodyToKeep.bytes,
  );

  test('a keep rule a web request can not pair with is denied as a keep rule '
      'that does not fit, never an allow', () {
    final decided = decide(
      proposalOf(
        Program.makeWebRequests,
        ChangingRequests.of([postKeepingBytes])!,
      ),
      web: GrantWebRequests(
        ruleFor: (_) =>
            (rule: const FollowsNoRedirect(), keeps: onlyIds, by: byRow),
      ),
    );
    expect(
      (decided.decision as Deny).reason,
      isA<KeepRuleDoesNotFit>(),
    ); // cast-ok: checked by type
  });

  test('a recorded allow whose keep rule its request can not pair with is '
      'refused at its keeps', () {
    final fetch = decide(
      proposalOf(Program.fetch, WebFetch(downloads, keep: BodyToKeep.bytes)),
    );
    final fetchCase =
        decisionJson(fetch)['fetch']!
            as Map<String, Object?>; // cast-ok: as written
    expect(
      whyNot(
        rewritten(fetch, {
          'fetch': {...fetchCase, 'keeps': encodeResponseBodyRule(onlyIds)},
        }),
      ),
      'decided.decision.fetch.keeps: can not be granted to its fetch',
    );

    final web = decide(
      proposalOf(
        Program.makeWebRequests,
        ChangingRequests.of([postKeepingBytes])!,
      ),
    );
    final webCase =
        decisionJson(web)['makeWebRequests']!
            as Map<String, Object?>; // cast-ok: as written
    final asked =
        (webCase['requests']! as List<Object?>).single!
            as Map<String, Object?>; // cast-ok: as written
    expect(
      whyNot(
        rewritten(web, {
          'makeWebRequests': {
            ...webCase,
            'requests': [
              {...asked, 'keeps': encodeResponseBodyRule(onlyIds)},
            ],
          },
        }),
      ),
      'decided.decision.makeWebRequests.requests[0].keeps: can not be granted '
      'to its request',
    );
  });

  test('a recorded allow with a web field it can not read is refused at that '
      'field, by its whole path, never repeating what it held', () {
    final fetch = decide(
      proposalOf(Program.fetch, WebFetch(downloads, keep: BodyToKeep.text)),
    );
    final fetchCase =
        decisionJson(fetch)['fetch']!
            as Map<String, Object?>; // cast-ok: as written
    final fetchRequest =
        fetchCase['request']! as Map<String, Object?>; // cast-ok: as written
    final web = decide(
      proposalOf(
        Program.makeWebRequests,
        ChangingRequests.of([postKeepingBytes])!,
      ),
    );
    final webCase =
        decisionJson(web)['makeWebRequests']!
            as Map<String, Object?>; // cast-ok: as written
    final asked =
        (webCase['requests']! as List<Object?>).single!
            as Map<String, Object?>; // cast-ok: as written
    final askedRequest =
        asked['request']! as Map<String, Object?>; // cast-ok: as written
    Map<String, Object?> oneAsked(Map<String, Object?> changed) => {
      'makeWebRequests': {
        ...webCase,
        'requests': [
          {...asked, ...changed},
        ],
      },
    };

    final refusals = [
      whyNot(
        rewritten(fetch, {
          'fetch': {
            ...fetchCase,
            'keeps': {'rule': 'marker-SENTINEL'},
          },
        }),
      ),
      whyNot(
        rewritten(fetch, {
          'fetch': {
            ...fetchCase,
            'redirects': {'rule': 'marker-SENTINEL'},
          },
        }),
      ),
      whyNot(
        rewritten(fetch, {
          'fetch': {
            ...fetchCase,
            'request': {...fetchRequest, 'keep': 'marker-SENTINEL'},
          },
        }),
      ),
      whyNot(
        rewritten(
          web,
          oneAsked({
            'keeps': {'rule': 'marker-SENTINEL'},
          }),
        ),
      ),
      whyNot(
        rewritten(
          web,
          oneAsked({
            'redirects': {'rule': 'marker-SENTINEL'},
          }),
        ),
      ),
      whyNot(
        rewritten(
          web,
          oneAsked({
            'request': {...askedRequest, 'method': 'marker-SENTINEL'},
          }),
        ),
      ),
    ];
    expect(refusals, [
      'decided.decision.fetch.keeps.rule: not one of `wholeBody`, '
          '`jsonFields`',
      'decided.decision.fetch.redirects.rule: not one of `none`, '
          '`stayUnder`, `to`, `toAnyPublicSite`',
      'decided.decision.fetch.request.keep: not a body to keep',
      'decided.decision.makeWebRequests.requests[0].keeps.rule: not one of '
          '`wholeBody`, `jsonFields`',
      'decided.decision.makeWebRequests.requests[0].redirects.rule: not one '
          'of `none`, `stayUnder`, `to`, `toAnyPublicSite`',
      'decided.decision.makeWebRequests.requests[0].request.method: not a '
          'method',
    ]);
    expect(refusals, everyElement(isNot(contains('SENTINEL'))));
  });

  test('a recorded reply whose drawn requests can not be read is refused by '
      'their whole path, never repeating what they held', () {
    final reply = decide(
      proposalOf(Program.replyToOwnConversation, content, reply: toTeams),
    );
    final replyCase =
        decisionJson(reply)['reply']!
            as Map<String, Object?>; // cast-ok: as written
    final granted =
        replyCase['granted']! as Map<String, Object?>; // cast-ok: as written
    final drawn =
        (granted['drawn']! as List<Object?>).single!
            as Map<String, Object?>; // cast-ok: as written
    String? drawnAs(Object? newDrawn) => whyNot(
      rewritten(reply, {
        'reply': {
          ...replyCase,
          'granted': {...granted, 'drawn': newDrawn},
        },
      }),
    );

    final refusals = [
      drawnAs([
        {...drawn, 'method': 'marker-SENTINEL'},
      ]),
      drawnAs('marker-SENTINEL'),
    ];
    expect(refusals, [
      'decided.decision.reply.granted.drawn[0].method: not a method',
      'decided.decision.reply.granted.drawn: not a list',
    ]);
    expect(refusals, everyElement(isNot(contains('SENTINEL'))));
  });

  group("a reply's reading rule", () {
    GrantedReply grantOf(ReplyEndpointWithWriter to) => switch (decide(
      proposalOf(Program.replyToOwnConversation, content, reply: to),
    ).decision) {
      AllowedReply(:final granted) => granted,
      final other => fail('not a reply: $other'),
    };
    final slack = grantOf(
      toSlack,
    ) as GrantedReplyWithPinnedBody; // cast-ok: a Slack endpoint
    final teamsGrant = grantOf(
      toTeams,
    ) as GrantedReplyUnderWebAddress; // cast-ok: a Teams endpoint

    Outcome<WebResponse> ok(String body) => Ran(
      SuccessfulResponse(
        ResponseStatus.parse(200)! as SuccessfulStatus, // cast-ok: 200 is a 2xx
        body: TextBody(body),
      ),
    );
    Outcome<WebResponse> failed(int code) => Ran(
      UnsuccessfulResponse(
        ResponseStatus.parse(code)!
            as UnsuccessfulStatus, // cast-ok: the tests pass a 4xx or 5xx
      ),
    );

    test('is the writer\'s, recorded with the grant and read back the '
        'same', () {
      for (final (to, rule) in [
        (toTeams, teamsReadingRule),
        (toSlack, slackReadingRule),
      ]) {
        final d = decide(
          proposalOf(Program.replyToOwnConversation, content, reply: to),
        );
        final body = d.toEntryBody();
        final back = historyOf(body);
        expect(back.toEntryBody(), body);
        final granted = switch (back.decision) {
          AllowedReply(:final granted) => granted,
          _ => fail('not a reply'),
        };
        final (readingRule, requests) = switch (granted) {
          GrantedReplyUnderWebAddress(:final readingRule, :final requests) ||
          GrantedReplyWithPinnedBody(
            :final readingRule,
            :final requests,
          ) => (readingRule, requests),
          GrantedReplyThroughDriver() => fail('not sent as web requests'),
        };
        expect(readingRule, rule);
        expect(
          requests.map((r) => r.keeps),
          everyElement(rule.keeps),
          reason: 'each request keeps only what the rule reads',
        );
      }
    });

    test('a recorded reply with no reading rule, or one that does not '
        'read, is refused', () {
      final d = decide(
        proposalOf(Program.replyToOwnConversation, content, reply: toSlack),
      );
      final replyCase =
          decisionJson(d)['reply']!
              as Map<String, Object?>; // cast-ok: as written
      final granted =
          replyCase['granted']! as Map<String, Object?>; // cast-ok: as written
      String? grantedAs(Map<String, Object?> newGranted) => whyNot(
        rewritten(d, {
          'reply': {...replyCase, 'granted': newGranted},
        }),
      );
      expect(grantedAs({...granted}..remove('readingRule')), isNotNull);
      expect(
        grantedAs({
          ...granted,
          'readingRule': {
            ...slackReadingRule.toJson(),
            'refusingStatuses': [500],
          },
        }),
        isNotNull,
      );
    });

    test('a Teams writer whose requests keep no text still has them '
        'keep text, so the rule can read the id', () {
      final granted = GrantedReplyUnderWebAddress.of(
        teamsEndpoint,
        asSignIn: hart,
        drawn: [
          ProposedRequest.change(
            teams,
            method: ChangingMethod.post,
            path: conversation,
            body: RequestBody(teamsMessageOf('a'), ContentType.json),
          ),
        ],
        readingRule: teamsReadingRule,
      )!;
      expect(
        [for (final r in granted.requests) r.proposed.keep],
        [BodyToKeep.text],
      );
      expect(granted.requests.single.keeps, teamsReadingRule.keeps);
    });

    test('a refusal the rule lists posted nothing', () {
      expect(
        slack.outcomeOf([ok('{"ok":false,"error":"channel_not_found"}')]),
        isA<NothingRan>(),
      );
      expect(teamsGrant.outcomeOf([failed(403)]), isA<NothingRan>());
    });

    test('a false with a reason the rule does not list, or none, may have '
        'posted, so it stops partway', () {
      for (final body in [
        '{"ok":false,"error":"internal_error"}',
        '{"ok":false}',
      ]) {
        expect(
          slack.outcomeOf([ok(body)]),
          isA<StoppedPartway<List<PostedMessage>>>(),
          reason: body,
        );
      }
      expect(
        teamsGrant.outcomeOf([failed(503)]),
        isA<StoppedPartway<List<PostedMessage>>>(),
      );
    });

    test('a posted message is answered at the granted endpoint', () {
      expect(
        slack.outcomeOf([ok('{"ok":true,"ts":"1712345678.000100"}')]),
        isA<Ran<List<PostedMessage>>>().having((r) => r.output, 'output', [
          PostedWithPinnedBodyFields.answering(
            slackEndpoint,
            ServerAssignedMessageId.parse('1712345678.000100')!,
          ),
        ]),
      );
      expect(
        teamsGrant.outcomeOf([ok('{"id":"1:abc"}')]),
        isA<Ran<List<PostedMessage>>>().having((r) => r.output, 'output', [
          PostedUnderWebAddress.answering(
            teamsEndpoint,
            ServerAssignedMessageId.parse('1:abc')!,
          ),
        ]),
        reason: "a Teams id may hold ':'",
      );
    });

    test('a pinned-body id outside letters, digits, `.`, `_` and `-` '
        'stops partway naming it, keeping every other message read', () {
      final outcome = slack.outcomeOf([
        ok('{"ok":true,"ts":"1.1"}'),
        ok('{"ok":true,"ts":"1:2"}'),
        ok('{"ok":true,"ts":"1.3"}'),
      ]);
      expect(
        outcome,
        isA<StoppedPartway<List<PostedMessage>>>()
            .having((s) => s.done, 'done', [
              for (final ts in ['1.1', '1.3'])
                PostedWithPinnedBodyFields.answering(
                  slackEndpoint,
                  ServerAssignedMessageId.parse(ts)!,
                ),
            ])
            .having((s) => s.why, 'why', contains('"1:2"')),
      );
      for (final directory in ['.', '..']) {
        expect(
          slack.outcomeOf([ok('{"ok":true,"ts":"$directory"}')]),
          isA<StoppedPartway<List<PostedMessage>>>()
              .having((s) => s.done, 'done', isEmpty)
              .having((s) => s.why, 'why', contains('"$directory"')),
          reason: '$directory names a directory in an address',
        );
      }
      final unprintable = slack.outcomeOf([ok('{"ok":true,"ts":"a\\u202eb"}')]);
      expect(
        unprintable,
        isA<StoppedPartway<List<PostedMessage>>>().having(
          (s) => s.why,
          'why',
          allOf(contains('3 characters'), isNot(contains('\u202e'))),
        ),
      );
    });
  });

  test('a run is recorded under `run`', () {
    final d = decide(
      proposalOf(Executable.parse('git')!, const Args(['status'])),
    );
    expect(decisionJson(d).keys, ['run']);
    expect(historyOf(d.toEntryBody()).decision, isA<AllowedStart>());
  });

  test('a keep rule is recorded with its allow and reads back as granted', () {
    final fetch = decide(
      proposalOf(Program.fetch, WebFetch(downloads, keep: BodyToKeep.text)),
      fetch: GrantFetch(
        rule: const FollowsNoRedirect(),
        keeps: onlyIds,
        by: const AllowedByPerson(),
      ),
    );
    final body = fetch.toEntryBody();
    expect(utf8.decode(body), contains('"keeps"'));
    final back = historyOf(body);
    expect(back.toEntryBody(), body);
    expect(switch (back.decision) {
      AllowedFetch(:final granted) => granted.request.keeps,
      _ => null,
    }, isA<KeepsJsonFields>());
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
      NoModelDriverForSignIn(sonnet.signIn),
      const RedirectRuleDoesNotFit(),
      const ReplyDoesNotFitEndpoint(),
      const NoDriverForReplyEndpoint(),
      NoRowCovers(rules: rules),
      HopsSpent(spentAt: admission),
      ...modelRequestRefusals(),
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
      if (back.reason case NoModelDriverForSignIn(:final signIn)) {
        expect(signIn, sonnet.signIn);
        expect(back.why, isNot(contains(signIn.name)));
      }
      if (back.reason case HopsSpent(:final spentAt)) {
        expect(spentAt, admission);
      }
      if ((back.reason, reason) case (
        final ModelRequestNotAsNamed read,
        final ModelRequestNotAsNamed written,
      )) {
        expect(read.entry, written.entry);
      }
      if ((back.reason, reason) case (
        ModelRequestTextDoesNotMatchHash(text: final read),
        ModelRequestTextDoesNotMatchHash(text: final written),
      )) {
        expect(read, written);
      }
    }
  });

  group("a model call's reads", () {
    test('its head reads the request, then the system prompt, then the '
        'request pieces', () {
      final body = decide(proposalOf(Program.askTheModel, modelCall))
          .toEntryBody();
      final head =
          DecisionBody.parse(body)!.head
              as AllowHead; // cast-ok: decided granting
      expect(
        [for (final id in head.reads) id.hex],
        [
          modelCall.request.hex,
          for (final id in modelEntries.systemPromptPieces) id.hex,
          for (final id in modelEntries.requestPieces) id.hex,
        ],
      );
      final back =
          historyOf(body).decision
              as AllowedModelCall; // cast-ok: decided granting
      expect(back.reads, modelRead.reads);
      expect(back.call.request, modelCall.request);
    });

    test('every other allow reads nothing', () {
      for (final proposal in eachCase()) {
        final decision = decide(proposal).decision;
        if (decision case final Allow<Object> allow
            when allow is! AllowedModelCall) {
          expect(allow.reads, isEmpty, reason: allow.runtimeType.toString());
          expect(allow.addressedTo.reads, isEmpty);
        }
      }
    });

    test("a decided call reads only its own call's entries", () {
      final other = modelRequestOf(['You are verbose.'], ['Say bye.']);
      final settings = CallGoesAsStartingModel(sonnet, rules: rules);
      Decision decidedWith(List<Uint8List> entries) => decide(
        proposalOf(Program.askTheModel, modelCall),
        model: GrantModelCall(settings, entries: entries),
      ).decision;

      // Handed another call's entries too, it lists only its own.
      expect(switch (decidedWith([...other.entries, ...modelEntries.entries])) {
        final AllowedModelCall allow => allow.reads,
        _ => null,
      }, modelRead.reads);
      // Handed only another call's entries, its own request is missing.
      expect(switch (decidedWith(other.entries)) {
        Deny(reason: ModelRequestEntryMissing(:final entry)) => entry,
        _ => null,
      }, modelCall.request);
    });

    test('a head that reads what its case does not is refused', () {
      final model = decide(proposalOf(Program.askTheModel, modelCall));
      final write = decide(proposalOf(Program.write, notes));
      Uint8List withReads(AirlockDecisionOnAction d, Set<ObjectId> reads) {
        final parsed = DecisionBody.parse(d.toEntryBody())!;
        final head = parsed.head as AllowHead; // cast-ok: decided granting
        return DecisionBody(
          parsed.proposal,
          AllowHead(head.driver, head.validUntil, reads: reads),
          parsed.rest,
        ).encode();
      }

      final piece = ObjectId.parse(modelEntries.requestPieces.first.hex)!;
      expect(
        whyNot(withReads(write, {piece})),
        'decided.decision.write: only a model call reads entries',
      );
      expect(
        whyNot(withReads(model, {piece})),
        'decided.decision.model: its head does not read its request first',
      );
      expect(
        whyNot(withReads(model, {})),
        'decided.decision.model: its head does not read its request first',
      );
    });

    test("a refused call's words name no piece's text", () {
      for (final reason in modelRequestRefusals()) {
        final d = decide(
          proposalOf(Program.askTheModel, modelCall),
          model: Refuse(reason),
        );
        for (final said in [d.describe(), (d.decision as Deny).why]) {
          expect(said, isNot(contains('Say hi')));
          expect(said, isNot(contains('terse')));
        }
      }
    });
  });

  test('a program argument cannot forge a driver line', () {
    final forging = decide(
      proposalOf(
        Executable(git),
        const Args(['x\ndriver other-driver\nvalid-until 0\n{"forged": true}']),
      ),
    );
    final head =
        DecisionBody.parse(forging.toEntryBody())!.head
            as AllowHead; // cast-ok: decided as an allow
    expect(head.driver, programDriverOf(suit));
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
      ({'remove': readCase}, 'decided.decision: not a case'),
      ('read', 'decided.decision: not a case'),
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

  test('a malformed decision is refused without quoting what it read', () {
    const marker = 'marker-SENTINEL';
    final read = decide(proposalOf(Program.read, RelativePath('a.dart')));
    final readCase =
        decisionJson(read)['read']!
            as Map<String, Object?>; // cast-ok: as written
    final deny = decide(
      proposalOf(Program.read, RelativePath('a.dart')),
      read: Refuse(NoRowCovers(rules: rules)),
    );
    final denyJson = decisionJson(deny);
    final reach =
        denyJson['reach']! as Map<String, Object?>; // cast-ok: as written
    final model = decide(proposalOf(Program.askTheModel, modelCall));
    final modelCase =
        decisionJson(model)['model']!
            as Map<String, Object?>; // cast-ok: as written
    final refusals = [
      for (final (d, decision) in [
        // An allow's case tag, as an object, as one holding no object,
        // and as a bare word.
        (read, {marker: readCase}),
        (read, {marker: 1}),
        (read, marker),
        // A key no case has, holding a value and holding null.
        (
          read,
          {
            'read': {...readCase, marker: 1},
          },
        ),
        (
          read,
          {
            'read': {...readCase, marker: null},
          },
        ),
        // A case under an allow's `by`, a deny's `why` and its `target`.
        (
          read,
          {
            'read': {
              ...readCase,
              'by': {marker: <String, Object?>{}},
            },
          },
        ),
        (
          deny,
          {
            ...denyJson,
            'why': {marker: <String, Object?>{}},
          },
        ),
        (
          deny,
          {
            ...denyJson,
            'why': {
              'mayHaveRunBefore': {'target': marker, 'previous': rules.hex},
            },
          },
        ),
        // A model call's granted settings.
        (
          model,
          {
            'model': {
              ...modelCase,
              'granted': {marker: <String, Object?>{}},
            },
          },
        ),
        (
          model,
          {
            'model': {
              ...modelCase,
              'granted': {marker: 1},
            },
          },
        ),
        // A program name in a deny's reach.
        (
          deny,
          {
            ...denyJson,
            'reach': {...reach, 'program': marker},
          },
        ),
      ])
        whyNot(rewritten(d, decision)),
    ];
    expect(refusals, [
      'decided.decision: not a case',
      'decided.decision: not a case',
      'decided.decision: not a case',
      'decided.decision.read: carries a key not expected here',
      'decided.decision.read: carries a key not expected here',
      'decided.decision.read.by: not a case',
      'decided.decision.why: not a case',
      'decided.decision.why.mayHaveRunBefore.target: not a case',
      'decided.decision.model.granted: not a case',
      'decided.decision.model.granted: not a case',
      'decided.decision.reach.program: not a program',
    ]);
    for (final why in refusals) {
      expect(why, isNot(contains('SENTINEL')));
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

  group('what a driver is handed', () {
    /// [proposal] decided granting, carried out by a fresh [_Hands].
    Future<_Hands> handed(
      ProposalToDecide proposal, {
      WebRequestsRuling? web,
      FetchRuling? fetch,
    }) async {
      final hands = _Hands();
      final allow =
          decide(proposal, web: web, fetch: fetch).decision
              as Allow<Object>; // cast-ok: decided granting
      await allow.carryOut(hands);
      return hands;
    }

    test('web requests reach the driver exactly as the allow holds them, '
        'each bound to its own rule', () async {
      final toDownloads = RedirectsTo.of([HttpsOrigin.of(downloads)!])!;
      final hands = await handed(
        proposalOf(
          Program.makeWebRequests,
          ChangingRequests.of([teamsPost('a'), teamsPost('b')])!,
        ),
        web: GrantWebRequests(
          ruleFor: (request) => (
            rule: request.body?.text == teamsMessageOf('a')
                ? const FollowsNoRedirect()
                : toDownloads,
            keeps: const KeepsWholeBody(),
            by: byRow,
          ),
        ),
      );
      expect(
        [
          for (final r in hands.requests!)
            (r.proposed.origin, r.proposed.signIn, r.proposed.body?.text),
        ],
        [
          (teams, hart, teamsMessageOf('a')),
          (teams, hart, teamsMessageOf('b')),
        ],
      );
      expect(
        [for (final r in hands.requests!) r.redirects],
        [const FollowsNoRedirect(), toDownloads],
      );
    });

    test('a fetch reaches the driver as one GET bound to its one rule, '
        'keeping its body as asked', () async {
      final toTeams = RedirectsTo.of([HttpsOrigin.of(teams)!])!;
      final hands = await handed(
        proposalOf(
          Program.fetch,
          WebFetch(
            downloads,
            path: WebPath.parse('/report.docx')!,
            keep: BodyToKeep.bytes,
          ),
        ),
        fetch: GrantFetch(
          rule: toTeams,
          keeps: const KeepsWholeBody(),
          by: const AllowedByPerson(),
        ),
      );
      final fetch = hands.fetch!;
      expect(fetch.proposed.method, Method.get);
      expect(
        (fetch.proposed.origin, fetch.proposed.path, fetch.proposed.keep),
        (downloads, WebPath.parse('/report.docx'), BodyToKeep.bytes),
      );
      expect(fetch.proposed.body, isNull);
      expect(fetch.redirects, toTeams);
    });

    test('a reply sends exactly the requests its writer drew, to the '
        "record's endpoint, as the ruling's sign-in", () async {
      final teamsHands = await handed(
        proposalOf(Program.replyToOwnConversation, content, reply: toTeams),
      );
      final teamsReply =
          teamsHands.reply!
              as GrantedReplyUnderWebAddress; // cast-ok: a Teams endpoint
      expect(teamsReply.to, same(teamsEndpoint));
      expect(teamsReply.asSignIn, hart);
      expect(
        [
          for (final r in teamsReply.requests)
            (
              r.proposed.path,
              r.proposed.signIn,
              r.proposed.body?.text,
              r.redirects,
            ),
        ],
        [
          (
            conversation,
            hart,
            teamsMessageOf('done'),
            RedirectsStayUnder(teamsEndpoint.prefix),
          ),
        ],
      );
      final slackHands = await handed(
        proposalOf(Program.replyToOwnConversation, content, reply: toSlack),
      );
      final slackReply =
          slackHands.reply!
              as GrantedReplyWithPinnedBody; // cast-ok: a Slack endpoint
      expect(slackReply.to, same(slackEndpoint));
      expect(
        [
          for (final r in slackReply.requests)
            jsonDecode(r.proposed.body!.text),
        ],
        [
          {'channel': 'C123', 'text': 'done'},
        ],
      );
      expect(slackReply.requests.single.proposed.signIn, hart);
    });

    test("a model call is handed the allow's own request id and "
        'settings', () async {
      final settings = CallGoesAsStartingModel(sonnet, rules: rules);
      final hands = _Hands();
      final allow =
          decide(
                proposalOf(Program.askTheModel, modelCall),
                model: GrantModelCall(settings, entries: modelEntries.entries),
              ).decision
              as AllowedModelCall; // cast-ok: decided granting
      await allow.carryOut(hands);
      expect(hands.call?.request, modelCall.request);
      expect(hands.settings, same(settings));
    });

    test('a read, a write and a start carry their own path, file, or '
        'program and args', () async {
      expect(
        (await handed(proposalOf(Program.read, RelativePath('a.dart')))).path,
        RelativePath('a.dart'),
      );
      expect(
        (await handed(proposalOf(Program.readBytes, RelativePath('a.docx'))))
            .bytesPath,
        RelativePath('a.docx'),
      );
      final file = (await handed(proposalOf(Program.write, notes))).file!;
      expect((file.path, file.text), (notes.path, notes.text));
      final start = await handed(
        proposalOf(Executable(git), const Args(['log', '-1'])),
      );
      expect(start.program, git);
      expect(start.args?.args, ['log', '-1']);
    });

    test('a case with no driver on this machine gives null, through its own '
        'method only', () {
      final methods = [
        'readFile',
        'readFileBytes',
        'writeFile',
        'runExecutable',
        'makeWebRequests',
        'fetchFromWeb',
        'askTheModel',
        'replyToOwnConversation',
        'replyToOwnConversation',
      ];
      final cases = eachCase();
      expect(cases, hasLength(methods.length));
      for (final (i, p) in cases.indexed) {
        final method = methods[i];
        final allow =
            decide(p).decision as Allow<Object>; // cast-ok: decided granting
        final machine = _NoDrivers();
        expect(allow.carryOut(machine), isNull, reason: method);
        expect(machine.reached, [method]);
      }
    });
  });

  group('the entry body', () {
    final allow = decide(proposalOf(Program.read, RelativePath('a.dart')));
    final deny = decide(
      proposalOf(Program.read, RelativePath('a.dart')),
      read: Refuse(NoRowCovers(rules: rules)),
    );

    test('after the head comes exactly one line of JSON, beginning `{`', () {
      for (final d in [allow, deny]) {
        final rest = utf8.decode(DecisionBody.parse(d.toEntryBody())!.rest);
        expect(rest, startsWith('{'));
        expect(rest, endsWith('\n'));
        expect('\n'.allMatches(rest), hasLength(1));
        expect(
          (jsonDecode(
            rest,
          ) as Map<String, Object?>).keys, // cast-ok: as written
          unorderedEquals(['trajectory', 'place', 'decision']),
        );
      }
    });

    test('the JSON line never names the proposal: the parent line does', () {
      final parsed = DecisionBody.parse(allow.toEntryBody())!;
      expect(parsed.proposal.hex, allow.proposed.hex);
      expect(utf8.decode(parsed.rest), isNot(contains(allow.proposed.hex)));
    });

    test("an allow's head is its driver and valid-until; a deny's has no "
        'lines', () {
      final allowHead = DecisionBody.parse(allow.toEntryBody())!.head;
      expect(
        switch (allowHead) {
          AllowHead(:final driver, :final validUntil) => (driver, validUntil),
          DenyHead() => null,
        },
        (fileDriverOf(suit), until),
      );
      final denyBody = DecisionBody.parse(deny.toEntryBody())!;
      expect(denyBody.head, same(DenyHead.deny));
      expect(utf8.decode(denyBody.rest), isNot(contains('driver ')));
    });

    test('a body is refused unless its head and its line are as written', () {
      Uint8List withRest(AirlockDecisionOnAction d, List<int> rest) {
        final parsed = DecisionBody.parse(d.toEntryBody())!;
        return DecisionBody(
          parsed.proposal,
          parsed.head,
          Uint8List.fromList(rest),
        ).encode();
      }

      final line = DecisionBody.parse(allow.toEntryBody())!.rest;
      final allowJson = decisionJson(allow);
      final denyJson = decisionJson(deny);
      for (final (body, said) in [
        (
          withRest(allow, [...line, ...utf8.encode('{}\n')]),
          'decided: not one',
        ),
        (withRest(allow, line.sublist(0, line.length - 1)), 'decided: not one'),
        (withRest(allow, [0xff, 0xfe, 0x0a]), 'decided: not UTF-8'),
        (withRest(allow, utf8.encode('[1]\n')), 'decided: not a JSON object'),
        // An allow's case under a deny's head, and the other way round.
        (
          rewritten(deny, allowJson),
          'decided.decision: carries a key not expected here',
        ),
        (rewritten(allow, denyJson), 'decided.decision: not one case'),
        (
          Uint8List.fromList([...allow.toEntryBody().take(64)]),
          'decided: not a decision entry body',
        ),
      ]) {
        expect(whyNot(body), startsWith(said));
      }
    });
  });

  test("a reply's grant refuses what its endpoint can't send", () {
    for (final (draws, why) in [
      // Outside the endpoint's prefix.
      (
        () => [
          ProposedRequest.change(
            teams,
            method: ChangingMethod.post,
            path: WebPath.parse('/v3/conversations/other/activities')!,
            body: RequestBody(teamsMessageOf('x'), ContentType.json),
          ),
        ],
        'outside the prefix',
      ),
      // A GET.
      (() => [ProposedRequest.get(teams, path: conversation)], 'a GET'),
      // Nothing drawn.
      (() => <ProposedRequest>[], 'nothing'),
      // The writer throws an exception, or a bug's error.
      (() => throw const FormatException('cannot write'), 'an exception'),
      (() => throw RangeError.range(9, 0, 4), 'an error'),
    ]) {
      final reply = decide(
        proposalOf(
          Program.replyToOwnConversation,
          content,
          reply: UnderWebAddressWithWriter(
            teamsEndpoint,
            _DrawsTeamsRequests(draws),
          ),
        ),
      ).decision;
      expect(
        switch (reply) {
          Deny(:final reason) => reason,
          Allow<Object>() => null,
        },
        isA<GrantDoesNotFit>(),
        reason: why,
      );
    }
  });

  test('a writer that throws is a recorded deny, not a throw', () {
    for (final reply in <ReplyEndpointWithWriter>[
      UnderWebAddressWithWriter(
        teamsEndpoint,
        _DrawsTeamsRequests(() => throw StateError('writer bug')),
      ),
      PinnedBodyWithWriter(slackEndpoint, _ThrowsPinnedPieces()),
    ]) {
      final d = decide(
        proposalOf(Program.replyToOwnConversation, content, reply: reply),
      );
      expect(switch (throughBody(d).decision) {
        Deny(:final reason) => reason,
        Allow<Object?>() => null,
      }, isA<ReplyDoesNotFitEndpoint>());
    }
  });

  test('an allow no rule governs writes no by, and reads back as null', () {
    for (final d in [
      decide(proposalOf(Program.read, RelativePath('a.dart'))),
      decide(
        proposalOf(Program.readBytes, RelativePath('a.docx')),
        read: const GrantRead(by: null),
      ),
    ]) {
      final json = decisionJson(d);
      expect(
        (json.values.single as Map<String, Object?>).keys,
        isNot(contains('by')),
      ); // cast-ok: as written
      expect(switch (throughBody(d).decision) {
        AllowedRead(:final by) || AllowedReadBytes(:final by) => by,
        _ => byRow,
      }, isNull);
    }
    final write = decide(proposalOf(Program.write, notes));
    expect(switch (throughBody(write).decision) {
      AllowedWrite(:final by) => by,
      _ => null,
    }, byRow);
  });
}

/// Draws whatever [draws] gives, to test what a Teams grant refuses.
final class _DrawsTeamsRequests
    implements WritesReplyRequests<RepliesUnderWebAddress> {
  _DrawsTeamsRequests(this.draws);

  final List<ProposedRequest> Function() draws;

  @override
  List<ProposedRequest> draw(
    RepliesUnderWebAddress to,
    TrajectoryId trajectory,
    ReplyContent content,
  ) => draws();

  @override
  CreationReadingRule get readingRule => teamsReadingRule;
}

/// A Slack writer with a bug: cutting the text throws.
final class _ThrowsPinnedPieces implements WritesPinnedBodyReplyRequests {
  @override
  Set<({Origin origin, WebPath path})> get addresses => {
    (origin: slackEndpoint.origin, path: slackEndpoint.path),
  };

  @override
  List<ReplyText> draw(
    RepliesWithPinnedBodyFields to,
    TrajectoryId trajectory,
    ReplyContent content,
  ) => throw RangeError.range(9, 0, 4);

  @override
  CreationReadingRule get readingRule => slackReadingRule;
}

/// Keeps what each method is handed.
final class _Hands implements CarriesOutEachProgram {
  RelativePath? path;
  RelativePath? bytesPath;
  FileText? file;
  ProgramName? program;
  Args? args;
  List<GrantedRequest>? requests;
  GrantedRequest? fetch;
  ModelRequestEntryId? call;
  CallSettingsGranted? settings;
  GrantedReply? reply;

  static const _done = NothingRan('kept');

  @override
  Future<Outcome<ReadResult>> readFile(RelativePath path) async {
    this.path = path;
    return _done;
  }

  @override
  Future<Outcome<BytesReadResult>> readFileBytes(RelativePath path) async {
    bytesPath = path;
    return _done;
  }

  @override
  Future<Outcome<Wrote>> writeFile(FileText file) async {
    this.file = file;
    return _done;
  }

  @override
  Future<Outcome<ExecResult>> runExecutable(
    ProgramName program,
    Args args,
  ) async {
    this.program = program;
    this.args = args;
    return _done;
  }

  @override
  Future<Outcome<List<WebResponse>>> makeWebRequests(
    List<GrantedRequest> requests,
  ) async {
    this.requests = requests;
    return _done;
  }

  @override
  Future<Outcome<WebResponse>> fetchFromWeb(GrantedRequest fetch) async {
    this.fetch = fetch;
    return _done;
  }

  @override
  Future<Outcome<ModelReply>> askTheModel(
    ModelRequestEntryId call,
    CallSettingsGranted granted,
  ) async {
    this.call = call;
    settings = granted;
    return _done;
  }

  @override
  Future<Outcome<List<PostedMessage>>> replyToOwnConversation(
    GrantedReply granted,
  ) async {
    reply = granted;
    return _done;
  }
}

/// A machine with no driver for anything, which records each method it was
/// asked through.
final class _NoDrivers implements CarriesOutEachProgram {
  final reached = <String>[];

  Null _none(String method) {
    reached.add(method);
    return null;
  }

  @override
  Future<Outcome<ReadResult>>? readFile(RelativePath path) => _none('readFile');

  @override
  Future<Outcome<BytesReadResult>>? readFileBytes(RelativePath path) =>
      _none('readFileBytes');

  @override
  Future<Outcome<Wrote>>? writeFile(FileText file) => _none('writeFile');

  @override
  Future<Outcome<ExecResult>>? runExecutable(ProgramName program, Args args) =>
      _none('runExecutable');

  @override
  Future<Outcome<List<WebResponse>>>? makeWebRequests(
    List<GrantedRequest> requests,
  ) => _none('makeWebRequests');

  @override
  Future<Outcome<WebResponse>>? fetchFromWeb(GrantedRequest fetch) =>
      _none('fetchFromWeb');

  @override
  Future<Outcome<ModelReply>>? askTheModel(
    ModelRequestEntryId call,
    CallSettingsGranted granted,
  ) => _none('askTheModel');

  @override
  Future<Outcome<List<PostedMessage>>>? replyToOwnConversation(
    GrantedReply granted,
  ) => _none('replyToOwnConversation');
}
