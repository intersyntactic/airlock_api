part of 'action.dart';

// Deciding: the airlock reads a proposal with what it holds about the
// proposal's trajectory, asks the one callback for the proposal's kind for a
// ruling, and [ProposalToDecide.decided] builds the allow or the deny from
// the proposal's own action. A ruling carries no payload, destination or
// account: only what let the action through, its rules, and what was read.

/// What the airlock holds about a trajectory, read from its chain, to
/// decide a proposal on it: its `id`; the `suit` trajectory_runner assigned
/// it once, which picks its file and program drivers; and where its replies
/// go, the endpoint the docking station admitted with the writer for that
/// endpoint's kind, null when it has none. Each is fixed for the
/// trajectory's life. Pairing a proposal with its own trajectory's record
/// is the airlock's.
typedef TrajectoryOnRecord = ({
  TrajectoryId id,
  Suit suit,
  ReplyEndpointWithWriter? reply,
});

/// A trajectory's reply endpoint with the module writer for its kind, so an
/// endpoint is never paired with another kind's writer.
sealed class ReplyEndpointWithWriter {
  const ReplyEndpointWithWriter();

  /// The endpoint the docking station recorded.
  ReplyEndpoint get to;
}

/// An endpoint under a web address, such as Teams', and its writer.
final class UnderWebAddressWithWriter extends ReplyEndpointWithWriter {
  const UnderWebAddressWithWriter(this.to, this.writer);

  @override
  final RepliesUnderWebAddress to;

  final WritesReplyRequests<RepliesUnderWebAddress> writer;
}

/// An endpoint that pins its conversation in the body, such as Slack's,
/// and the writer the airlock picked for its address.
final class PinnedBodyWithWriter extends ReplyEndpointWithWriter {
  const PinnedBodyWithWriter(this.to, this.writer);

  @override
  final RepliesWithPinnedBodyFields to;

  final WritesPinnedBodyReplyRequests writer;
}

/// An endpoint a driver sends to, such as a WhatsApp linked device. No
/// driver sends one yet, so a reply to it is denied.
final class ThroughDriverEndpoint extends ReplyEndpointWithWriter {
  const ThroughDriverEndpoint(this.to);

  @override
  final RepliesThroughDriverToAddress to;
}

/// What reading a stored request as a proposal came to.
sealed class ReadToDecide {
  /// The stored request's id: what the logbook named it.
  EntryId get id;
}

/// A stored request that is not a proposal to decide, because [why]. The
/// airlock keeps [refused], then the outcome it gives, extending it.
final class NotAProposalToDecide implements ReadToDecide {
  const NotAProposalToDecide._(this.id, this.why);

  @override
  final EntryId id;

  final String why;

  /// The airlock's deny on this entry.
  AirlockRefusalOfUndecidedEntry refused() =>
      AirlockRefusalOfUndecidedEntry._(id, NotAProposal._(why));
}

/// A proposal the airlock is to decide, on [trajectory].
final class ProposalToDecide implements ReadToDecide {
  ProposalToDecide._(this.id, this.trajectory, this._proposal);

  /// [storedRequest], the bytes the logbook stored (`<kind>`, `<previous>`,
  /// then the body), read as a proposal on [trajectory], or why it is not
  /// one. Its id is [ObjectId.of] those bytes, header and body together, as
  /// the logbook names the entry; never passed in.
  static ReadToDecide read(
    Uint8List storedRequest,
    TrajectoryOnRecord trajectory,
  ) {
    final id = EntryId.parse(ObjectId.of(storedRequest).hex)!; // same digest
    final first = storedRequest.indexOf(0x0a);
    final second = first < 0 ? -1 : storedRequest.indexOf(0x0a, first + 1);
    if (second < 0) return NotAProposalToDecide._(id, 'not a logbook request');
    final kind = String.fromCharCodes(storedRequest, 0, first);
    if (kind != ActionProposedByAgentLoop.kind) {
      return NotAProposalToDecide._(id, 'not a proposal');
    }
    final String body;
    try {
      body = utf8.decode(Uint8List.sublistView(storedRequest, second + 1));
    } on FormatException {
      return NotAProposalToDecide._(id, 'not UTF-8');
    }
    return switch (ActionProposedByAgentLoop.read(body)) {
      Rejected(:final why) => NotAProposalToDecide._(id, why),
      final ActionProposedByAgentLoop proposal => ProposalToDecide._(
        id,
        trajectory,
        proposal,
      ),
    };
  }

  @override
  final EntryId id;

  final TrajectoryOnRecord trajectory;

  final ActionProposedByAgentLoop _proposal;

  /// Where in its trajectory the loop proposed it.
  PlaceInTrajectory get place => _proposal.place;

  /// What it would do to the world, as its input says in full.
  Reach get reach => _proposal.reach;

  /// The airlock's deny on this proposal when [decided], or anything the
  /// airlock does to decide it, throws. Its words are fixed, so what threw
  /// stays in the airlock's own log and never reaches the loop.
  AirlockRefusalOfUndecidedEntry refusedAsDecidingFailed() =>
      AirlockRefusalOfUndecidedEntry._(id, const DecidingFailed._());

  /// The one way to make a decision entry. Exactly one callback runs: the
  /// one for this proposal's kind, handed this proposal's reach. It returns
  /// that kind's ruling, and this builds the allow or the deny from its own
  /// copy of the action and [trajectory]'s record, so no value a callback
  /// returns or keeps can become another proposal's allow.
  ///
  /// An allow that would change what [blocked] names is a [Deny] instead:
  /// [MayHaveRunBefore] for an action that stopped partway, which needs a
  /// person, and otherwise [WaitsOn] for one still in flight. A model
  /// call's driver is [modelDriverOf] its settings' sign-in, deployment data;
  /// one no model driver serves is denied with [GrantDoesNotFit], since the
  /// rules allowed what can't be sent. A reply is drawn here, by the
  /// record's writer from this proposal's content, to the record's
  /// endpoint: a trajectory with no endpoint is refused, and one whose
  /// endpoint a driver sends to gets [GrantDoesNotFit], since no driver
  /// sends it yet.
  AirlockDecisionOnAction decided({
    required DateTime validUntil,
    required Blocked blocked,
    required ModelDriver? Function(ModelSignInName signIn) modelDriverOf,
    required ReadRuling Function(Reads reach) onRead,
    required WriteRuling Function(Writes reach) onWrite,
    required StartRuling Function(Starts reach) onStart,
    required WebRequestsRuling Function(MakesWebRequests reach) onWebRequests,
    required FetchRuling Function(FetchesFromWeb reach) onFetch,
    required ModelCallRuling Function(CallsTheModel reach) onModelCall,
    required ReplyRuling Function(RepliesToOwnConversation reach) onReply,
  }) {
    final reach = this.reach;
    final suit = trajectory.suit;
    Deny deny(DenialReason reason, List<EntryId> reliedOn) =>
        Deny._(reach, reason, reliedOn);
    final Decision ruled = switch (reach) {
      Reads(:final path, as: final readsAs) => switch (onRead(reach)) {
        Refuse(:final reason, :final reliedOn) => deny(reason, reliedOn),
        GrantRead(:final by, :final reliedOn) => switch (readsAs) {
          ReadsAs.text => AllowedRead._(
            path,
            by: by,
            driver: FileDriver(suit),
            validUntil: validUntil,
            reliedOn: reliedOn,
          ),
          ReadsAs.bytes => AllowedReadBytes._(
            path,
            by: by,
            driver: FileDriver(suit),
            validUntil: validUntil,
            reliedOn: reliedOn,
          ),
        },
      },
      Writes(:final file) => switch (onWrite(reach)) {
        Refuse(:final reason, :final reliedOn) => deny(reason, reliedOn),
        GrantWrite(:final by, :final reliedOn) => AllowedWrite._(
          file,
          by: by,
          driver: FileDriver(suit),
          validUntil: validUntil,
          reliedOn: reliedOn,
        ),
      },
      Starts(:final program, :final args) => switch (onStart(reach)) {
        Refuse(:final reason, :final reliedOn) => deny(reason, reliedOn),
        GrantStart(:final by, :final reliedOn) => AllowedStart._(
          program,
          args,
          by: by,
          driver: ProgramDriver(suit),
          validUntil: validUntil,
          reliedOn: reliedOn,
        ),
      },
      MakesWebRequests(:final requests) => switch (onWebRequests(reach)) {
        Refuse(:final reason, :final reliedOn) => deny(reason, reliedOn),
        GrantWebRequests(:final ruleFor, :final reliedOn) => switch ([
          for (final request in requests)
            switch (ruleFor(request)) {
              (:final rule, :final keeps, :final by) => (
                request: request,
                rule: rule,
                keeps: keeps,
                by: by,
              ),
            },
        ]) {
          final asked
              when !asked.every((a) => a.keeps.pairsWith(a.request.keep)) =>
            deny(const KeepRuleDoesNotFit(), reliedOn),
          final asked => switch (GrantedWebRequests._of(asked)) {
            final granted? => AllowedWebRequests._(
              granted,
              validUntil: validUntil,
              reliedOn: reliedOn,
            ),
            null => deny(const RedirectRuleDoesNotFit(), reliedOn),
          },
        },
      },
      FetchesFromWeb(:final fetch) => switch (onFetch(reach)) {
        Refuse(:final reason, :final reliedOn) => deny(reason, reliedOn),
        GrantFetch(:final keeps, :final reliedOn)
            when !keeps.pairsWith(fetch.keep) =>
          deny(const KeepRuleDoesNotFit(), reliedOn),
        GrantFetch(:final rule, :final keeps, :final by, :final reliedOn) =>
          switch (GrantedFetch._of(fetch, rule, keeps, by)) {
            final granted? => AllowedFetch._(
              granted,
              validUntil: validUntil,
              reliedOn: reliedOn,
            ),
            null => deny(const RedirectRuleDoesNotFit(), reliedOn),
          },
      },
      CallsTheModel(:final call) => switch (onModelCall(reach)) {
        Refuse(:final reason, :final reliedOn) => deny(reason, reliedOn),
        GrantModelCall(:final settings, :final entries, :final reliedOn) =>
          switch (ModelRequestAsRead.of(call, entries)) {
            final ModelRequestNotAsNamed refused => deny(refused, reliedOn),
            final ModelRequestAsRead request => switch (modelDriverOf(
              settings.settings.signIn,
            )) {
              final driver? => AllowedModelCall._(
                request,
                settings,
                driver: driver,
                validUntil: validUntil,
                reliedOn: reliedOn,
              ),
              null => deny(
                NoModelDriverForSignIn(settings.settings.signIn),
                reliedOn,
              ),
            },
          },
      },
      RepliesToOwnConversation(:final content) => switch (trajectory.reply) {
        null => deny(const RefusedByRules('no reply endpoint'), const []),
        (UnderWebAddressWithWriter() ||
                PinnedBodyWithWriter() ||
                ThroughDriverEndpoint()) &&
            final reply =>
          switch (onReply(reach)) {
            Refuse(:final reason, :final reliedOn) => deny(reason, reliedOn),
            GrantReply(:final signIn, :final by, :final reliedOn) =>
              switch (_drawReply(reply, trajectory.id, content, signIn)) {
                final granted? => AllowedReply._(
                  granted,
                  by: by,
                  validUntil: validUntil,
                  reliedOn: reliedOn,
                ),
                null => deny(switch (reply) {
                  ThroughDriverEndpoint() => const NoDriverForReplyEndpoint(),
                  UnderWebAddressWithWriter() ||
                  PinnedBodyWithWriter() => const ReplyDoesNotFitEndpoint(),
                }, reliedOn),
              },
          },
      },
    };
    return AirlockDecisionOnAction._(
      trajectory.id,
      place,
      _blockedOrAsRuled(ruled, blocked, deny),
      proposed: id,
    );
  }
}

/// [content] drawn by [reply]'s writer, granted to go to its endpoint as
/// [signIn]; null when the writer throws, the endpoint's `of` refuses what
/// was drawn, or a driver sends to it, which none does yet.
GrantedReply? _drawReply(
  ReplyEndpointWithWriter reply,
  TrajectoryId trajectory,
  ReplyContent content,
  SignIn signIn,
) => switch (reply) {
  UnderWebAddressWithWriter(:final to, :final writer) => switch (_drawnOrNull(
    () => (writer.draw(to, trajectory, content), writer.readingRule),
  )) {
    (final drawn, final rule)? => GrantedReplyUnderWebAddress.of(
      to,
      asSignIn: signIn,
      drawn: drawn,
      readingRule: rule,
    ),
    null => null,
  },
  PinnedBodyWithWriter(:final to, :final writer) => switch (_drawnOrNull(
    () => (writer.draw(to, trajectory, content), writer.readingRule),
  )) {
    (final pieces, final rule)? => GrantedReplyWithPinnedBody.of(
      to,
      asSignIn: signIn,
      pieces: pieces,
      readingRule: rule,
    ),
    null => null,
  },
  ThroughDriverEndpoint() => null,
};

/// What a module's reply writer [draw]s, or null when it throws anything,
/// so the proposal is recorded as denied instead of the exception leaving
/// `decided` before any decision is recorded, to throw again on every
/// restart. Errors are caught too: a writer's bug, such as a [RangeError]
/// while cutting text to a service's limit, is the likeliest throw.
T? _drawnOrNull<T extends Object>(T Function() draw) {
  try {
    return draw();
  } on Object {
    return null;
  }
}

/// [ruled], or, when it allows a change [blocked] names, a [Deny]: a
/// partial run first, since it needs a person, then an allow in flight.
Decision _blockedOrAsRuled(
  Decision ruled,
  Blocked blocked,
  Deny Function(DenialReason reason, List<EntryId> reliedOn) deny,
) {
  if (ruled is Deny) return ruled;
  final changes = changesOf(ruled);
  // The entry's own target, so the deny describes the earlier action.
  WhatAnActionChanges? met(BlockingEntry entry) {
    for (final change in changes) {
      for (final target in entry.targets) {
        if (target.blocks(change)) return target;
      }
    }
    return null;
  }

  for (final entry in blocked) {
    if (entry case StoppedPartwayAt(:final outcome)) {
      if (met(entry) case final target?) {
        return deny(
          MayHaveRunBefore(target, previous: outcome),
          ruled.reliedOn,
        );
      }
    }
  }
  for (final entry in blocked) {
    if (entry case InFlight(:final allow)) {
      if (met(entry) case final target?) {
        return deny(WaitsOn(target, allow: allow), ruled.reliedOn);
      }
    }
  }
  return ruled;
}

/// The entries that block a change on a trajectory now, which the airlock
/// builds from the trajectory's chain and its own decisions: one element
/// per entry, so two on one target are two, and clearing one leaves the
/// other.
typedef Blocked = Set<BlockingEntry>;

/// An entry that blocks changing its [targets] on its trajectory.
sealed class BlockingEntry {
  const BlockingEntry();

  /// What it blocks.
  Set<WhatAnActionChanges> get targets;
}

/// The outcome written as [outcome] stopped partway, or a taken allow passed
/// its deadline with no outcome, and no person has cleared it since: it may
/// have changed [targets] already. A person's clear names [outcome].
final class StoppedPartwayAt extends BlockingEntry {
  StoppedPartwayAt(this.outcome, Set<WhatAnActionChanges> targets)
    : targets = Set.unmodifiable(targets);

  final EntryId outcome;

  @override
  final Set<WhatAnActionChanges> targets;

  @override
  bool operator ==(Object other) =>
      other is StoppedPartwayAt && other.outcome == outcome;

  @override
  int get hashCode => Object.hash(StoppedPartwayAt, outcome);
}

/// The allow written as [allow] has no outcome yet, untaken and unexpired
/// or taken within its deadline. It ends at its outcome, at the record that
/// ends it as expired, or by becoming a [StoppedPartwayAt]; no person
/// clears it.
final class InFlight extends BlockingEntry {
  InFlight(this.allow, Set<WhatAnActionChanges> targets)
    : targets = Set.unmodifiable(targets);

  final EntryId allow;

  @override
  final Set<WhatAnActionChanges> targets;

  @override
  bool operator ==(Object other) => other is InFlight && other.allow == allow;

  @override
  int get hashCode => Object.hash(InFlight, allow);
}

/// A read's ruling: [GrantRead] or [Refuse].
sealed class ReadRuling {
  List<EntryId> get reliedOn;
}

/// A write's ruling: [GrantWrite] or [Refuse].
sealed class WriteRuling {
  List<EntryId> get reliedOn;
}

/// A start's ruling: [GrantStart] or [Refuse].
sealed class StartRuling {
  List<EntryId> get reliedOn;
}

/// Web requests' ruling: [GrantWebRequests] or [Refuse].
sealed class WebRequestsRuling {
  List<EntryId> get reliedOn;
}

/// A fetch's ruling: [GrantFetch] or [Refuse].
sealed class FetchRuling {
  List<EntryId> get reliedOn;
}

/// A model call's ruling: [GrantModelCall] or [Refuse].
sealed class ModelCallRuling {
  List<EntryId> get reliedOn;
}

/// A reply's ruling: [GrantReply] or [Refuse].
sealed class ReplyRuling {
  List<EntryId> get reliedOn;
}

/// A reply allowed by the row [by], to go as [signIn], the sign-in that row
/// lets a reply to the trajectory's endpoint go as.
final class GrantReply implements ReplyRuling {
  const GrantReply({
    required this.signIn,
    required this.by,
    this.reliedOn = const [],
  });

  final SignIn signIn;
  final AllowedByRow by;

  @override
  final List<EntryId> reliedOn;
}

/// Refused, because of [reason], having read [reliedOn]: a ruling of every
/// kind.
final class Refuse
    implements
        ReadRuling,
        WriteRuling,
        StartRuling,
        WebRequestsRuling,
        FetchRuling,
        ModelCallRuling,
        ReplyRuling {
  const Refuse(this.reason, {this.reliedOn = const []});

  final DenialReason reason;

  @override
  final List<EntryId> reliedOn;
}

/// A read allowed by [by]; null when no rule governs it.
final class GrantRead implements ReadRuling {
  const GrantRead({required this.by, this.reliedOn = const []});

  final AllowedByRowOrPerson? by;

  @override
  final List<EntryId> reliedOn;
}

/// A write allowed by [by]; null when no rule governs it.
final class GrantWrite implements WriteRuling {
  const GrantWrite({required this.by, this.reliedOn = const []});

  final AllowedByRowOrPerson? by;

  @override
  final List<EntryId> reliedOn;
}

/// A start allowed by [by].
final class GrantStart implements StartRuling {
  const GrantStart({required this.by, this.reliedOn = const []});

  final AllowedStartBy by;

  @override
  final List<EntryId> reliedOn;
}

/// Web requests allowed, each request given its redirect rule, what of its
/// response body it keeps, and the row or person that granted them, by
/// [ruleFor].
final class GrantWebRequests implements WebRequestsRuling {
  const GrantWebRequests({required this.ruleFor, this.reliedOn = const []});

  final ({RedirectRule rule, ResponseBodyRule keeps, AllowedByRowOrPerson by})
  Function(ProposedRequest request)
  ruleFor;

  @override
  final List<EntryId> reliedOn;
}

/// A fetch allowed by [by], following [rule] and keeping what [keeps] lets
/// through of its body.
final class GrantFetch implements FetchRuling {
  const GrantFetch({
    required this.rule,
    required this.keeps,
    required this.by,
    this.reliedOn = const [],
  });

  final RedirectRule rule;
  final ResponseBodyRule keeps;
  final AllowedByRowOrPerson by;

  @override
  final List<EntryId> reliedOn;
}

/// A model call allowed to go out as [settings], which say what let it
/// through, with [entries], what the airlock read for it. Deciding checks
/// them against the call with [ModelRequestAsRead.of]; a call whose
/// entries are not as named is denied with the [ModelRequestNotAsNamed]
/// it gives.
final class GrantModelCall implements ModelCallRuling {
  GrantModelCall(
    this.settings, {
    required Iterable<Uint8List> entries,
    this.reliedOn = const [],
  }) : entries = List.unmodifiable(entries);

  final CallSettingsGranted settings;

  /// The request entry and its pieces, each as the logbook stores it, read
  /// from the call's own trajectory. Others are ignored.
  final List<Uint8List> entries;

  @override
  final List<EntryId> reliedOn;
}
