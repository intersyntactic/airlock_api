part of 'action.dart';

// An AirlockDecisionOnAction as the logbook holds it, for every reach, so
// the airlock can read back from history which places it decided and which
// decisions have no result after them. Its reach is written as the program
// and input that make it, exactly as a proposal writes them, and read back
// through the same codecs.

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

Object? _decisionToJson(Decision decision) => {
  ...switch (decision) {
    Allow(
      :final by,
      :final grantedWeb,
      :final grantedReply,
      :final grantedCall,
    ) =>
      {
        // Allow or deny is the head's alone (a pool line or none), never a
        // key here. Each absent when no rule governs the reach, or when empty or not
        // granted, as reliedOn is. A model call's `by` is read from its
        // grantedCall, so it is written once, there. A web grant writes
        // only each request's rule: the reach beside it holds the requests.
        if (grantedCall != null)
          'grantedCall': _callSettingsToJson(grantedCall)
        else if (by != null)
          'by': _allowedByToJson(by),
        if (grantedWeb != null)
          'grantedRedirects': [
            for (final g in grantedWeb.requests)
              encodeRedirectRule(g.redirects),
          ],
        if (grantedReply != null)
          'grantedReply': _grantedReplyToJson(grantedReply),
      },
    Deny(:final reason) => {'why': _denialToJson(reason)},
  },
  // Absent when empty, so a decision kept before it existed reads back to
  // the same bytes.
  if (decision.reliedOn.isNotEmpty)
    'reliedOn': [for (final e in decision.reliedOn) e.hex],
};

/// [granted] as the logbook holds it: where, as whom, and what its writer
/// drew, never the requests built from it, which [_grantedReplyFromJson]
/// builds again through the same `of`.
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

/// The line of a decision entry a person reads: where, what and the
/// answer, as one JSON string. A path, an argument or a reason can hold a
/// newline; as a JSON string it is escaped, not lost, the line stays one,
/// and it begins with `"`, so it never begins `pool `.
String _lineForPeople(
  TrajectoryId trajectory,
  String place,
  Reach reach,
  Decision decision,
) {
  final what = switch (reach) {
    Reads(:final path) => 'reads ${path.value}',
    Writes(:final file) => 'writes ${file.path.value}',
    Starts(:final program, :final args) =>
      'starts ${program.value} ${args.args.join(' ')}',
    MakesWebRequests(:final requests) =>
      'makes web requests ${requests.map((r) => '${r.origin}${r.path}').join(', ')}',
    FetchesFromWeb(:final fetch) => 'fetches ${fetch.origin}${fetch.path}',
    RepliesToOwnConversation() => 'replies to its own conversation',
    CallsTheModel(:final call) => 'asks the model, naming ${call.request.hex}',
  };
  final answer = switch (decision) {
    Allow(:final by, :final addressedTo) =>
      'allow to pool ${addressedTo.pool} (by ${switch (by) {
        null => 'no rule',
        AllowedByRow(:final rule) => 'row ${rule.value}',
        AllowedByStartingModel() => 'starting model',
        AllowedByPerson() => 'the person',
      }})',
    Deny(:final reason) => 'deny: ${jsonEncode(_denialToJson(reason))}',
  };
  return jsonEncode('${trajectory.hex}@$place $what -> $answer');
}

/// [by] as the logbook holds it: a bare word for a case that carries
/// nothing, a one-key object for one that carries a value.
Object? _allowedByToJson(AllowedBy by) => switch (by) {
  AllowedByRow(:final rule, :final rules) => {
    'row': {'rule': rule.value, 'rules': rules.hex},
  },
  AllowedByStartingModel(:final rules) => {
    'startingModel': {'rules': rules.hex},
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
  RefusedByRules(:final why) => {'refusedByRules': why},
  RefusedByPerson(:final why) => {'refusedByPerson': why},
};

/// [target] as a one-key object naming its case.
Object? _whatAnActionChangesToJson(WhatAnActionChanges target) =>
    switch (target) {
      ChangesAtOrigin(:final origin) => {'origin': encodeOrigin(origin)},
      ChangesThroughProgram(:final program) => {'program': program.value},
      ChangesFileAt(:final path) => {'file': path.toJson()},
    };
