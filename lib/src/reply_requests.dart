part of 'action.dart';

/// Writes the web requests that post a reply to an endpoint of kind [E],
/// and reads back what each one posted. Pure: it holds no secret and sends
/// nothing, so the web requests driver knows nothing of the chat service.
///
/// The airlock decides on the whole [ReplyContent], its footer included,
/// and on the endpoint. Every request [draw] writes must be one that
/// endpoint admits, which the airlock checks before any is sent: its
/// address, and for [RepliesWithPinnedBodyFields] its body too. It carries
/// no sign-in: the airlock sets the one it granted. How the text is split
/// into messages the service will take is this writer's, so one reply may
/// be several requests, sent in order.
///
/// [posted] returns the id the service gave the message, never a
/// [PostedMessage]: that is made from the endpoint the airlock granted, so
/// the logbook's conversation is the grant's, never the writer's.
///
/// Only a [WebReplyEndpoint] has an address a web request can go to; a
/// reply a driver sends is written by [WritesReplyContentForDriver].
abstract interface class WritesReplyRequests<E extends WebReplyEndpoint> {
  /// The requests that post [content] to [to], in the order they are to be
  /// sent. [trajectory] is the one replying, as the trusted side knows it,
  /// for anything in the reply that answers back to it, such as a button to
  /// close it; never taken from the proposal.
  List<ProposedRequest> draw(
    E to,
    TrajectoryId trajectory,
    ReplyContent content,
  );

  /// What one of [draw]'s requests posted, read from its [response]: [Ran]
  /// with the id the service gave the message; [NothingRan] only when the
  /// response itself says nothing posted, such as Slack's `"ok": false` or
  /// a 4xx, with its error as `why`; [StoppedPartway] with `done` null when
  /// it can't be told, such as a 5xx or a body that won't parse, since the
  /// message may have posted.
  Outcome<ServerAssignedMessageId> posted(WebResponse response);
}

/// A [WritesReplyRequests] for endpoints that take every reply at one
/// address and name the conversation in the body, such as Slack's and
/// WhatsApp's.
///
/// Several services can share this endpoint kind, so the airlock picks the
/// writer by the endpoint's address: each writer names the [addresses] it
/// writes to, and no two writers given to one airlock may name the same one.
abstract interface class WritesPinnedBodyReplyRequests
    implements WritesReplyRequests<RepliesWithPinnedBodyFields> {
  /// The addresses this writer's replies are sent to, such as
  /// `https://slack.com` with `/api/chat.postMessage`.
  Set<({Origin origin, WebPath path})> get addresses;
}

/// How a person's press of Close on a reply's card went, as the card shows
/// it afterwards.
enum ClosePressResult {
  /// The trajectory closed.
  closed,

  /// The close was refused because the trajectory the card names was not
  /// the one open at its address: it had already closed, it belongs to
  /// another address, or nothing was open there. These can't be told
  /// apart, so the card must not say the trajectory is closed.
  notOpenAtAddress,

  /// No decision on the press came within the airlock's time limit; the
  /// card offers the close again. A decision that comes later can still
  /// make it [closed].
  noDecisionInTime,
}

/// Writes the body of the edit that redraws a reply's last card to show how
/// a press of its Close went, and reads back whether the edit took.
///
/// Only the body is this writer's. The airlock sends the edit to the
/// reply's last recorded [PostedMessage], the one carrying Close, on the
/// endpoint and as the sign-in that reply was granted, so no writer can aim
/// an edit at another message. The airlock calls [draw] only with what the
/// logbook recorded for that reply, so an edit carries only what the reply
/// it edits could carry.
///
/// Only for endpoints of kind [E], a [RepliesUnderWebAddress] such as
/// Teams', whose writer already draws the body of each post. A pinned-body
/// endpoint's edit is built by its vocabulary, as its posts are, so no
/// writer of one compiles.
abstract interface class WritesCloseCardEditBodies<
  E extends RepliesUnderWebAddress
> {
  /// The body that redraws the last card of the reply of [content] in
  /// [trajectory] to show [result]: the card it was posted as, with the
  /// close offer replaced. [trajectory] is the one the reply came from, as
  /// the trusted side knows it, for a card that offers the close again.
  RequestBody draw(
    TrajectoryId trajectory,
    ReplyContent content,
    ClosePressResult result,
  );

  /// Whether the edit took, read from its [response]: [Ran] when it did;
  /// [NothingRan] only when the response itself says nothing changed, such
  /// as a 4xx, with its error as `why`; [StoppedPartway] with `done` null
  /// when it can't be told, such as a 5xx or a body that won't parse, since
  /// the edit may have taken.
  Outcome<void> edited(WebResponse response);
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
