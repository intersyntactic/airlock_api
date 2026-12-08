part of 'action.dart';

/// Writes the web requests that post a reply to an endpoint of kind [E],
/// one whose address confines the conversation, such as Teams', and reads
/// back what each one posted. Pure: it holds no secret and sends nothing, so
/// the web requests driver knows nothing of the chat service.
///
/// The airlock decides on the whole [ReplyContent], its footer included,
/// and on the endpoint. Every request [draw] writes must be at an address
/// that endpoint admits, which the airlock checks before any is sent. It
/// carries no sign-in: the airlock sets the one it granted. How the text is
/// split into messages the service will take is this writer's, so one reply
/// may be several requests, sent in order.
///
/// [posted] returns the id the service gave the message, never a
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

  /// What one of [draw]'s requests posted, read from its [response]: [Ran]
  /// with the id the service gave the message; [NothingRan] only when the
  /// response itself says nothing posted, such as a 4xx, with its error as
  /// `why`; [StoppedPartway] with `done` null when it can't be told, such as
  /// a 5xx or a body that won't parse, since the message may have posted.
  Outcome<ServerAssignedMessageId> posted(WebResponse response);
}

/// Splits a reply to an endpoint that takes every reply at one address and
/// names the conversation in the body, such as Slack's, into the text of
/// each message, and reads back what each one posted.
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

  /// What one of the airlock's requests posted, read from its [response]:
  /// [Ran] with the id the service gave the message; [NothingRan] only when
  /// the response itself says nothing posted, such as Slack's
  /// `"ok": false` or a 4xx, with its error as `why`; [StoppedPartway] with
  /// `done` null when it can't be told, such as a 5xx or a body that won't
  /// parse, since the message may have posted.
  Outcome<ServerAssignedMessageId> posted(WebResponse response);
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
/// under the endpoint's prefix if it is redirected.
final class GrantedReplyUnderWebAddress extends GrantedReply {
  GrantedReplyUnderWebAddress._(
    this.to,
    this.asSignIn,
    this._drawn,
    this.requests,
  );

  /// [drawn] granted to go to [to] as [asSignIn]; null when there are none,
  /// or one is a GET or names its own sign-in, or [GrantedRequest.under]
  /// refuses to bind it to stay under [to]'s prefix, which it does for any
  /// request that prefix doesn't cover.
  static GrantedReplyUnderWebAddress? of(
    RepliesUnderWebAddress to, {
    required SignIn asSignIn,
    required List<ProposedRequest> drawn,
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
          keep: request.keep,
        ),
        staysUnder,
        keeps: const KeepsWholeBody(),
      );
      if (granted == null) return null;
      requests.add(granted);
    }
    return GrantedReplyUnderWebAddress._(
      to,
      asSignIn,
      List.unmodifiable(drawn),
      List.unmodifiable(requests),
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
/// [PinnedBodyFields.replyBody] of that text, following no redirect.
final class GrantedReplyWithPinnedBody extends GrantedReply {
  GrantedReplyWithPinnedBody._(
    this.to,
    this.asSignIn,
    this._pieces,
    this.requests,
  );

  /// [pieces] granted to go to [to] as [asSignIn]; null when there are
  /// none.
  static GrantedReplyWithPinnedBody? of(
    RepliesWithPinnedBodyFields to, {
    required SignIn asSignIn,
    required List<ReplyText> pieces,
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
          keeps: const KeepsWholeBody(),
        )!, // FollowsNoRedirect and KeepsWholeBody are granted to any request.
      );
    }
    return GrantedReplyWithPinnedBody._(
      to,
      asSignIn,
      List.unmodifiable(pieces),
      List.unmodifiable(requests),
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
}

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
  /// text only when it alone is over the limit. Never
  /// empty: the airlock refuses an empty list as [NothingRan], so nothing
  /// is sent and the reply is never recorded as posted.
  List<ReplyText> draw(ReplyContent content);
}
