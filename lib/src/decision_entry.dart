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
      final Allow<Object> allow => allow.addressedTo,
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
  /// with [readForDriver]. Throws a [FormatException] naming the part.
  static AirlockDecisionOnAction readFromHistory(
    Uint8List body, [
    String field = 'decided',
  ]) => _read(body, field);

  /// [body] read by a process serving [driver], its own configuration:
  /// [ForThisDriver] with the allow when it is addressed to [driver], and
  /// [NotForThisDriver] for a deny or an allow addressed to another driver,
  /// which the driver skips. Throws a [FormatException] naming the part
  /// only when [body] is malformed.
  static ReadForDriver readForDriver(
    Uint8List body,
    Driver driver, [
    String field = 'decided',
  ]) {
    final entry = _read(body, field);
    return switch (entry.decision) {
      final Allow<Object> allow when allow.driver == driver => ForThisDriver._(
        entry,
        allow,
      ),
      Allow<Object>() || Deny() => const NotForThisDriver._(),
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
  final Allow<Object> allow;
}

/// A deny, or an allow addressed to another driver: nothing for this driver.
final class NotForThisDriver extends ReadForDriver {
  const NotForThisDriver._();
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
  Map<String, Object?> as<I>(Program<I, Object> program, I input) => {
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
              'keeps': encodeResponseBodyRule(r.request.keeps),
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
        'keeps': encodeResponseBodyRule(granted.request.keeps),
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
  KeepRuleDoesNotFit() => 'keepRuleDoesNotFit',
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
