part of 'action.dart';

/// What the airlock decided about one action: an [Allow] of the case for its
/// program, or a [Deny]. Made only by [ProposalToDecide.decided], from the
/// proposal it answers, or read back from its logbook entry.
sealed class Decision {
  const Decision();

  /// The logbook entries the airlock read to decide, beyond the rules: what
  /// held for the trajectory at that moment, such as the lease of the bot it
  /// may post as. Empty when the rules alone decided.
  List<EntryId> get reliedOn;
}

/// No driver carries out [reach], because of [reason]; its continuation is
/// handed [NothingRan] with [why].
final class Deny extends Decision {
  Deny._(this.reach, this.reason, List<EntryId> reliedOn)
    : reliedOn = List.unmodifiable(reliedOn);

  /// What the proposal would have done, through the proposal's own codecs.
  final Reach reach;

  final DenialReason reason;

  @override
  final List<EntryId> reliedOn;

  /// Why, in words, for the model.
  String get why => reason.why;

  /// Whom it was denied by.
  DecidedBy get by => reason.by;
}

/// A driver may carry the action out: one case per kind of program, each
/// holding exactly what runs, built from the proposal it answers. [O] is
/// what its program gives back.
///
/// Every allow is addressed to one [driver] until [validUntil]: the logbook
/// lets only that driver take it, and only before then. Each case fixes
/// which kind of driver, so an allow can't be addressed to a driver of
/// another kind.
sealed class Allow<O extends Object> extends Decision {
  Allow._(DateTime validUntil, List<EntryId> reliedOn)
    : validUntil = DateTime.fromMillisecondsSinceEpoch(
        validUntil.millisecondsSinceEpoch,
        isUtc: true,
      ),
      reliedOn = List.unmodifiable(reliedOn);

  /// The driver that may take this allow.
  Driver get driver;

  /// The last instant, by the logbook's clock, a take is accepted, in UTC
  /// to the millisecond, as the head writes it.
  final DateTime validUntil;

  @override
  final List<EntryId> reliedOn;

  /// The entries [driver] may read under this allow, in order: none but
  /// for a model call.
  Set<EntryId> get reads => const {};

  /// The head the logbook reads from the decision entry.
  AllowHead get addressedTo => AllowHead(
    driver.name,
    validUntil,
    reads: {for (final id in reads) ObjectId.parse(id.hex)!}, // same digest
  );

  /// This allow sent through [by]'s method for its program; null when this
  /// machine can't run it. Who may call it, and how often, is the taker's:
  /// one accepted take, one call.
  Future<Outcome<O>>? carryOut(CarriesOutEachProgram by);

  /// [outcome] as the outcome entry holds it, by this case's program's
  /// codec. Through an `Allow<Object>`, passing another allow's outcome
  /// compiles and fails at run time with a TypeError, since Dart checks a
  /// covariant parameter on call.
  Object? outcomeToJson(Outcome<O> outcome);
}

/// A read of [path] as text.
final class AllowedRead extends Allow<ReadResult> {
  AllowedRead._(
    this.path, {
    required this.by,
    required this.driver,
    required DateTime validUntil,
    required List<EntryId> reliedOn,
  }) : super._(validUntil, reliedOn);

  final RelativePath path;

  /// The row or the person that allowed it; null when no rule governs it
  /// and the file driver's root alone bounds it.
  final AllowedByRowOrPerson? by;

  @override
  final FileDriver driver;

  @override
  Future<Outcome<ReadResult>>? carryOut(CarriesOutEachProgram by) =>
      by.readFile(path);

  @override
  Object? outcomeToJson(Outcome<ReadResult> outcome) =>
      Program.read.outcomeToJson(outcome);
}

/// A read of [path]'s exact bytes.
final class AllowedReadBytes extends Allow<BytesReadResult> {
  AllowedReadBytes._(
    this.path, {
    required this.by,
    required this.driver,
    required DateTime validUntil,
    required List<EntryId> reliedOn,
  }) : super._(validUntil, reliedOn);

  final RelativePath path;

  /// As [AllowedRead.by].
  final AllowedByRowOrPerson? by;

  @override
  final FileDriver driver;

  @override
  Future<Outcome<BytesReadResult>>? carryOut(CarriesOutEachProgram by) =>
      by.readFileBytes(path);

  @override
  Object? outcomeToJson(Outcome<BytesReadResult> outcome) =>
      Program.readBytes.outcomeToJson(outcome);
}

/// A write of [file].
final class AllowedWrite extends Allow<Wrote> {
  AllowedWrite._(
    this.file, {
    required this.by,
    required this.driver,
    required DateTime validUntil,
    required List<EntryId> reliedOn,
  }) : super._(validUntil, reliedOn);

  final FileText file;

  /// As [AllowedRead.by].
  final AllowedByRowOrPerson? by;

  @override
  final FileDriver driver;

  @override
  Future<Outcome<Wrote>>? carryOut(CarriesOutEachProgram by) =>
      by.writeFile(file);

  @override
  Object? outcomeToJson(Outcome<Wrote> outcome) =>
      Program.write.outcomeToJson(outcome);
}

/// A start of [program] on [args].
final class AllowedStart extends Allow<ExecResult> {
  AllowedStart._(
    this.program,
    this.args, {
    required this.by,
    required this.driver,
    required DateTime validUntil,
    required List<EntryId> reliedOn,
  }) : super._(validUntil, reliedOn);

  final ProgramName program;
  final Args args;
  final AllowedStartBy by;

  @override
  final ProgramDriver driver;

  @override
  Future<Outcome<ExecResult>>? carryOut(CarriesOutEachProgram by) =>
      by.runExecutable(program, args);

  @override
  Object? outcomeToJson(Outcome<ExecResult> outcome) =>
      Executable(program).outcomeToJson(outcome);
}

/// Web requests, exactly [granted]'s, in order, each bound to its own
/// redirect rule and written with the row or person that granted it.
final class AllowedWebRequests extends Allow<List<WebResponse>> {
  AllowedWebRequests._(
    this.granted, {
    required DateTime validUntil,
    required List<EntryId> reliedOn,
  }) : super._(validUntil, reliedOn);

  final GrantedWebRequests granted;

  @override
  WebDriver get driver => WebDriver.web;

  @override
  Future<Outcome<List<WebResponse>>>? carryOut(CarriesOutEachProgram by) =>
      by.makeWebRequests([for (final r in granted.requests) r.request]);

  @override
  Object? outcomeToJson(Outcome<List<WebResponse>> outcome) =>
      Program.makeWebRequests.outcomeToJson(outcome);
}

/// A fetch: [granted]'s one GET, bound to its redirect rule.
final class AllowedFetch extends Allow<WebResponse> {
  AllowedFetch._(
    this.granted, {
    required DateTime validUntil,
    required List<EntryId> reliedOn,
  }) : super._(validUntil, reliedOn);

  final GrantedFetch granted;

  @override
  WebDriver get driver => WebDriver.web;

  @override
  Future<Outcome<WebResponse>>? carryOut(CarriesOutEachProgram by) =>
      by.fetchFromWeb(granted.request);

  @override
  Object? outcomeToJson(Outcome<WebResponse> outcome) =>
      Program.fetch.outcomeToJson(outcome);
}

/// The model call [call], going out as [granted].
final class AllowedModelCall extends Allow<ModelReply> {
  AllowedModelCall._(
    this.request,
    this.granted, {
    required this.driver,
    required DateTime validUntil,
    required List<EntryId> reliedOn,
  }) : super._(validUntil, reliedOn);

  /// The call, with the pieces its request was checked to name.
  final ModelRequestAsRead request;
  final CallSettingsGranted granted;

  ModelRequestEntryId get call => request.call;

  /// The request entry, then its pieces: all the driver reads to send it.
  @override
  Set<EntryId> get reads => request.reads;

  /// The model driver [granted]'s sign-in maps to.
  @override
  final ModelDriver driver;

  /// What let it through, read from [granted], so the two can't disagree.
  AllowedBy get by => granted.allowedBy;

  @override
  Future<Outcome<ModelReply>>? carryOut(CarriesOutEachProgram by) =>
      by.askTheModel(call, granted);

  @override
  Object? outcomeToJson(Outcome<ModelReply> outcome) =>
      Program.askTheModel.outcomeToJson(outcome);
}

/// A reply to the trajectory's own conversation: exactly what [granted]
/// holds, drawn from this proposal's content by the endpoint's writer when
/// it was decided, posted to the endpoint the docking station recorded, as
/// the sign-in the ruling granted. Sent by the web driver, as web requests,
/// so only a reply under a web address or with a pinned body is ever
/// allowed: no driver sends a reply through a driver yet.
final class AllowedReply extends Allow<List<PostedMessage>> {
  AllowedReply._(
    this.granted, {
    required this.by,
    required DateTime validUntil,
    required List<EntryId> reliedOn,
  }) : super._(validUntil, reliedOn);

  final GrantedReply granted;

  /// The row that let it through.
  final AllowedByRow by;

  @override
  WebDriver get driver => WebDriver.web;

  @override
  Future<Outcome<List<PostedMessage>>>? carryOut(CarriesOutEachProgram by) =>
      by.replyToOwnConversation(granted);

  @override
  Object? outcomeToJson(Outcome<List<PostedMessage>> outcome) =>
      Program.replyToOwnConversation.outcomeToJson(outcome);
}

/// A [MakesWebRequests]' requests, each bound to its own redirect rule,
/// with the row or person that granted that rule: never empty, never a GET.
final class GrantedWebRequests {
  GrantedWebRequests._(
    List<({GrantedRequest request, AllowedByRowOrPerson by})> requests,
  ) : requests = List.unmodifiable(requests);

  /// [asked], each request bound to its rule; null when they aren't
  /// [ChangingRequests] or [GrantedRequest.under] refuses one. The one way
  /// a grant is made, from a ruling or from the logbook.
  static GrantedWebRequests? _of(
    List<
      ({
        ProposedRequest request,
        RedirectRule rule,
        ResponseBodyRule keeps,
        AllowedByRowOrPerson by,
      })
    >
    asked,
  ) {
    if (ChangingRequests.of([for (final a in asked) a.request]) == null) {
      return null;
    }
    final granted = <({GrantedRequest request, AllowedByRowOrPerson by})>[];
    for (final a in asked) {
      final bound = GrantedRequest.under(a.request, a.rule, keeps: a.keeps);
      if (bound == null) return null;
      granted.add((request: bound, by: a.by));
    }
    return GrantedWebRequests._(granted);
  }

  /// Each request this lets out, in order, with what granted its rule.
  final List<({GrantedRequest request, AllowedByRowOrPerson by})> requests;
}

/// A [FetchesFromWeb]' GET, bound to its redirect rule, with the row or
/// person that granted it.
final class GrantedFetch {
  const GrantedFetch._(this.fetch, this.request, this.by);

  /// [fetch]'s GET bound to [rule]; null when [GrantedRequest.under]
  /// refuses. The one way a grant is made, from a ruling or from the
  /// logbook.
  static GrantedFetch? _of(
    WebFetch fetch,
    RedirectRule rule,
    ResponseBodyRule keeps,
    AllowedByRowOrPerson by,
  ) => switch (GrantedRequest.under(fetch.asRequest, rule, keeps: keeps)) {
    final bound? => GrantedFetch._(fetch, bound, by),
    null => null,
  };

  /// The fetch as asked: where, as whom, and what of the body to keep.
  final WebFetch fetch;

  /// What is sent.
  final GrantedRequest request;

  final AllowedByRowOrPerson by;
}

/// What [decision] changes outside the station: for an allow, what it
/// sends to or runs, every origin its redirect rules can reach included;
/// for a deny, what its reach would have changed. A reply changes nothing
/// to block on, since a reply is never sealed.
Set<WhatAnActionChanges> changesOf(Decision decision) => switch (decision) {
  Deny(:final reach) => WhatAnActionChanges.of(reach),
  AllowedRead() ||
  AllowedReadBytes() ||
  AllowedModelCall() ||
  AllowedReply() => const {},
  AllowedWrite(:final file) => {ChangesFileAt(file.path)},
  AllowedStart(:final program) => {
    ChangesThroughProgram(program),
    const ChangesAnything(),
  },
  AllowedWebRequests(:final granted) => {
    for (final r in granted.requests) ..._changesOfRequest(r.request),
  },
  AllowedFetch(:final granted) => _changesOfRequest(granted.request),
};

/// [granted]'s origin, and every origin its redirect rule lets it reach.
Set<WhatAnActionChanges> _changesOfRequest(GrantedRequest granted) => {
  ChangesAtOrigin(granted.proposed.origin),
  ...switch (granted.redirects) {
    FollowsNoRedirect() => const <WhatAnActionChanges>{},
    RedirectsStayUnder(:final under) => {ChangesAtOrigin(under.origin)},
    RedirectsTo(:final sites) => {
      for (final s in sites) ChangesAtOrigin(s.origin),
    },
    RedirectsToAnyPublicSite() => {const ChangesAtAnyOrigin()},
  },
};
