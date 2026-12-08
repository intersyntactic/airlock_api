import 'package:checked_json/checked_json.dart';
import 'package:is_airlock_api/is_airlock_api.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_shapes/is_shapes.dart';
import 'package:is_shapes/testing.dart';
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart';
import 'package:test/test.dart';

/// A pinned-body writer as a module outside this package would write one,
/// from the public library alone: it draws text, never a request.
final class _OnePiece implements WritesPinnedBodyReplyRequests {
  @override
  Set<({Origin origin, WebPath path})> get addresses => {
    (
      origin: Origin.parse('https://slack.com')!,
      path: WebPath.parse('/api/chat.postMessage')!,
    ),
  };

  @override
  List<ReplyText> draw(
    RepliesWithPinnedBodyFields to,
    TrajectoryId trajectory,
    ReplyContent content,
  ) => [content.text];

  @override
  Outcome<ServerAssignedMessageId> posted(WebResponse response) =>
      const NothingRan('not read here');
}

void main() {
  test('a pinned-body writer draws only the text of each message', () {
    final to = RepliesWithPinnedBodyFields.at(
      origin: Origin.parse('https://slack.com')!,
      path: WebPath.parse('/api/chat.postMessage')!,
      pinned: PinnedBodyFields.pinning({
        BodyFieldName.parse('channel')!: 'C123',
      }, textField: BodyFieldName.parse('text')!)!,
    )!;
    final pieces = _OnePiece().draw(
      to,
      TrajectoryId.startedBy(fixtureEntryId('a trajectory')),
      ReplyContent(text: ReplyText.parse('done')!),
    );
    expect(pieces.map((piece) => piece.value), ['done']);
    expect(
      to.pinned.replyBody(pieces.single),
      JsonObject.of({'channel': 'C123', 'text': 'done'}),
    );
  });
}
