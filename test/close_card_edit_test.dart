import 'package:is_airlock_api/is_airlock_api.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_shapes/testing.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart';
import 'package:test/test.dart';

/// A writer as a module outside this package would write one, from the
/// public library alone.
final class _NotesTheResult
    implements WritesCloseCardEditBodies<RepliesUnderWebAddress> {
  @override
  RequestBody draw(
    TrajectoryId trajectory,
    ReplyContent content,
    ClosePressResult result,
  ) => RequestBody('${content.text.value} (${result.name})', ContentType.json);

  @override
  Outcome<void> edited(WebResponse response) => const Ran(null);
}

void main() {
  test('a module can write close-card edit bodies from the public library', () {
    final body = _NotesTheResult().draw(
      TrajectoryId.startedBy(fixtureEntryId('a trajectory')),
      ReplyContent(text: ReplyText.parse('done')!),
      ClosePressResult.noDecisionInTime,
    );
    expect(body.text, 'done (noDecisionInTime)');
  });

  test('a close press ends in exactly three ways', () {
    expect(ClosePressResult.values, [
      ClosePressResult.closed,
      ClosePressResult.notOpenAtAddress,
      ClosePressResult.noDecisionInTime,
    ]);
  });
}
