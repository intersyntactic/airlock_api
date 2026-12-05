import 'dart:convert';

import 'package:is_airlock_api/is_airlock_api.dart';
import 'package:is_shapes/testing.dart';
import 'package:is_file_request_vocabulary/is_file_request_vocabulary.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_program_request_vocabulary/is_program_request_vocabulary.dart';
import 'package:is_relative_path_vocabulary/is_relative_path_vocabulary.dart';
import 'package:is_sign_in_vocabulary/is_sign_in_vocabulary.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

/// Each method answers with its own name, so a test sees which one a
/// program reached.
final class _NamesEachMethod implements CarriesOutEachProgram {
  @override
  Future<Outcome<ReadResult>> readFile(RelativePath path) async =>
      const NothingRan('readFile');

  @override
  Future<Outcome<BytesReadResult>> readFileBytes(RelativePath path) async =>
      const NothingRan('readFileBytes');

  @override
  Future<Outcome<Wrote>> writeFile(FileText file) async =>
      const NothingRan('writeFile');

  @override
  Future<Outcome<ExecResult>> runExecutable(
    ProgramName program,
    Args args,
  ) async => NothingRan('runExecutable ${program.value}');

  @override
  Future<Outcome<List<WebResponse>>> makeWebRequests(
    List<GrantedRequest> requests,
  ) async => const NothingRan('makeWebRequests');

  @override
  Future<Outcome<WebResponse>> fetchFromWeb(GrantedRequest fetch) async =>
      const NothingRan('fetchFromWeb');

  @override
  Future<Outcome<ModelReply>> askTheModel(
    ModelRequestEntryId call,
    CallSettingsGranted granted,
  ) async => const NothingRan('askTheModel');

  @override
  Future<Outcome<List<PostedMessage>>> replyToOwnConversation(
    ReplyContent content,
    ({ReplyEndpoint to, SignIn asSignIn}) granted,
  ) async => const NothingRan('replyToOwnConversation');
}

/// An allow for [reach], following no redirect when it reaches the web, and
/// granted its call settings or reply endpoint when it needs one.
Allow _allowing(Reach reach) => switch (reach) {
  CallsTheModel() => Allow.toCallTheModel(
    CallGoesAsStartingModel(sonnet, rules: rules),
    addressedTo: addressed,
  ),
  RepliesToOwnConversation() => Allow.toReplyTo(
    ownWhatsApp,
    asSignIn: hart,
    addressedTo: addressed,
    by: byRow,
  ),
  MakesWebRequests() => Allow.toMakeWebRequests(
    reach,
    addressedTo: addressed,
    by: null,
    ruleFor: (_) => const FollowsNoRedirect(),
  )!,
  FetchesFromWeb() => Allow.toFetch(
    reach,
    addressedTo: addressed,
    by: null,
    rule: const FollowsNoRedirect(),
  )!,
  Reads() ||
  Writes() ||
  Starts() => Allow.withNoWebRequests(addressedTo: addressed, by: null),
};

/// One input for every program, and the method that carries it out.
final _each =
    <
      ({
        String method,
        Future<Outcome<Object?>>? Function(CarriesOutEachProgram by) carry,
        String Function(PlaceInTrajectory at) proposal,
        Reach Function() reach,
      })
    >[
      _one(Program.read, RelativePath('a.dart'), 'readFile'),
      _one(Program.readBytes, RelativePath('a.docx'), 'readFileBytes'),
      _one(Program.write, FileText(RelativePath('a'), 'x'), 'writeFile'),
      _one(
        Executable.parse('git')!,
        const Args(['status']),
        'runExecutable git',
      ),
      _one(
        Program.makeWebRequests,
        ChangingRequests.of([teamsPost('hi')])!,
        'makeWebRequests',
      ),
      _one(
        Program.fetch,
        WebFetch(teams, keep: BodyToKeep.text, signIn: hart),
        'fetchFromWeb',
      ),
      _one(
        Program.askTheModel,
        ModelRequestEntryId(request: fixtureEntryId('the request')),
        'askTheModel',
      ),
      _one(
        Program.replyToOwnConversation,
        ReplyContent(text: ReplyText.parse('done')!),
        'replyToOwnConversation',
      ),
    ];

/// [program] on [input], kept typed together: the pair a tool would build.
({
  String method,
  Future<Outcome<Object?>>? Function(CarriesOutEachProgram by) carry,
  String Function(PlaceInTrajectory at) proposal,
  Reach Function() reach,
})
_one<I, O>(Program<I, O> program, I input, String method) => (
  method: method,
  carry: (by) =>
      program.carriedOutBy(by, input, _allowing(program.reachOf(input))),
  proposal: (at) => program.proposal(input, at: at),
  reach: () => program.reachOf(input),
);

void main() {
  test('each program is carried out by its own method', () async {
    final by = _NamesEachMethod();
    expect(
      [
        for (final p in _each)
          switch (await p.carry(by)) {
            NothingRan(:final why) => why,
            final other => '$other',
          },
      ],
      [for (final p in _each) p.method],
    );
  });

  test(
    'a proposal reads back as the same program on the same input, typed',
    () {
      final at = ProposedForAnIntent.at(1, 0, 2);
      for (final p in _each) {
        final written = p.proposal(at);
        final proposal = switch (ActionProposedByAgentLoop.read(written)) {
          final ActionProposedByAgentLoop proposal => proposal,
          Rejected(:final why) => fail('$written rejected: $why'),
        };
        expect(proposal.place, at);
        expect(
          proposal.open(
            <I, O>(program, input) => program.proposal(input, at: at),
          ),
          written,
        );
        expect(proposal.reach.runtimeType, p.reach().runtimeType);
      }
    },
  );

  test('an outcome reads back with the program that was proposed', () {
    final outcomes = <Outcome<Wrote>>[
      const Ran(Wrote(replaced: true)),
      const NothingRan('denied'),
      const StoppedPartway(why: 'disk full', done: null),
    ];
    for (final outcome in outcomes) {
      final json = jsonDecode(jsonEncode(Program.write.outcomeToJson(outcome)));
      expect(
        jsonEncode(
          Program.write.outcomeToJson(Program.write.outcomeFromJson(json)),
        ),
        jsonEncode(Program.write.outcomeToJson(outcome)),
      );
    }
    expect(
      () => Program.write.outcomeFromJson({'kind': 'maybe'}),
      throwsFormatException,
    );
  });

  test('a reply a driver sent reads back as posted to its address', () {
    final to = RepliesThroughDriverToAddress(
      AddressInExternalSystem.parse('whatsapp:61400000000@s.whatsapp.net')!,
    );
    final posted = PostedThroughDriverToAddress.answering(
      to,
      SourceMessageId.parse('3EB0C767D26A1D9B')!,
    );
    final program = Program.replyToOwnConversation;
    final json = jsonDecode(jsonEncode(program.outcomeToJson(Ran([posted]))));
    final back = switch (program.outcomeFromJson(json)) {
      Ran(:final output) => output,
      NothingRan() || StoppedPartway() => null,
    };
    expect(back, [posted]);
  });

  test('what is not a proposal is rejected', () {
    final proposal = {
      'place': [1, 0, 0],
      'input': 'a.dart',
    };
    expect(
      [
        for (final request in <Object?>[
          null,
          'read a.dart',
          {...proposal, 'program': 'delete'},
          {...proposal, 'program': 'start'},
          {...proposal, 'program': 'read', 'place': 'first'},
          {
            ...proposal,
            'program': 'read',
            'place': [1, 0],
          },
        ])
          _rejected(request is String ? request : jsonEncode(request)),
      ],
      [
        'not a proposal',
        'not a proposal',
        'not a program: delete',
        'not a program: start',
        'not a place',
        'not a place',
      ],
    );
  });

  test('a fetch proposal is written to the same bytes it was before the '
      'web request vocabulary 0.2, and those bytes still read', () {
    // What is_airlock_api 0.29.1 wrote: a loop restarting replays its own
    // past fetch proposals, so these must keep reading.
    const written =
        '{"place":[0,"reply",1],"program":"fetch","input":{"origin":'
        '"https://smba.trafficmanager.net","path":"/v3/conversations/c/'
        'activities","signIn":"hart-bot","keep":"text"}}';
    expect(
      Program.fetch.proposal(
        WebFetch(
          teams,
          path: conversation,
          keep: BodyToKeep.text,
          signIn: hart,
        ),
        at: ProposedForTheReply.at(0, 1),
      ),
      written,
    );
    expect(
      ActionProposedByAgentLoop.read(written),
      isA<ActionProposedByAgentLoop>().having(
        (p) => p.reach,
        'reach',
        isA<FetchesFromWeb>(),
      ),
    );
  });

  test('a fetch carrying a body or headers is rejected, not stripped', () {
    final fetch = {
      'origin': '$teams',
      'path': '/x',
      'signIn': 'hart-bot',
      'keep': 'text',
    };
    expect(
      [
        for (final extra in [
          {'body': 'case words'},
          {'headers': <String, String>{}},
          {'keep': 'everything'},
          {'path': '//evil.example/x'},
          {'path': '/a/../b'},
        ])
          _rejected(
            jsonEncode({
              'place': [1, 0, 0],
              'program': 'fetch',
              'input': {...fetch, ...extra},
            }),
          ),
      ],
      [
        startsWith('input: unexpected (body)'),
        startsWith('input: unexpected (headers)'),
        startsWith('input.keep'),
        startsWith('input.path'),
        startsWith('input.path'),
      ],
    );
  });

  test('a GET, any headers, a granted redirect rule, or no requests at all '
      'is rejected, naming the part', () {
    String propose(Object? input) => jsonEncode({
      'place': [1, 0, 0],
      'program': 'make-web-requests',
      'input': input,
    });
    final post = switch (encodeProposedRequest(teamsPost('hi'))) {
      final Map<String, Object?> json => json,
      _ => throw StateError('a request is written as an object'),
    };
    expect(
      [
        for (final input in <Object?>[
          [
            encodeProposedRequest(
              ProposedRequest.get(teams, path: conversation, signIn: hart),
            ),
          ],
          [
            {
              ...post,
              'headers': {'authorization': 'Bearer x'},
            },
          ],
          <Object?>[],
          post,
          // A tool can't say what redirects it was granted, even none.
          [
            {
              ...post,
              'redirects': {'rule': 'none'},
            },
          ],
          // Nor the old prefix grant.
          [
            {...post, 'grantedPathPrefix': '/'},
          ],
        ])
          _rejected(propose(input)),
      ],
      [
        startsWith('input[0].method'),
        'input[0]: carries a key not expected here',
        startsWith('input: no requests'),
        startsWith('input: not a list'),
        'input[0]: carries a key not expected here',
        'input[0]: carries a key not expected here',
      ],
    );
    expect(
      ActionProposedByAgentLoop.read(propose([post])),
      isA<ActionProposedByAgentLoop>(),
      reason: 'a POST with a body and its content type is read',
    );
  });

  test('a proposal to make web requests read back says exactly what it would '
      'send', () {
    final proposal = ActionProposedByAgentLoop.read(
      Program.makeWebRequests.proposal(
        ChangingRequests.of([teamsPost('open')])!,
        at: ProposedForTheReply.at(0, 1),
      ),
    );
    expect(
      proposal,
      isA<ActionProposedByAgentLoop>().having(
        (p) => p.reach,
        'reach',
        isA<MakesWebRequests>().having(
          (r) => r.requests.single.body?.text,
          'body',
          teamsMessageOf('open'),
        ),
      ),
    );
  });

  test('a model call is proposed as `model` naming only its request, and '
      'read back strictly', () {
    final request = fixtureEntryId('the request');
    final input = {'request': request.hex};
    String wire(Object? input) => jsonEncode({
      'program': 'model',
      'place': [1, 'model-call'],
      'input': input,
    });
    expect(switch (ActionProposedByAgentLoop.read(wire(input))) {
      ActionProposedByAgentLoop(program: AskTheModel()) => 'a model call',
      _ => 'not one',
    }, 'a model call');
    for (final bad in <Object?>[
      {...input, 'request': 'nope'},
      {...input, 'body': 'words of its own'},
      // What the loop proposed before the settings were the airlock's.
      {...input, 'signIn': 'nick-claude-team', 'model': 'claude-opus-5-5'},
      {...input, 'effort': 'high'},
      <String, Object?>{},
    ]) {
      expect(
        ActionProposedByAgentLoop.read(wire(bad)),
        isA<Rejected>(),
        reason: '$bad',
      );
    }
  });

  test('a place is the model call, an action of an intent, or an action of '
      'the reply, read back strictly', () {
    final places = [
      ProposedForTheModelCall.at(2),
      ProposedForAnIntent.at(2, 1, 5),
      ProposedForTheReply.at(2, 1),
    ];
    expect(
      [for (final p in places) p.toJson()],
      [
        [2, 'model-call'],
        [2, 1, 5],
        [2, 'reply', 1],
      ],
    );
    for (final place in places) {
      expect(
        PlaceInTrajectory.parse(jsonDecode(jsonEncode(place.toJson()))),
        place,
      );
    }
    for (final json in [
      null,
      1,
      'first',
      [1],
      [1, 2],
      [1, 2, 3, 4],
      [1.0, 2, 3],
      [-1, 0, 0],
      [0, -1, 0],
      [0, 0, -1],
      [-1, 'model-call'],
      [0, 'reply'],
      [0, 'reply', -1],
      [0, 'model-call', 0],
      [0, 'open-card'],
      [0, 'modelCall'],
      ['1', '2', '3'],
    ]) {
      expect(PlaceInTrajectory.parse(json), isNull, reason: '$json');
    }
    expect(() => ProposedForAnIntent.at(0, -1, 0), throwsArgumentError);
    expect(() => ProposedForTheModelCall.at(-1), throwsArgumentError);
    expect(() => ProposedForTheReply.at(0, -1), throwsArgumentError);
    expect(
      ProposedForAnIntent.at(1, 0, 0),
      isNot(ProposedForAnIntent.at(1, 1, 0)),
    );
    expect(ProposedForTheReply.at(1, 0), isNot(ProposedForTheReply.at(1, 1)));
    expect(ProposedForTheModelCall.at(1), isNot(ProposedForTheModelCall.at(2)));
  });

  test('within a step the model call comes first, then each intent, then the '
      "reply's actions", () {
    final inOrder = <PlaceInTrajectory>[
      ProposedForTheModelCall.at(1),
      ProposedForAnIntent.at(1, 0, 0),
      ProposedForAnIntent.at(1, 0, 9),
      ProposedForAnIntent.at(1, 1, 0),
      ProposedForTheReply.at(1, 0),
      ProposedForTheReply.at(1, 1),
      ProposedForTheModelCall.at(2),
    ];
    expect(inOrder.reversed.toList()..sort(), inOrder);
  });

  test('the logbook kinds name what they hold', () {
    expect(ActionProposedByAgentLoop.kind, 'action-proposed-by-agent-loop');
    expect(AirlockDecisionOnAction.kind, 'airlock-decision-on-action');
    expect(outcomeOfProposedActionKind, 'outcome-of-proposed-action');
  });

  test('a result reads back only with the proposal it answers, exactly', () {
    final id = fixtureEntryId('proposed');
    final refused = proposalRejectedToJson(id, 'why');
    expect(
      jsonEncode(refused),
      '{"proposed":"${id.hex}","result":{"kind":"nothingRan","why":"why"}}',
    );
    final back = readOutcomeOfProposedAction(jsonEncode(refused))!;
    expect(back.proposed, id);
    expect(back.result, {'kind': 'nothingRan', 'why': 'why'});
    for (final json in [
      null,
      'a line a person reads',
      {'result': null},
      {'proposed': 'nope', 'result': null},
      {'proposed': id.hex},
      {'proposed': id.hex, 'result': null, 'outcome': null},
    ]) {
      expect(
        readOutcomeOfProposedAction(jsonEncode(json)),
        isNull,
        reason: '$json',
      );
    }
  });

  group('ProgramWithInput.read', () {
    final place = ProposedForTheReply.at(2, 0);

    test('reads a program and its input as the airlock reads a proposal', () {
      final read = ProgramWithInput.read('read', 'reports/q3.txt');
      expect(
        read,
        isA<ProgramWithInput<Object?, Object?>>()
            .having((w) => w.program, 'program', Program.read)
            .having((w) => w.reach, 'reach', isA<Reads>()),
      );
      final body = switch (read) {
        final ProgramWithInput<Object?, Object?> work => work.proposal(
          at: place,
        ),
        NotAProgramWithInput(:final why) => fail(why),
      };
      expect(switch (ActionProposedByAgentLoop.read(body)) {
        ActionProposedByAgentLoop(:final place, program: ReadFile()) => place,
        _ => null,
      }, place);
    });

    test('reads `start` by its executable', () {
      expect(
        ProgramWithInput.read('start', {
          'args': ['--version'],
        }, executable: 'dart'),
        isA<ProgramWithInput<Object?, Object?>>().having(
          (w) => w.program,
          'program',
          Executable.parse('dart'),
        ),
      );
      expect(
        ProgramWithInput.read('start', {
          'args': ['--version'],
        }),
        isA<NotAProgramWithInput>(),
        reason: 'start without an executable',
      );
      expect(
        ProgramWithInput.read('start', ['--version'], executable: 'dart'),
        isA<NotAProgramWithInput>(),
      );
    });

    test('says why what it was given is not one, as the airlock would', () {
      String? why(String program, Object? input) =>
          switch (ProgramWithInput.read(program, input)) {
            NotAProgramWithInput(:final why) => why,
            ProgramWithInput() => null,
          };
      final unknown = why('delete', 'x');
      expect(unknown, 'not a program: delete');
      final badInput = why('fetch', {'origin': 'https://example.com'});
      expect(badInput, isNotNull);
      for (final (program, input, reason) in [
        ('delete', 'x', unknown),
        ('fetch', {'origin': 'https://example.com'}, badInput),
      ]) {
        expect(
          _rejected(
            jsonEncode({
              'program': program,
              'place': place.toJson(),
              'input': input,
            }),
          ),
          reason,
        );
      }
    });
  });

  test('names are checked once, at the boundary', () {
    expect(
      ['', ' ', 'git status', 'git\tlog'].map(Executable.parse),
      everyElement(isNull),
    );
    expect(Executable.parse('git'), Executable.parse('git'));
    expect(Executable.parse('git'), isNot(Executable.parse('dart')));
  });
}

/// Why [body] is not a proposal; fails the test when it is one.
String _rejected(String body) => switch (ActionProposedByAgentLoop.read(body)) {
  Rejected(:final why) => why,
  ActionProposedByAgentLoop() => fail('read as a proposal: $body'),
};
