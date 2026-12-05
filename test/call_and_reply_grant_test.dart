import 'package:is_airlock_api/is_airlock_api.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_file_request_vocabulary/is_file_request_vocabulary.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_program_request_vocabulary/is_program_request_vocabulary.dart';
import 'package:is_relative_path_vocabulary/is_relative_path_vocabulary.dart';
import 'package:is_shapes/testing.dart';
import 'package:is_sign_in_vocabulary/is_sign_in_vocabulary.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart';
import 'package:test/test.dart';

import 'fixtures.dart';

/// Records the call settings and reply endpoints it is handed.
final class _RecordsGrants implements CarriesOutEachProgram {
  final calls = <CallSettingsGranted>[];
  final replies = <({ReplyEndpoint to, SignIn asSignIn})>[];

  @override
  Future<Outcome<ModelReply>>? askTheModel(
    ModelRequestEntryId call,
    CallSettingsGranted granted,
  ) {
    calls.add(granted);
    return null;
  }

  @override
  Future<Outcome<List<PostedMessage>>>? replyToOwnConversation(
    ReplyContent content,
    ({ReplyEndpoint to, SignIn asSignIn}) granted,
  ) {
    replies.add(granted);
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
  Future<Outcome<List<WebResponse>>>? makeWebRequests(
    List<GrantedRequest> requests,
  ) => null;

  @override
  Future<Outcome<WebResponse>>? fetchFromWeb(GrantedRequest fetch) => null;
}

void main() {
  final call = ModelRequestEntryId(request: fixtureEntryId('a model request'));
  final content = ReplyContent(text: ReplyText.parse('done')!);
  final asStartingModel = CallGoesAsStartingModel(sonnet, rules: rules);
  final toReply = Allow.toReplyTo(
    ownWhatsApp,
    asSignIn: hart,
    addressedTo: addressed,
    by: byRow,
  );

  test("a model call is handed the allow's own call settings", () {
    final by = _RecordsGrants();
    Program.askTheModel.carriedOutBy(
      by,
      call,
      Allow.toCallTheModel(asStartingModel, addressedTo: addressed),
    );
    expect(by.calls, [same(asStartingModel)]);
  });

  test("a reply is handed the allow's own endpoint and sign-in", () {
    final by = _RecordsGrants();
    Program.replyToOwnConversation.carriedOutBy(by, content, toReply);
    expect(by.replies, [(to: ownWhatsApp, asSignIn: hart)]);
  });

  final grantingNothing = Allow.withNoWebRequests(
    addressedTo: addressed,
    by: null,
  );

  for (final (name, allowed) in [
    ('no grant', grantingNothing),
    ("a reply's grant", toReply),
  ]) {
    test('a model call allowed with $name reaches no driver', () async {
      final by = _RecordsGrants();
      final outcome = await Program.askTheModel.carriedOutBy(by, call, allowed);
      expect(outcome, isA<NothingRan>());
      expect(by.calls, isEmpty);
    });
  }

  for (final (name, allowed) in [
    ('no grant', grantingNothing),
    (
      "a model call's grant",
      Allow.toCallTheModel(asStartingModel, addressedTo: addressed),
    ),
  ]) {
    test('a reply allowed with $name reaches no driver', () async {
      final by = _RecordsGrants();
      final outcome = await Program.replyToOwnConversation.carriedOutBy(
        by,
        content,
        allowed,
      );
      expect(outcome, isA<NothingRan>());
      expect(by.replies, isEmpty);
    });
  }
}
