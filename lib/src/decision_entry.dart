part of 'action.dart';

/// What the airlock decided about the proposal written as [proposed], on
/// the trajectory named [trajectoryId], at [place] in a step, before any
/// driver is reached. A driver carries out exactly what it says: it is the
/// dispatch source. With no outcome written after it, the logbook shows
/// the action was cut short.
///
/// Made only by [ProposalToDecide.decided], or read back by
/// [readFromHistory] or [readForDriver].
final class AirlockDecisionOnAction {
  const AirlockDecisionOnAction._(
    this.trajectoryId,
    this.place,
    this.decision, {
    required this.proposed,
  });

  /// The kind of the logbook entry the airlock keeps it as.
  static const kind = 'airlock-decision-on-action';

  final TrajectoryId trajectoryId;
  final PlaceInTrajectory place;
  final Decision decision;

  /// The [ActionProposedByAgentLoop] logbook entry that asked for the
  /// action.
  final EntryId proposed;

  /// This decision as the body of its logbook entry:
  ///
  /// - the [DecisionBody] the logbook reads: [proposed] as the parent line,
  ///   then, for an [Allow], its driver and valid-until lines, written only by
  ///   is_logbook_format. The head alone says allow or deny;
  /// - one line of JSON: the trajectory, the place, and the decision. An
  ///   allow is one object whose one key names its case, holding exactly
  ///   what runs; a deny holds its reach as the program and input that make
  ///   it, and why.
  Uint8List toEntryBody() => DecisionBody(
    ObjectId.parse(proposed.hex)!, // same digest
    switch (decision) {
      final Allow<Object?> allow => allow.addressedTo,
      Deny() => DenyHead.deny,
    },
    _jsonLine(
      JsonObject.of({
        'trajectory': trajectoryId.hex,
        'place': place.toJson(),
        'decision': _decisionToJson(decision),
      }),
    ),
  ).encode();

  /// [body] read back whole, as the airlock reads its own history: every
  /// decision, allow or deny, to any driver. Not for a driver, which reads
  /// with [readForDriver]. Throws a [FormatException] naming the part, and
  /// on an [AirlockRefusalOfUndecidedEntry], which is kept under the same
  /// [kind] and read with its own
  /// [AirlockRefusalOfUndecidedEntry.readFromHistory].
  static AirlockDecisionOnAction readFromHistory(
    Uint8List body, [
    String field = 'decided',
  ]) => _read(body, field);

  /// [body] read by a process serving [driver], its own configuration:
  /// [ForThisDriver] with the allow when it is addressed to [driver], and
  /// [NotForThisDriver] for a deny, an [AirlockRefusalOfUndecidedEntry] or
  /// an allow addressed to another driver, which the driver skips. Throws a
  /// [FormatException] naming the part only when [body] is malformed.
  static ReadForDriver readForDriver(
    Uint8List body,
    Driver driver, [
    String field = 'decided',
  ]) {
    if (_readRefusal(body, field) != null) return const NotForThisDriver._();
    final entry = _read(body, field);
    return switch (entry.decision) {
      final Allow<Object?> allow when allow.driver == driver => ForThisDriver._(
        entry,
        allow,
      ),
      Allow<Object?>() || Deny() => const NotForThisDriver._(),
    };
  }

  /// [body] read back as [toEntryBody] wrote it. The head is read only by
  /// is_logbook_format's [DecisionBody.parse]; after it comes exactly one
  /// line of JSON, each part checked as its type checks it, through the
  /// same validators the decision was built with.
  static AirlockDecisionOnAction _read(Uint8List body, String field) {
    final parsed =
        DecisionBody.parse(body) ??
        (throw FormatException('$field: not a decision entry body'));
    final json = _oneJsonLine(parsed.rest, field);
    return _at(field, () {
      _exactly(field, json, const {'trajectory', 'place', 'decision'});
      final decision = _decisionFromJson(
        json.raw('decision'),
        parsed.head,
        '$field.decision',
      );
      return AirlockDecisionOnAction._(
        TrajectoryId.parse(json.string('trajectory')) ??
            (throw FormatException('$field.trajectory: not a trajectory')),
        PlaceInTrajectory.parse(json.raw('place')) ??
            (throw FormatException('$field.place: not a place')),
        decision,
        proposed: EntryId.parse(parsed.proposal.hex)!, // same digest
      );
    });
  }

  /// One line for a log: allow or deny, the case and where it goes, never a
  /// write's content or a request's body in full.
  String describe() => switch (decision) {
    AllowedRead(:final path, :final driver) => 'allow read $path to $driver',
    AllowedReadBytes(:final path, :final driver) =>
      'allow read bytes $path to $driver',
    AllowedWrite(:final file, :final driver) =>
      'allow write ${file.path} (${file.text.length} characters) to $driver',
    AllowedStart(:final program, :final driver) =>
      'allow start ${program.value} to $driver',
    AllowedWebRequests(:final granted, :final driver) =>
      'allow ${granted.requests.length} web request(s) to '
          '${{for (final r in granted.requests) r.request.proposed.origin.value}.join(', ')} '
          'through $driver',
    AllowedFetch(:final granted, :final driver) =>
      'allow fetch from ${granted.fetch.origin.value} through $driver',
    AllowedModelCall(:final call, :final driver) =>
      'allow model call ${call.request.hex} through $driver',
    AllowedReply(:final granted, :final driver) =>
      'allow reply as ${granted.asSignIn.name} through $driver',
    Deny(:final reach, :final why) => 'deny ${_reachName(reach)}: $why',
  };
}

/// What a driver's read of a decision entry came to: [ForThisDriver] or
/// [NotForThisDriver].
sealed class ReadForDriver {
  const ReadForDriver();
}

/// An allow addressed to the reading driver: [allow] is [entry]'s
/// decision.
final class ForThisDriver extends ReadForDriver {
  const ForThisDriver._(this.entry, this.allow);

  final AirlockDecisionOnAction entry;
  final Allow<Object?> allow;
}

/// A deny, a refusal, or an allow addressed to another driver: nothing for
/// this driver.
final class NotForThisDriver extends ReadForDriver {
  const NotForThisDriver._();
}

/// [body] read as an [AirlockRefusalOfUndecidedEntry]; null when its JSON
/// line does not hold `undecided`, so it is read as an
/// [AirlockDecisionOnAction]. Throws a [FormatException] naming the part
/// when it holds `undecided` but is not a refusal.
AirlockRefusalOfUndecidedEntry? _readRefusal(Uint8List body, String field) {
  final parsed =
      DecisionBody.parse(body) ??
      (throw FormatException('$field: not a decision entry body'));
  final json = _oneJsonLine(parsed.rest, field);
  if (!json.has('undecided')) return null;
  return _at(field, () {
    _exactly(field, json, const {'undecided'});
    if (parsed.head is! DenyHead) {
      throw FormatException('$field: a refusal under an allow head');
    }
    return AirlockRefusalOfUndecidedEntry._(
      EntryId.parse(parsed.proposal.hex)!, // same digest
      _whyNotDecidedFromJson(json.raw('undecided'), '$field.undecided'),
    );
  });
}

/// The airlock's deny on the logbook entry [entry], which it did not decide
/// by the rules, because [why]. It is kept as an
/// [AirlockDecisionOnAction.kind] logbook entry: a deny dispatches nothing,
/// so the logbook accepts it on any entry, on a chain or none, and the
/// outcome answering [entry], [outcomeToJson], extends it, so the loop
/// that wrote [entry] is answered.
///
/// Made only from what the airlock read: [NotAProposalToDecide.refused],
/// [ProposalToDecide.refusedAsDecidingFailed], or
/// [onTrajectoryNeverDecided] from the stored bytes, so [entry] is always
/// the id of an entry the airlock holds.
final class AirlockRefusalOfUndecidedEntry {
  const AirlockRefusalOfUndecidedEntry._(this.entry, this.why);

  /// [storedRequest], the bytes the logbook stored for an entry on a
  /// trajectory the airlock will never decide, refused because [because].
  /// Its id is [ObjectId.of] those bytes, as [ProposalToDecide.read] names
  /// it; never passed in.
  static AirlockRefusalOfUndecidedEntry onTrajectoryNeverDecided(
    Uint8List storedRequest,
    TrajectoryNeverDecided because,
  ) => AirlockRefusalOfUndecidedEntry._(
    EntryId.parse(ObjectId.of(storedRequest).hex)!, // same digest
    OnTrajectoryNeverDecided._(because),
  );

  /// [body] read back as [toEntryBody] wrote it, as the airlock reads its
  /// own history. Throws a [FormatException] naming the part when it is
  /// not a refusal.
  static AirlockRefusalOfUndecidedEntry readFromHistory(
    Uint8List body, [
    String field = 'decided',
  ]) =>
      _readRefusal(body, field) ??
      (throw FormatException('$field: not a refusal'));

  /// The logbook entry refused.
  final EntryId entry;

  final WhyNotDecided why;

  /// The deny head, [entry] as its parent line, then one line of JSON
  /// holding only `undecided`: [why].
  Uint8List toEntryBody() => DecisionBody(
    ObjectId.parse(entry.hex)!, // same digest
    DenyHead.deny,
    _jsonLine(JsonObject.of({'undecided': _whyNotDecidedToJson(why)})),
  ).encode();

  /// The body of the [outcomeOfProposedActionKind] entry that extends this
  /// refusal: [entry] answered with [NothingRan] and [why]'s words.
  Object? outcomeToJson() => outcomeOfProposedActionToJson(
    entry,
    NothingRan(why.why).toJson((_) => null),
  );

  /// One line for a log.
  String describe() => 'deny ${entry.hex} undecided: ${why.why}';

  @override
  bool operator ==(Object other) =>
      other is AirlockRefusalOfUndecidedEntry &&
      other.entry == entry &&
      other.why == why;

  @override
  int get hashCode => Object.hash(entry, why);
}

/// Why the airlock refused an entry without deciding it.
sealed class WhyNotDecided {
  const WhyNotDecided();

  /// Why, in words, for the model.
  String get why;
}

/// The entry did not read as a proposal, because [why].
final class NotAProposal extends WhyNotDecided {
  const NotAProposal._(this.why);

  @override
  final String why;

  @override
  bool operator ==(Object other) => other is NotAProposal && other.why == why;

  @override
  int get hashCode => why.hashCode;
}

/// The proposal read, but deciding it failed. The words are fixed: what
/// failed may quote model-written text, so it goes only to the airlock's
/// own log.
final class DecidingFailed extends WhyNotDecided {
  const DecidingFailed._();

  @override
  String get why => 'the airlock failed while deciding it';
}

/// The entry is on a trajectory the airlock will never decide, because
/// [because].
final class OnTrajectoryNeverDecided extends WhyNotDecided {
  const OnTrajectoryNeverDecided._(this.because);

  final TrajectoryNeverDecided because;

  @override
  String get why => because.why;

  @override
  bool operator ==(Object other) =>
      other is OnTrajectoryNeverDecided && other.because == because;

  @override
  int get hashCode => because.hashCode;
}

/// Why a trajectory will never have rules and a suit to decide by.
enum TrajectoryNeverDecided {
  /// The entry that admitted it could not be read.
  admissionUnreadable("its trajectory's admission could not be read"),

  /// It closed before it had rules and a suit.
  closedBeforeRulesAndSuit(
    'its trajectory closed before it had rules and a suit',
  );

  const TrajectoryNeverDecided(this.why);

  /// Why, in words, for the model.
  final String why;
}

/// The wire names of [WhyNotDecided]'s cases, the same as 0.39.0 writes.
enum _NotDecidedCase {
  notAProposal,
  decidingFailed,
  admissionUnreadable,
  closedBeforeRulesAndSuit,
}

Object? _whyNotDecidedToJson(WhyNotDecided why) => switch (why) {
  NotAProposal(:final why) => {
    _NotDecidedCase.notAProposal.name: {'why': why},
  },
  DecidingFailed() => _NotDecidedCase.decidingFailed.name,
  OnTrajectoryNeverDecided(
    because: TrajectoryNeverDecided.admissionUnreadable,
  ) =>
    _NotDecidedCase.admissionUnreadable.name,
  OnTrajectoryNeverDecided(
    because: TrajectoryNeverDecided.closedBeforeRulesAndSuit,
  ) =>
    _NotDecidedCase.closedBeforeRulesAndSuit.name,
};

/// [raw] read back as [_whyNotDecidedToJson] wrote it. A refusal names
/// where the bad value was, never the value.
WhyNotDecided _whyNotDecidedFromJson(Object? raw, String field) {
  final byName = _NotDecidedCase.values.asNameMap();
  if (raw is String) {
    return switch (byName[raw]) {
      _NotDecidedCase.decidingFailed => const DecidingFailed._(),
      _NotDecidedCase.admissionUnreadable => const OnTrajectoryNeverDecided._(
        TrajectoryNeverDecided.admissionUnreadable,
      ),
      _NotDecidedCase.closedBeforeRulesAndSuit =>
        const OnTrajectoryNeverDecided._(
          TrajectoryNeverDecided.closedBeforeRulesAndSuit,
        ),
      _NotDecidedCase.notAProposal ||
      null => throw FormatException('$field: not a case'),
    };
  }
  final object = _object(field, raw);
  if (object.keys.length != 1) throw FormatException('$field: not one case');
  return switch (byName[object.keys.single]) {
    _NotDecidedCase.notAProposal => _at('$field.notAProposal', () {
      final at = '$field.notAProposal';
      final json = _object(at, object.raw('notAProposal'));
      _exactly(at, json, const {'why'});
      return NotAProposal._(json.string('why'));
    }),
    null => throw FormatException('$field: not a case'),
    final _NotDecidedCase bare &&
        (_NotDecidedCase.decidingFailed ||
            _NotDecidedCase.admissionUnreadable ||
            _NotDecidedCase.closedBeforeRulesAndSuit) =>
      throw FormatException(
        '$field.${bare.name}: carries no value, so is a bare word',
      ),
  };
}

/// [reach]'s program, by name, for [AirlockDecisionOnAction.describe].
String _reachName(Reach reach) => switch (reach) {
  Reads(:final path, as: ReadsAs.text) => 'read $path',
  Reads(:final path, as: ReadsAs.bytes) => 'read bytes $path',
  Writes(:final file) => 'write ${file.path}',
  Starts(:final program) => 'start ${program.value}',
  MakesWebRequests(:final requests) =>
    'web request(s) to '
        '${{for (final r in requests) r.origin.value}.join(', ')}',
  FetchesFromWeb(:final origin) => 'fetch from ${origin.value}',
  CallsTheModel() => 'model call',
  RepliesToOwnConversation() => 'reply',
};

/// [reach] as the program and input that make it.
Object? _reachToJson(Reach reach) {
  Map<String, Object?> as<I>(Program<I, Object?> program, I input) => {
    ...program._wire.program,
    'input': program._wire.inputToJson(input),
  };
  return switch (reach) {
    Reads(:final path, as: ReadsAs.text) => as(Program.read, path),
    Reads(:final path, as: ReadsAs.bytes) => as(Program.readBytes, path),
    Writes(:final file) => as(Program.write, file),
    Starts(:final program, :final args) => as(Executable(program), args),
    MakesWebRequests(:final changingRequests) => as(
      Program.makeWebRequests,
      changingRequests,
    ),
    FetchesFromWeb(:final fetch) => as(Program.fetch, fetch),
    CallsTheModel(:final call) => as(Program.askTheModel, call),
    RepliesToOwnConversation(:final content) => as(
      Program.replyToOwnConversation,
      content,
    ),
  };
}

/// [json] read back as the reach [_reachToJson] wrote. Throws a
/// [FormatException] naming the part, from [field].
Reach _reachFromJson(JsonObject json, String field) {
  _exactly(field, json, const {'program', 'executable', 'input'});
  final name = json.string('program');
  final program =
      _parseProgram(name, json.raw('executable')) ??
      (throw FormatException('$field.program: not a program: $name'));
  return program._work(json.raw('input'), '$field.input').reach;
}

/// [decision] as its entry's JSON line holds it, beside the head that says
/// allow or deny.
Object? _decisionToJson(Decision decision) {
  Map<String, Object?> reliedOn() => {
    if (decision.reliedOn.isNotEmpty)
      'reliedOn': [for (final e in decision.reliedOn) e.hex],
  };
  Map<String, Object?> by(AllowedBy? by) => {
    if (by != null) 'by': _allowedByToJson(by),
  };
  return switch (decision) {
    Deny(:final reach, :final reason) => {
      'reach': _reachToJson(reach),
      'why': _denialToJson(reason),
      ...reliedOn(),
    },
    AllowedRead(:final path, by: final allowedBy) => {
      'read': {'path': path.toJson(), ...by(allowedBy), ...reliedOn()},
    },
    AllowedReadBytes(:final path, by: final allowedBy) => {
      'readBytes': {'path': path.toJson(), ...by(allowedBy), ...reliedOn()},
    },
    AllowedWrite(:final file, by: final allowedBy) => {
      'write': {'file': file.toJson(), ...by(allowedBy), ...reliedOn()},
    },
    AllowedStart(:final program, :final args, by: final allowedBy) => {
      'start': {
        'program': program.value,
        'args': args.toJson(),
        ...by(allowedBy),
        ...reliedOn(),
      },
    },
    AllowedWebRequests(:final granted) => {
      'makeWebRequests': {
        'requests': [
          for (final r in granted.requests)
            {
              'request': encodeProposedRequest(r.request.proposed),
              'redirects': encodeRedirectRule(r.request.redirects),
              ...by(r.by),
            },
        ],
        ...reliedOn(),
      },
    },
    AllowedFetch(:final granted) => {
      'fetch': {
        'request': _webFetchToJson(granted.fetch),
        'redirects': encodeRedirectRule(granted.request.redirects),
        ...by(granted.by),
        ...reliedOn(),
      },
    },
    AllowedModelCall(:final call, :final granted) => {
      'model': {
        'request': call.request.hex,
        'granted': _callSettingsToJson(granted),
        ...reliedOn(),
      },
    },
    AllowedReply(:final granted, by: final allowedBy) => {
      'reply': {
        'granted': _grantedReplyToJson(granted),
        ...by(allowedBy),
        ...reliedOn(),
      },
    },
  };
}

/// [granted] as the logbook holds it: where, as whom, and what its writer
/// drew, never the requests built from it, which a reader builds again
/// through the same `of`.
Object? _grantedReplyToJson(GrantedReply granted) => {
  'to': encodeReplyEndpoint(granted.to),
  'asSignIn': encodeSignIn(granted.asSignIn),
  ...switch (granted) {
    GrantedReplyUnderWebAddress(:final _drawn) => {
      'drawn': [for (final r in _drawn) encodeProposedRequest(r)],
    },
    GrantedReplyWithPinnedBody(:final _pieces) => {
      'pieces': [for (final p in _pieces) p.value],
    },
    GrantedReplyThroughDriver(:final pieces) => {
      'pieces': [for (final p in pieces) p.value],
    },
  },
};

/// [by] as the logbook holds it: a bare word for a case that carries
/// nothing, a one-key object for one that carries a value.
Object? _allowedByToJson(AllowedBy by) => switch (by) {
  AllowedByRow(:final rule, :final rules) => {
    'row': {'rule': rule.value, 'rules': rules.hex},
  },
  AllowedByStartingModel(:final rules) => {
    'startingModel': {'rules': rules.hex},
  },
  AllowedByMakeup(:final admission) => {
    'makeup': {'admission': admission.hex},
  },
  AllowedByPerson() => 'person',
};

/// [reason] as the logbook holds it, as [_allowedByToJson] writes a case.
Object? _denialToJson(DenialReason reason) => switch (reason) {
  NoRowCovers(:final rules) => {
    'noRowCovers': {'rules': rules.hex},
  },
  GrantWithdrawn(:final rule, :final allowedBefore, :final rules) => {
    'grantWithdrawn': {
      'rule': rule.value,
      'allowedBefore': allowedBefore.hex,
      'rules': rules.hex,
    },
  },
  NoRulesEntry() => 'noRulesEntry',
  UnreadableRules(:final entry) => {
    'unreadableRules': {'entry': entry.hex},
  },
  MayHaveRunBefore(:final target, :final previous) => {
    'mayHaveRunBefore': {
      'target': _whatAnActionChangesToJson(target),
      'previous': previous.hex,
    },
  },
  WaitsOn(:final target, :final allow) => {
    'waitsOn': {
      'target': _whatAnActionChangesToJson(target),
      'allow': allow.hex,
    },
  },
  NoModelDriverForSignIn(:final signIn) => {
    'noModelDriverForSignIn': {'signIn': signIn.name},
  },
  RedirectRuleDoesNotFit() => 'redirectRuleDoesNotFit',
  ReplyDoesNotFitEndpoint() => 'replyDoesNotFitEndpoint',
  NoDriverForReplyEndpoint() => 'noDriverForReplyEndpoint',
  RefusedByRules(:final why) => {'refusedByRules': why},
  RefusedByPerson(:final why) => {'refusedByPerson': why},
};

/// [target] as a bare word for a case that carries nothing, or a one-key
/// object naming its case.
Object? _whatAnActionChangesToJson(WhatAnActionChanges target) =>
    switch (target) {
      ChangesAtOrigin(:final origin) => {'origin': encodeOrigin(origin)},
      ChangesThroughProgram(:final program) => {'program': program.value},
      ChangesFileAt(:final path) => {'file': path.toJson()},
      ChangesAtAnyOrigin() => 'anyOrigin',
      ChangesAnything() => 'anything',
    };
