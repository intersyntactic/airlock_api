part of 'action.dart';

/// Writes the web requests that post a reply to an endpoint of kind [E],
/// one whose address confines the conversation, such as Teams', and says
/// how their responses are read. Pure: it holds no secret and sends
/// nothing, so the web requests driver knows nothing of the chat service.
///
/// The airlock decides on the whole [ReplyContent], its footer included,
/// and on the endpoint. Every request [draw] writes must be at an address
/// that endpoint admits, which the airlock checks before any is sent. It
/// carries no sign-in: the airlock sets the one it granted. How the text is
/// split into messages the service will take is this writer's, so one reply
/// may be several requests, sent in order.
///
/// [readingRule] reads only the id the service gave each message, never a
/// [PostedMessage]: that is made from the endpoint the airlock granted, so
/// the logbook's conversation is the grant's, never the writer's.
///
/// A [RepliesWithPinnedBodyFields] endpoint's requests are the airlock's to
/// build, so its writer is a [WritesPinnedBodyReplyRequests], which draws
/// only text; a reply a driver sends is written by
/// [WritesReplyContentForDriver].
abstract interface class WritesReplyRequests<E extends RepliesUnderWebAddress> {
  /// The requests that post [content] to [to], in the order they are to be
  /// sent. [trajectory] is the one replying, as the trusted side knows it,
  /// for anything in the reply that answers back to it, such as a button to
  /// close it; never taken from the proposal.
  ///
  /// Returns [] for content it can't write; it shouldn't throw. The airlock
  /// denies the reply as [ReplyDoesNotFitEndpoint] for either, before
  /// anything is sent.
  List<ProposedRequest> draw(
    E to,
    TrajectoryId trajectory,
    ReplyContent content,
  );

  /// How the responses to [draw]'s requests are read: which answers mean
  /// the service refused and posted nothing, such as Teams' 4xx, and where
  /// a response names the message it posted. The grant records it, so the
  /// decision says how its reply is read.
  CreationReadingRule get readingRule;
}

/// Splits a reply to an endpoint that takes every reply at one address and
/// names the conversation in the body, such as Slack's, into the text of
/// each message, and says how their responses are read.
///
/// It writes no request. The airlock builds each one: a POST to the
/// endpoint's origin and path whose body is the endpoint's
/// [PinnedBodyFields.replyBody] of one piece, its pins and that text and
/// nothing else, so no writer can aim a reply at another conversation or
/// add a field to it.
///
/// Several services can share this endpoint kind, so the airlock picks the
/// writer by the endpoint's address: each writer names the [addresses] it
/// writes to, and no two writers given to one airlock may name the same one.
abstract interface class WritesPinnedBodyReplyRequests {
  /// The addresses this writer's replies are sent to, such as
  /// `https://slack.com` with `/api/chat.postMessage`.
  Set<({Origin origin, WebPath path})> get addresses;

  /// [content] as the text of each message to post to [to], in order,
  /// each within the service's limits. [trajectory] is the one replying, as
  /// the trusted side knows it.
  ///
  /// Returns [] for content it can't write; it shouldn't throw. The airlock
  /// denies the reply as [ReplyDoesNotFitEndpoint] for either, before
  /// anything is sent.
  List<ReplyText> draw(
    RepliesWithPinnedBodyFields to,
    TrajectoryId trajectory,
    ReplyContent content,
  );

  /// How the responses to the airlock's requests are read: which answers
  /// mean the service refused and posted nothing, such as Slack's
  /// `"ok": false` with an error it lists as a refusal, and where a
  /// response names the message it posted. The grant records it.
  CreationReadingRule get readingRule;
}

/// What an allowed reply sends, to [to] as [asSignIn]: drawn when it is
/// decided, so the decision is the approved form and a driver sends exactly
/// what the airlock decided on, never the proposal's content. Each case is
/// made only by its `of`, from what its endpoint's writer drew, and the
/// logbook keeps only that, so whoever reads it back rebuilds the same
/// requests through the same `of`.
sealed class GrantedReply {
  const GrantedReply();

  /// The trajectory's own endpoint, never one the proposal names.
  ReplyEndpoint get to;

  /// The sign-in the rules let a reply to [to] go as.
  SignIn get asSignIn;
}

/// A reply under a web address, such as Teams': the requests its
/// [WritesReplyRequests] drew, each sent as [asSignIn] and bound to stay
/// under the endpoint's prefix if it is redirected, and read by
/// [readingRule].
final class GrantedReplyUnderWebAddress extends GrantedReply {
  GrantedReplyUnderWebAddress._(
    this.to,
    this.asSignIn,
    this._drawn,
    this.requests,
    this.readingRule,
  );

  /// [drawn] granted to go to [to] as [asSignIn] and be read by
  /// [readingRule], each keeping only the fields the rule reads, whatever
  /// the writer asked to keep; null when there are none, or one is a GET or
  /// names its own sign-in, or [GrantedRequest.under] refuses to bind it to stay
  /// under [to]'s prefix, which it does for any request that prefix doesn't
  /// cover.
  static GrantedReplyUnderWebAddress? of(
    RepliesUnderWebAddress to, {
    required SignIn asSignIn,
    required List<ProposedRequest> drawn,
    required CreationReadingRule readingRule,
  }) {
    if (drawn.isEmpty) return null;
    final staysUnder = RedirectsStayUnder(to.prefix);
    final requests = <GrantedRequest>[];
    for (final request in drawn) {
      final method = request.method.changing;
      // A request outside the prefix is refused by `under` below.
      if (method == null || request.signIn != null) {
        return null;
      }
      final granted = GrantedRequest.under(
        ProposedRequest.change(
          request.origin,
          method: method,
          path: request.path,
          signIn: asSignIn,
          body: request.body,
          keep: BodyToKeep.text,
        ),
        staysUnder,
        keeps: readingRule.keeps,
      );
      if (granted == null) return null;
      requests.add(granted);
    }
    return GrantedReplyUnderWebAddress._(
      to,
      asSignIn,
      List.unmodifiable(drawn),
      List.unmodifiable(requests),
      readingRule,
    );
  }

  @override
  final RepliesUnderWebAddress to;

  @override
  final SignIn asSignIn;

  /// The requests as the writer drew them, with no sign-in and no redirect
  /// rule: kept only for the logbook, which rebuilds [requests] from them,
  /// so no driver can send them in place of [requests].
  final List<ProposedRequest> _drawn;

  /// What is sent, in order: the only requests a driver may send.
  final List<GrantedRequest> requests;

  /// How each response is read: the writer's rule, recorded with the grant.
  final CreationReadingRule readingRule;

  /// What [sent], the outcome of each of [requests] in order, posted:
  /// [readingRule]'s reading, each id it read a message under [to]. An id
  /// that isn't a [ServerAssignedMessageId] stops it partway, since that
  /// message was posted but can't be recorded.
  Outcome<List<PostedMessage>> outcomeOf(List<Outcome<WebResponse>> sent) =>
      _postedMessages(
        readingRule.outcomeOf(sent),
        (id) => switch (ServerAssignedMessageId.parse(id.value)) {
          final id? => PostedUnderWebAddress.answering(to, id),
          null => null,
        },
      );
}

/// The content type of every pinned-body reply, as conversation
/// vocabulary's reply-body design (D3) fixes it: JSON with its charset, as
/// Slack's Web API asks for. One value, so whoever builds a reply from its
/// grant sends the same bytes.
final pinnedReplyContentType = ContentType.parse(
  'application/json; charset=utf-8',
)!; // a well-formed media type

/// A reply to an endpoint that names its conversation in the body, such as
/// Slack's: the text of each message its [WritesPinnedBodyReplyRequests]
/// drew, each sent as one POST whose body is the endpoint's
/// [PinnedBodyFields.replyBody] of that text, following no redirect, and
/// read by [readingRule].
final class GrantedReplyWithPinnedBody extends GrantedReply {
  GrantedReplyWithPinnedBody._(
    this.to,
    this.asSignIn,
    this._pieces,
    this.requests,
    this.readingRule,
  );

  /// [pieces] granted to go to [to] as [asSignIn] and be read by
  /// [readingRule], each keeping only the fields the rule reads; null when
  /// there are none.
  static GrantedReplyWithPinnedBody? of(
    RepliesWithPinnedBodyFields to, {
    required SignIn asSignIn,
    required List<ReplyText> pieces,
    required CreationReadingRule readingRule,
  }) {
    if (pieces.isEmpty) return null;
    final requests = <GrantedRequest>[];
    for (final piece in pieces) {
      final body = to.pinned.replyBody(piece);
      requests.add(
        GrantedRequest.under(
          ProposedRequest.change(
            to.origin,
            method: ChangingMethod.post,
            path: to.path,
            signIn: asSignIn,
            body: RequestBody(jsonEncode(body), pinnedReplyContentType),
            keep: BodyToKeep.text,
          ),
          const FollowsNoRedirect(),
          keeps: readingRule.keeps,
        )!, // FollowsNoRedirect is granted to any request, and a rule's
        // KeepsJsonFields to any that keeps text, as this one does.
      );
    }
    return GrantedReplyWithPinnedBody._(
      to,
      asSignIn,
      List.unmodifiable(pieces),
      List.unmodifiable(requests),
      readingRule,
    );
  }

  @override
  final RepliesWithPinnedBodyFields to;

  @override
  final SignIn asSignIn;

  /// The text of each message, kept only for the logbook, which rebuilds
  /// [requests] from it, so no driver can send the text without its pins.
  final List<ReplyText> _pieces;

  /// What is sent, in order: the only requests a driver may send.
  final List<GrantedRequest> requests;

  /// How each response is read: the writer's rule, recorded with the grant.
  final CreationReadingRule readingRule;

  /// What [sent], the outcome of each of [requests] in order, posted:
  /// [readingRule]'s reading, each id it read a message posted to [to].
  /// An id is taken only when it is all `A`-`Z`, `a`-`z`, `0`-`9`, `.`,
  /// `_` or `-`, and not `.` or `..`; any other stops it partway naming the
  /// id, since that
  /// message was posted but its id can't be trusted to name it.
  Outcome<List<PostedMessage>> outcomeOf(List<Outcome<WebResponse>> sent) =>
      _postedMessages(
        readingRule.outcomeOf(sent),
        (id) => switch (_pinnedBodyMessageId.hasMatch(id.value)
            ? ServerAssignedMessageId.parse(id.value)
            : null) {
          final id? => PostedWithPinnedBodyFields.answering(to, id),
          null => null,
        },
      );
}

/// A pinned-body reply's message id: only the characters Slack's `ts` uses,
/// and never `.` or `..` alone, since a module can put it back into an
/// address unescaped, where those name a directory.
final _pinnedBodyMessageId = RegExp(r'^(?!\.{1,2}$)[A-Za-z0-9._-]+$');

/// [created] with each id turned into a message by [posted]. An id [posted]
/// refuses (null) was still posted, so it turns [Ran] into [StoppedPartway]
/// and is named in `why`, and every other message read is kept; a `done`
/// that can't be told stays null; [NothingRan] passes through.
Outcome<List<PostedMessage>> _postedMessages(
  Outcome<List<CreatedId>> created,
  PostedMessage? Function(CreatedId id) posted,
) {
  final List<CreatedId> ids;
  final String? why;
  final WhatWouldFixIt? whatWouldFixIt;
  switch (created) {
    case NothingRan():
      return created;
    case Ran(:final output):
      (ids, why, whatWouldFixIt) = (output, null, null);
    case StoppedPartway(
      done: null,
      why: final stopped,
      whatWouldFixIt: final fix,
    ):
      return StoppedPartway(why: stopped, done: null, whatWouldFixIt: fix);
    case StoppedPartway(
      :final done?,
      why: final stopped,
      whatWouldFixIt: final fix,
    ):
      (ids, why, whatWouldFixIt) = (done, stopped, fix);
  }
  final messages = <PostedMessage>[];
  final refused = <String>[];
  for (final id in ids) {
    switch (posted(id)) {
      case final message?:
        messages.add(message);
      case null:
        refused.add(_namedId(id));
    }
  }
  if (why == null && refused.isEmpty) return Ran(List.unmodifiable(messages));
  return StoppedPartway(
    why: [?why, for (final id in refused) 'not a message id: $id'].join('; '),
    done: List.unmodifiable(messages),
    whatWouldFixIt: whatWouldFixIt,
  );
}

/// [id] as a `why` can name it: as written when it is printable ASCII of
/// at most 256 characters, else only its length, so no control character
/// or text direction override reaches a log line.
String _namedId(CreatedId id) => _printableId.hasMatch(id.value)
    ? '"${id.value}"'
    : 'one of ${id.value.length} characters, not all printable';

final _printableId = RegExp(r'^[\x21-\x7e]{1,256}$');

/// A reply a driver sends, such as a WhatsApp linked device: the text of
/// each message its [WritesReplyContentForDriver] drew, to the address the
/// endpoint holds.
final class GrantedReplyThroughDriver extends GrantedReply {
  GrantedReplyThroughDriver._(this.to, this.asSignIn, this.pieces);

  /// [pieces] granted to go to [to] as [asSignIn]; null when there are
  /// none.
  static GrantedReplyThroughDriver? of(
    RepliesThroughDriverToAddress to, {
    required SignIn asSignIn,
    required List<ReplyText> pieces,
  }) => pieces.isEmpty
      ? null
      : GrantedReplyThroughDriver._(to, asSignIn, List.unmodifiable(pieces));

  @override
  final RepliesThroughDriverToAddress to;

  @override
  final SignIn asSignIn;

  /// The text of each message, in order.
  final List<ReplyText> pieces;
}

/// Writes the content of a reply that a driver sends, such as a WhatsApp
/// linked device, rather than the airlock as web requests.
///
/// It draws only the pieces of text, never an address: the airlock attaches
/// the address it granted, unread, so no writer can aim a reply at another
/// conversation.
///
/// The airlock decides on the whole [ReplyContent], footer included, and
/// draws after. So [draw] must be pure: the same content always draws the
/// same pieces, since a driver derives each message's id from the grant
/// and the piece's index, and deciding again must draw them again.
abstract interface class WritesReplyContentForDriver {
  /// [content] as the messages to send, in order, each within the
  /// service's length limit. The footer joins the last piece when both
  /// fit, and is a piece of its own when they don't; it is split like the
  /// text only when it alone is over the limit. Never empty: nothing
  /// checks the list after [draw] returns it, so an empty one would send
  /// no message.
  List<ReplyText> draw(ReplyContent content);
}
