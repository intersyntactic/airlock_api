part of 'action.dart';

// Call settings bind: the sign-in, model and effort a model call goes out
// as are the airlock's to grant, from the person's newest allowed choice or
// the rules' starting model, never from the proposal. The airlock sends
// exactly the effort chosen and never fills one in, so a call under the
// starting model, which names none, goes at the model's own default.

/// What an allowed model call goes out as, and the rules version that
/// granted it: [CallGoesAsStartingModel] when no one has chosen,
/// [CallGoesAsChoice] when the newest choice still stands, or
/// [CallGoesAsStartingModelAfterWithdrawal] when the rules no longer cover
/// it.
sealed class CallSettingsGranted {
  const CallSettingsGranted();

  /// The rules version that granted it.
  EntryId get rules;

  /// The sign-in and model the call goes out as.
  ModelAndSignIn get settings;

  /// The effort it is sent at; null sends none, so the model's own default
  /// applies.
  Effort? get effort;

  /// What let the call through, for its [Allow].
  AllowedBy get allowedBy;
}

/// No one has chosen, so the call goes as [settings], the starting model of
/// the rules version written as [rules], at the model's own default effort.
final class CallGoesAsStartingModel extends CallSettingsGranted {
  const CallGoesAsStartingModel(this.settings, {required this.rules});

  @override
  final ModelAndSignIn settings;

  @override
  final EntryId rules;

  @override
  Effort? get effort => null;

  @override
  AllowedBy get allowedBy => AllowedByStartingModel(rules: rules);
}

/// The call goes as the person's newest allowed choice, the airlock's
/// decision on it written as [decision]: its [settings] at exactly the
/// [effort] the person chose, under [row] of the rules version written as
/// [rules], which still covers it.
final class CallGoesAsChoice extends CallSettingsGranted {
  const CallGoesAsChoice._(
    this.decision, {
    required this.settings,
    required this.effort,
    required this.row,
    required this.rules,
  });

  /// The call under [allowed], the airlock's decision written as
  /// [decision], whose row still covers it in the rules version written as
  /// [rules]. Every setting comes from [allowed], so none can disagree with
  /// the choice.
  CallGoesAsChoice.of(
    AirlockAllowedCallSettingsChoice allowed, {
    required EntryId decision,
    required EntryId rules,
  }) : this._(
         decision,
         settings: allowed.settings,
         effort: allowed.effortChosen,
         row: allowed.row,
         rules: rules,
       );

  /// The [AirlockAllowedCallSettingsChoice] entry.
  final EntryId decision;

  @override
  final ModelAndSignIn settings;

  @override
  final Effort effort;

  /// The row that allowed the choice, looked up by name in [rules] rather
  /// than searched for again.
  final RuleName row;

  @override
  final EntryId rules;

  @override
  AllowedBy get allowedBy => AllowedByRow(row, rules: rules);
}

/// The row that allowed the choice the airlock's decision [withdrawn]
/// recorded no longer covers it in the rules version written as [rules],
/// so the call goes as that version's starting model, [settings], at the
/// model's own default effort, and the person can be told which choice was
/// withdrawn.
final class CallGoesAsStartingModelAfterWithdrawal extends CallSettingsGranted {
  const CallGoesAsStartingModelAfterWithdrawal(
    this.settings, {
    required this.withdrawn,
    required this.rules,
  });

  @override
  final ModelAndSignIn settings;

  /// The [AirlockAllowedCallSettingsChoice] entry no longer covered.
  final EntryId withdrawn;

  @override
  final EntryId rules;

  @override
  Effort? get effort => null;

  @override
  AllowedBy get allowedBy => AllowedByStartingModel(rules: rules);
}

/// The airlock's decision that the person [chooser] resolves to, [person],
/// may choose [settings] at [effortChosen] on the trajectory named
/// [trajectoryId], under the row [row] of the rules version written as
/// [rules]. It answers the docking station's settings choice written as
/// [choice]. A choice it refuses changes nothing and is written as an
/// [AirlockRefusedCallSettingsChoice] instead.
///
/// Every later model call on the trajectory goes as the newest of these
/// whose row still covers it, checked again against the newest rules at
/// each call, so a row narrowed after the choice withdraws it.
final class AirlockAllowedCallSettingsChoice {
  const AirlockAllowedCallSettingsChoice({
    required this.trajectoryId,
    required this.choice,
    required this.chooser,
    required this.person,
    required this.row,
    required this.rules,
    required this.settings,
    required this.effortChosen,
  });

  /// The kind of the logbook entry the airlock keeps it as.
  static const kind = 'airlock-allowed-call-settings-choice';

  /// [json] read back, strictly: a key it does not know, or a part that is
  /// not what it names, throws a [FormatException] naming the part.
  static AirlockAllowedCallSettingsChoice fromJson(
    JsonObject json, [
    String field = 'allowedChoice',
  ]) => _at(field, () {
    _exactly(field, json, const {
      'trajectory',
      'choice',
      'chooser',
      'person',
      'row',
      'rules',
      'settings',
      'effortChosen',
    });
    return AirlockAllowedCallSettingsChoice(
      trajectoryId:
          TrajectoryId.parse(json.string('trajectory')) ??
          (throw FormatException('$field.trajectory: not a trajectory')),
      choice: _entryId(json, 'choice', field),
      chooser:
          ActorId.parse(json.string('chooser')) ??
          (throw FormatException('$field.chooser: not an actor')),
      person:
          PersonName.parse(json.string('person')) ??
          (throw FormatException('$field.person: not a person')),
      row: _ruleName(json, 'row', field),
      rules: _entryId(json, 'rules', field),
      settings: _settings(json, field),
      effortChosen: _effort(json, 'effortChosen', field),
    );
  });

  final TrajectoryId trajectoryId;

  /// The docking station's settings choice entry this answers.
  final EntryId choice;

  /// The account the person chose from.
  final ActorId chooser;

  /// Whom [chooser] resolved to on the rules version's people list.
  final PersonName person;

  /// The row that lets [person] choose these settings.
  final RuleName row;

  /// The rules version [row] was found in.
  final EntryId rules;

  final ModelAndSignIn settings;

  /// Always a level: the one the dialog showed when the person changed
  /// nothing. The airlock sends exactly this.
  final Effort effortChosen;

  Object? toJson() => {
    'trajectory': trajectoryId.hex,
    'choice': choice.hex,
    'chooser': chooser.value,
    'person': person.value,
    'row': row.value,
    'rules': rules.hex,
    'settings': settings.toJson(),
    'effortChosen': effortChosen.wire,
  };
}

/// The airlock's decision that the docking station's settings choice
/// written as [choice], made by [chooser] on the trajectory named
/// [trajectoryId], is refused, because of [reason]. Later model calls go
/// as they would have without it; the entry is there so the person can be
/// told why.
///
/// A kind of its own, never a case of [AirlockAllowedCallSettingsChoice],
/// so reading the newest allowed choice can never pick up a refusal.
final class AirlockRefusedCallSettingsChoice {
  const AirlockRefusedCallSettingsChoice({
    required this.trajectoryId,
    required this.choice,
    required this.chooser,
    required this.reason,
  });

  /// The kind of the logbook entry the airlock keeps it as.
  static const kind = 'airlock-refused-call-settings-choice';

  /// [json] read back, strictly: a key it does not know, or a part that is
  /// not what it names, throws a [FormatException] naming the part.
  static AirlockRefusedCallSettingsChoice fromJson(
    JsonObject json, [
    String field = 'refusedChoice',
  ]) => _at(field, () {
    _exactly(field, json, const {'trajectory', 'choice', 'chooser', 'reason'});
    return AirlockRefusedCallSettingsChoice(
      trajectoryId:
          TrajectoryId.parse(json.string('trajectory')) ??
          (throw FormatException('$field.trajectory: not a trajectory')),
      choice: _entryId(json, 'choice', field),
      chooser:
          ActorId.parse(json.string('chooser')) ??
          (throw FormatException('$field.chooser: not an actor')),
      reason: _choiceRefusalFromJson(json.raw('reason'), '$field.reason'),
    );
  });

  final TrajectoryId trajectoryId;

  /// The docking station's settings choice entry this answers.
  final EntryId choice;

  /// The account the person chose from.
  final ActorId chooser;

  final ChoiceRefusal reason;

  Object? toJson() => {
    'trajectory': trajectoryId.hex,
    'choice': choice.hex,
    'chooser': chooser.value,
    'reason': _choiceRefusalToJson(reason),
  };
}

/// The airlock's record that the choice it allowed in the decision written
/// as [withdrawn] no longer covers the trajectory named [trajectoryId]: the
/// rules version written as [rules] has no row for it, so model calls go as
/// that version's starting model, [settings], until someone chooses again.
///
/// Written once, at the first model call that finds the choice withdrawn,
/// never at each call after it, so the person is told once. A choice
/// covered again and later withdrawn again is a new withdrawal and gets a
/// new entry.
final class AirlockWithdrewCallSettingsChoice {
  const AirlockWithdrewCallSettingsChoice({
    required this.trajectoryId,
    required this.withdrawn,
    required this.rules,
    required this.settings,
  });

  /// The kind of the logbook entry the airlock keeps it as.
  static const kind = 'airlock-withdrew-call-settings-choice';

  /// [json] read back, strictly: a key it does not know, or a part that is
  /// not what it names, throws a [FormatException] naming the part.
  static AirlockWithdrewCallSettingsChoice fromJson(
    JsonObject json, [
    String field = 'withdrewChoice',
  ]) => _at(field, () {
    _exactly(field, json, const {
      'trajectory',
      'withdrawn',
      'rules',
      'settings',
    });
    return AirlockWithdrewCallSettingsChoice(
      trajectoryId:
          TrajectoryId.parse(json.string('trajectory')) ??
          (throw FormatException('$field.trajectory: not a trajectory')),
      withdrawn: _entryId(json, 'withdrawn', field),
      rules: _entryId(json, 'rules', field),
      settings: _settings(json, field),
    );
  });

  final TrajectoryId trajectoryId;

  /// The [AirlockAllowedCallSettingsChoice] entry no longer covered.
  final EntryId withdrawn;

  /// The rules version that no longer covers it.
  final EntryId rules;

  /// The starting model calls fall back to.
  final ModelAndSignIn settings;

  Object? toJson() => {
    'trajectory': trajectoryId.hex,
    'withdrawn': withdrawn.hex,
    'rules': rules.hex,
    'settings': settings.toJson(),
  };
}

/// Why the airlock refused a settings choice: [ChooserIsOnNoList],
/// [NoRowLetsPersonChoose], or, as for any action, [NoRulesEntry] or
/// [UnreadableRules].
sealed class ChoiceRefusal {
  /// Why, in words, for the person.
  String get why;
}

/// The account that chose resolves to no one on the people list of the
/// rules version written as [rules].
final class ChooserIsOnNoList implements ChoiceRefusal {
  const ChooserIsOnNoList({required this.rules});

  final EntryId rules;

  @override
  String get why => 'the account that chose is not on the people list';
}

/// No row of the rules version written as [rules] lets [person] choose
/// these settings at this effort.
final class NoRowLetsPersonChoose implements ChoiceRefusal {
  const NoRowLetsPersonChoose(this.person, {required this.rules});

  final PersonName person;
  final EntryId rules;

  @override
  String get why => 'no rule lets ${person.value} choose these settings';
}

/// [reason] as the logbook holds it: a bare word, or one key naming its
/// case.
Object? _choiceRefusalToJson(ChoiceRefusal reason) => switch (reason) {
  ChooserIsOnNoList(:final rules) => {
    'chooserIsOnNoList': {'rules': rules.hex},
  },
  NoRowLetsPersonChoose(:final person, :final rules) => {
    'noRowLetsPersonChoose': {'person': person.value, 'rules': rules.hex},
  },
  NoRulesEntry() => 'noRulesEntry',
  UnreadableRules(:final entry) => {
    'unreadableRules': {'entry': entry.hex},
  },
};

/// [raw] read back as [_choiceRefusalToJson] wrote it.
ChoiceRefusal _choiceRefusalFromJson(Object? raw, String field) =>
    switch (_soleCase(raw, field, _ChoiceRefusalCase.values)) {
      (_ChoiceRefusalCase.noRulesEntry, _) => const NoRulesEntry(),
      (_ChoiceRefusalCase.chooserIsOnNoList, final body) => _at(
        '$field.chooserIsOnNoList',
        () {
          final at = '$field.chooserIsOnNoList';
          final json = _object(at, body);
          _exactly(at, json, const {'rules'});
          return ChooserIsOnNoList(rules: _entryId(json, 'rules', at));
        },
      ),
      (_ChoiceRefusalCase.noRowLetsPersonChoose, final body) => _at(
        '$field.noRowLetsPersonChoose',
        () {
          final at = '$field.noRowLetsPersonChoose';
          final json = _object(at, body);
          _exactly(at, json, const {'person', 'rules'});
          return NoRowLetsPersonChoose(
            PersonName.parse(json.string('person')) ??
                (throw FormatException('$at.person: not a person')),
            rules: _entryId(json, 'rules', at),
          );
        },
      ),
      (_ChoiceRefusalCase.unreadableRules, final body) => _at(
        '$field.unreadableRules',
        () {
          final at = '$field.unreadableRules';
          final json = _object(at, body);
          _exactly(at, json, const {'entry'});
          return UnreadableRules(entry: _entryId(json, 'entry', at));
        },
      ),
    };

/// The cases [_choiceRefusalFromJson] reads.
enum _ChoiceRefusalCase implements _WireCase {
  noRulesEntry(bare: true),
  chooserIsOnNoList(),
  noRowLetsPersonChoose(),
  unreadableRules();

  const _ChoiceRefusalCase({this.bare = false});

  @override
  final bool bare;
}

/// [call] as the logbook holds it: one key naming its case.
Object? _callSettingsToJson(CallSettingsGranted call) => switch (call) {
  CallGoesAsStartingModel(:final settings, :final rules) => {
    'startingModel': {'settings': settings.toJson(), 'rules': rules.hex},
  },
  CallGoesAsChoice(
    :final decision,
    :final settings,
    :final effort,
    :final row,
    :final rules,
  ) =>
    {
      'choice': {
        'decision': decision.hex,
        'settings': settings.toJson(),
        'effort': effort.wire,
        'row': row.value,
        'rules': rules.hex,
      },
    },
  CallGoesAsStartingModelAfterWithdrawal(
    :final settings,
    :final withdrawn,
    :final rules,
  ) =>
    {
      'startingModelAfterWithdrawal': {
        'settings': settings.toJson(),
        'withdrawn': withdrawn.hex,
        'rules': rules.hex,
      },
    },
};

/// [json] read back as [_callSettingsToJson] wrote it. Throws a
/// [FormatException] naming the part, from [field].
CallSettingsGranted _callSettingsFromJson(Object? raw, String field) {
  final (kind, value) = _soleCase(raw, field, _CallSettingsCase.values);
  final at = '$field.${kind.name}';
  return _at(at, () {
    final body = _object(at, value);
    return switch (kind) {
      _CallSettingsCase.startingModel => () {
        _exactly(at, body, const {'settings', 'rules'});
        return CallGoesAsStartingModel(
          _settings(body, at),
          rules: _entryId(body, 'rules', at),
        );
      }(),
      _CallSettingsCase.choice => () {
        _exactly(at, body, const {
          'decision',
          'settings',
          'effort',
          'row',
          'rules',
        });
        return CallGoesAsChoice._(
          _entryId(body, 'decision', at),
          settings: _settings(body, at),
          effort: _effort(body, 'effort', at),
          row: _ruleName(body, 'row', at),
          rules: _entryId(body, 'rules', at),
        );
      }(),
      _CallSettingsCase.startingModelAfterWithdrawal => () {
        _exactly(at, body, const {'settings', 'withdrawn', 'rules'});
        return CallGoesAsStartingModelAfterWithdrawal(
          _settings(body, at),
          withdrawn: _entryId(body, 'withdrawn', at),
          rules: _entryId(body, 'rules', at),
        );
      }(),
    };
  });
}

/// The cases [_callSettingsFromJson] reads, each an object.
enum _CallSettingsCase implements _WireCase {
  startingModel,
  choice,
  startingModelAfterWithdrawal;

  @override
  bool get bare => false;
}

EntryId _entryId(JsonObject json, String key, String field) =>
    EntryId.parse(json.string(key)) ??
    (throw FormatException('$field.$key: not an entry id'));

RuleName _ruleName(JsonObject json, String key, String field) =>
    RuleName.parse(json.string(key)) ??
    (throw FormatException('$field.$key: not a rule name'));

Effort _effort(JsonObject json, String key, String field) =>
    Effort.parse(json.string(key)) ??
    (throw FormatException('$field.$key: not an effort level'));

ModelAndSignIn _settings(JsonObject json, String field) {
  try {
    return ModelAndSignIn.fromJson(json.raw('settings'));
  } on JsonFieldException catch (e) {
    throw FormatException(
      '$field.settings${e.path.isEmpty ? '' : '.${e.path}'}: not ${e.wanted}',
    );
  } on FormatException catch (e) {
    throw FormatException('$field.settings: ${e.message}');
  }
}
