import 'package:is_airlock_api/is_airlock_api.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_program_request_vocabulary/is_program_request_vocabulary.dart';
import 'package:is_relative_path_vocabulary/is_relative_path_vocabulary.dart';
import 'package:is_file_request_vocabulary/is_file_request_vocabulary.dart';
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

/// Records the web requests it is handed, bound to their rules.
final class _RecordsWebRequests implements CarriesOutEachProgram {
  final handed = <GrantedRequest>[];

  @override
  Future<Outcome<List<WebResponse>>> makeWebRequests(
    List<GrantedRequest> requests,
  ) async {
    handed.addAll(requests);
    return const Ran(<WebResponse>[]);
  }

  @override
  Future<Outcome<WebResponse>>? fetchFromWeb(GrantedRequest fetch) {
    handed.add(fetch);
    return null;
  }

  @override
  Future<Outcome<ReadResult>>? readFile(RelativePath path) => null;

  @override
  Future<Outcome<BytesReadResult>>? readFileBytes(RelativePath path) => null;

  @override
  Future<Outcome<Wrote>>? writeFile(FileText file) => null;

  @override
  Future<Outcome<ExecResult>>? runExecutable(ProgramName program, Args args) =>
      null;

  @override
  Future<Outcome<ModelReply>>? askTheModel(ModelCallNamingRequestEntry call) =>
      null;

  @override
  Future<Outcome<List<PostedMessage>>>? replyToOwnConversation(
    ReplyContent content,
  ) => null;
}

Allow _granting(List<RedirectRule> rules) =>
    Allow(by: null, grantedRedirects: rules);

RedirectRule _stayUnder(String prefix) =>
    RedirectsStayUnder(AddressPrefix.of(teams, PathPrefix.parse(prefix)!));

void main() {
  final two = ChangingRequests.of([teamsPost('a'), teamsPost('b')])!;

  test('web requests reach the driver each bound to its own rule, in '
      'order', () async {
    final by = _RecordsWebRequests();
    final rules = [const FollowsNoRedirect(), _stayUnder('/v3/')];
    final outcome = await Program.makeWebRequests.carriedOutBy(
      by,
      two,
      _granting(rules),
    );
    expect(outcome, isA<Ran<List<WebResponse>>>());
    expect([for (final g in by.handed) g.redirects], rules);
    expect([for (final g in by.handed) g.proposed], two.requests);
  });

  test('nothing reaches the driver when the grant does not hold one rule a '
      'request can take for each request', () async {
    for (final (why, allowed) in [
      ('no rules', const Allow.withNoWebRequests(by: null)),
      ('too few', _granting([const FollowsNoRedirect()])),
      (
        'too many',
        _granting([
          const FollowsNoRedirect(),
          const FollowsNoRedirect(),
          const FollowsNoRedirect(),
        ]),
      ),
      (
        'a prefix that does not cover its request',
        _granting([const FollowsNoRedirect(), _stayUnder('/elsewhere/')]),
      ),
      (
        "a second site that is the request's own",
        _granting([const FollowsNoRedirect(), RedirectsTo.of(teams)!]),
      ),
    ]) {
      final by = _RecordsWebRequests();
      final outcome = await Program.makeWebRequests.carriedOutBy(
        by,
        two,
        allowed,
      );
      expect(outcome, isA<NothingRan>(), reason: why);
      expect(by.handed, isEmpty, reason: why);
    }
  });

  test('a fetch reaches the driver as one GET bound to its one rule, and '
      'not at all without one', () async {
    final fetch = WebFetch(
      teams,
      path: conversation,
      keep: BodyToKeep.text,
      signIn: hart,
    );
    final bound = _RecordsWebRequests();
    Program.fetch.carriedOutBy(bound, fetch, _granting([_stayUnder('/v3/')]));
    expect(bound.handed.single.proposed.method, Method.get);
    expect(bound.handed.single.proposed.path, conversation);
    expect(bound.handed.single.proposed.signIn, hart);
    expect(bound.handed.single.proposed.origin, teams);
    expect(bound.handed.single.proposed.keep, BodyToKeep.text);
    expect(bound.handed.single.redirects, _stayUnder('/v3/'));

    final unbound = _RecordsWebRequests();
    expect(
      await Program.fetch.carriedOutBy(
        unbound,
        fetch,
        const Allow.withNoWebRequests(by: null),
      ),
      isA<NothingRan>(),
    );
    expect(unbound.handed, isEmpty);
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

  test('a web outcome recorded before the web request vocabulary 0.2 no '
      'longer reads back', () {
    // What is_airlock_api 0.29.1 wrote for a fetch that ran.
    final written = {
      'kind': 'ran',
      'output': {
        'status': 200,
        'created': null,
        'refusedBecause': null,
        'body': {'kind': 'text', 'text': 'hello'},
      },
    };
    expect(() => Program.fetch.outcomeFromJson(written), throwsFormatException);
  });
}
