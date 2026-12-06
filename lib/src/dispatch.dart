part of 'action.dart';

/// Why an allow no driver took ended without running: the only two ways
/// the airlock may end one, by writing [outcome] as the first entry after
/// it. The logbook accepts that entry only when the trajectory is closed or
/// its clock is past the allow's valid-until, and never reads [why].
enum WhyAnUntakenAllowEnded {
  /// The trajectory closed before any driver took it.
  closed('closed'),

  /// No driver took it before its valid-until.
  expired('expired');

  const WhyAnUntakenAllowEnded(this.why);

  /// The text of [outcome]'s `why`, which the loop reads as text.
  final String why;

  /// The outcome the airlock writes after the allow.
  NothingRan get outcome => NothingRan(why);
}

/// One run of a driver unit, as systemd names it: `$INVOCATION_ID`, 32
/// lowercase hexadecimal digits. The unit's stop hook names the same run,
/// so it can end exactly the run that started.
final class UnitRun {
  const UnitRun._(this.id);

  final String id;

  static final _hex32 = RegExp(r'^[0-9a-f]{32}$');

  /// [id] as a run; null unless it is 32 lowercase hexadecimal digits.
  static UnitRun? parse(String id) =>
      _hex32.hasMatch(id) ? UnitRun._(id) : null;

  /// This process's run, read from [environment]'s `INVOCATION_ID`, which
  /// the caller passes, such as `Platform.environment`; null when it is
  /// absent or malformed, as when not started by systemd. A driver that
  /// gets null doesn't start.
  static UnitRun? fromEnvironment(Map<String, String> environment) =>
      switch (environment['INVOCATION_ID']) {
        final id? => parse(id),
        null => null,
      };

  @override
  bool operator ==(Object other) => other is UnitRun && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// How a driver unit's run ended, as systemd's `$SERVICE_RESULT` says it:
/// one systemd documents, or one it added after this list, kept as given,
/// so a stopped entry always reads and always ends its run.
sealed class ServiceResult {
  const ServiceResult();

  /// As systemd writes it.
  String get wire;

  static final _words = RegExp(r'^[a-z]+(-[a-z]+)*$');

  /// [wire] as a result: a [KnownServiceResult] when systemd documents it,
  /// an [UnrecognisedServiceResult] for any other lowercase words joined
  /// by hyphens, and null for anything else.
  static ServiceResult? parse(String wire) => switch (SystemdServiceResult
      .values
      .where((r) => r.wire == wire)
      .firstOrNull) {
    final known? => KnownServiceResult(known),
    null when _words.hasMatch(wire) => UnrecognisedServiceResult._(wire),
    null => null,
  };
}

/// The results systemd documents for `$SERVICE_RESULT`.
enum SystemdServiceResult {
  success('success'),
  protocol('protocol'),
  timeout('timeout'),
  exitCode('exit-code'),
  signal('signal'),
  coreDump('core-dump'),
  watchdog('watchdog'),
  startLimitHit('start-limit-hit'),
  resources('resources'),
  oomKill('oom-kill');

  const SystemdServiceResult(this.wire);

  final String wire;
}

/// A result systemd documents.
final class KnownServiceResult extends ServiceResult {
  const KnownServiceResult(this.result);

  final SystemdServiceResult result;

  @override
  String get wire => result.wire;

  @override
  bool operator ==(Object other) =>
      other is KnownServiceResult && other.result == result;

  @override
  int get hashCode => result.hashCode;
}

/// A result this list doesn't know, kept as systemd wrote it.
final class UnrecognisedServiceResult extends ServiceResult {
  const UnrecognisedServiceResult._(this.wire);

  @override
  final String wire;

  @override
  bool operator ==(Object other) =>
      other is UnrecognisedServiceResult && other.wire == wire;

  @override
  int get hashCode => wire.hashCode;
}

/// The driver pool that serves [suit]'s programs: the one pool its
/// program driver belongs to, as the sender table's `driver:` line names
/// it. The airlock addresses a program action from the proposal's suit
/// through this, never from an entry a driver wrote.
DriverPoolName programPoolOf(Suit suit) => DriverPoolName.parse(
  '$_programPool${suit.name}',
)!; // a suit's name is a pool name's letters

/// The suit whose program pool [pool] is, by [programPoolOf] read back;
/// null when [pool] is no suit's program pool.
Suit? suitOfProgramPool(DriverPoolName pool) =>
    pool.name.startsWith(_programPool)
    ? Suit.parse(pool.name.substring(_programPool.length))
    : null;

const _programPool = 'program-driver-';

/// The driver pool that serves [suit]'s files, as [programPoolOf] serves
/// its programs.
DriverPoolName filePoolOf(Suit suit) => DriverPoolName.parse(
  '$_filePool${suit.name}',
)!; // a suit's name is a pool name's letters

/// The suit whose file pool [pool] is, by [filePoolOf] read back; null when
/// [pool] is no suit's file pool.
Suit? suitOfFilePool(DriverPoolName pool) => pool.name.startsWith(_filePool)
    ? Suit.parse(pool.name.substring(_filePool.length))
    : null;

const _filePool = 'file-driver-';

/// A pool of drivers an allow is addressed to, by what it serves, so an
/// allow's case fixes which kind of pool takes it. A pool's name is the OS
/// user of the driver unit that serves it.
sealed class DriverPool {
  const DriverPool();

  /// This pool's name, as an allow's pool line writes it.
  DriverPoolName get name;

  @override
  bool operator ==(Object other) => other is DriverPool && other.name == name;

  @override
  int get hashCode => name.hashCode;

  @override
  String toString() => name.name;
}

/// The pool that serves [suit]'s files: reads and writes.
final class FilePool extends DriverPool {
  const FilePool(this.suit);

  /// [name] as a file pool; null unless it is one ([filePoolOf]).
  static FilePool? named(DriverPoolName name) => switch (suitOfFilePool(name)) {
    final suit? => FilePool(suit),
    null => null,
  };

  final Suit suit;

  @override
  DriverPoolName get name => filePoolOf(suit);
}

/// The pool that serves [suit]'s programs: starts.
final class ProgramPool extends DriverPool {
  const ProgramPool(this.suit);

  /// [name] as a program pool; null unless it is one ([programPoolOf]).
  static ProgramPool? named(DriverPoolName name) =>
      switch (suitOfProgramPool(name)) {
        final suit? => ProgramPool(suit),
        null => null,
      };

  final Suit suit;

  @override
  DriverPoolName get name => programPoolOf(suit);
}

/// The one pool that serves web requests and fetches, for every suit: one
/// driver sends both, since a fetch is a GET that keeps its body.
final class WebPool extends DriverPool {
  const WebPool._();

  static const web = WebPool._();

  /// [name] as the web pool; null unless it is its name.
  static WebPool? named(DriverPoolName name) => name == web.name ? web : null;

  @override
  DriverPoolName get name => DriverPoolName.parse('web-driver')!; // a name's letters
}

/// The pool of the model driver a model call's sign-in maps to, shared
/// across suits. Which sign-in maps to which driver is deployment data,
/// handed to [ProposalToDecide.decided], so its name is not fixed here.
final class ModelPool extends DriverPool {
  const ModelPool._(this.name);

  /// [name] as a model driver's pool; null when it names a file, program or
  /// web pool, which no model call is addressed to.
  static ModelPool? named(DriverPoolName name) =>
      FilePool.named(name) == null &&
          ProgramPool.named(name) == null &&
          WebPool.named(name) == null
      ? ModelPool._(name)
      : null;

  @override
  final DriverPoolName name;
}

/// A run of a driver started serving: written by the driver once its own
/// start checks pass, then it subscribes. Its pool is serving from this
/// entry until a [DriverPoolStopped] with the same [run], and a serving
/// entry with a new run ends any earlier run of that pool left without
/// one, as after a power loss. The airlock denies at once an action whose
/// pool has no run serving.
sealed class DriverPoolServing {
  const DriverPoolServing();

  /// The kind of its logbook entry, as is_logbook_format names it.
  static String get kind => Kind.driverPoolServing.name;

  /// This serving as its logbook entry's body: is_logbook_format's pool
  /// line, the only place the pool is written, then one line of [toJson].
  Uint8List toEntryBody() => _poolHeadedBody(pool, toJson());

  /// [body] read back as [toEntryBody] wrote it; throws a
  /// [FormatException] naming the part when it has no pool line, isn't
  /// exactly one line of JSON after it, or [fromJson] refuses that JSON.
  static DriverPoolServing fromEntryBody(
    Uint8List body, [
    String field = 'serving',
  ]) {
    final (pool, json) = _readPoolHeadedBody(body, field);
    return fromJson(pool, json, field);
  }

  /// The pool this run serves.
  DriverPoolName get pool;

  /// This run of the driver's unit.
  UnitRun get run;

  /// The JSON after the entry's pool line, which is is_logbook_format's and
  /// the only place the pool is written.
  JsonObject toJson();

  /// [json], the JSON after an entry's pool line naming [pool], read back
  /// strictly, its case chosen by [pool] alone: a [ProgramPoolServing],
  /// which must list its installed programs (an empty list is the honest
  /// "none"), when [pool] is a suit's program pool, and [PoolServing]
  /// otherwise. A key the case does not know, or a part that is not what it
  /// names, throws a [FormatException] naming the part.
  static DriverPoolServing fromJson(
    DriverPoolName pool,
    JsonObject json, [
    String field = 'serving',
  ]) => _at(field, () {
    final run = _runFromJson(json, field);
    final suit = suitOfProgramPool(pool);
    if (suit == null) {
      _exactly(field, json, const {'run'});
      return PoolServing._(pool, run);
    }
    _exactly(field, json, const {'run', 'installedPrograms'});
    return ProgramPoolServing(
      suit: suit,
      run: run,
      installedPrograms: [
        for (final (i, name) in json.strings('installedPrograms').indexed)
          ProgramName.parse(name) ??
              (throw FormatException(
                '$field.installedPrograms[$i]: not a program',
              )),
      ],
    );
  });
}

/// A run of any driver but a suit's program driver: its [pool], as the
/// unit's configuration names it once for both the driver and its stop
/// hook.
final class PoolServing extends DriverPoolServing {
  const PoolServing._(this.pool, this.run);

  /// [run] serving [pool]; null when [pool] is a suit's program pool, which
  /// only a [ProgramPoolServing], with its installed programs, may serve.
  static PoolServing? of(DriverPoolName pool, UnitRun run) =>
      suitOfProgramPool(pool) == null ? PoolServing._(pool, run) : null;

  @override
  final DriverPoolName pool;

  @override
  final UnitRun run;

  @override
  JsonObject toJson() => JsonObject.of({'run': run.id});
}

/// A run of [suit]'s program driver, and the programs its runner has
/// installed, which trajectory_runner checks a trajectory's programs against
/// before it starts. Its pool is [programPoolOf] [suit], written once, in
/// the entry's pool line, which the logbook accepts only from a member of
/// that pool, so no driver can serve as another suit's.
final class ProgramPoolServing extends DriverPoolServing {
  /// [installedPrograms] kept once each, sorted by name, and frozen, so one
  /// set of programs is always written as the same bytes.
  ProgramPoolServing({
    required this.suit,
    required this.run,
    required Iterable<ProgramName> installedPrograms,
  }) : installedPrograms = _onceEachByName(installedPrograms);

  static List<ProgramName> _onceEachByName(Iterable<ProgramName> programs) {
    final byName = {for (final p in programs) p.value: p};
    return List.unmodifiable([
      for (final name in byName.keys.toList()..sort()) byName[name]!,
    ]);
  }

  final Suit suit;

  @override
  final UnitRun run;

  /// Each installed program once, sorted by name.
  final List<ProgramName> installedPrograms;

  @override
  DriverPoolName get pool => programPoolOf(suit);

  @override
  JsonObject toJson() => JsonObject.of({
    'run': run.id,
    'installedPrograms': [for (final p in installedPrograms) p.value],
  });
}

/// A run of a driver in [pool] stopped: written by the unit's stop hook,
/// which runs as the driver's user, naming the [run] it ends and how it
/// ended. It ends only its own run, so one that arrives late cannot end
/// the run after it, and one for a run the airlock never saw serving, as
/// when the driver exits before its start checks pass, ends nothing.
final class DriverPoolStopped {
  const DriverPoolStopped({
    required this.pool,
    required this.run,
    required this.result,
  });

  /// The kind of its logbook entry, as is_logbook_format names it.
  static String get kind => Kind.driverPoolStopped.name;

  /// This stop as its logbook entry's body, as
  /// [DriverPoolServing.toEntryBody] writes one.
  Uint8List toEntryBody() => _poolHeadedBody(pool, toJson());

  /// [body] read back as [toEntryBody] wrote it, as
  /// [DriverPoolServing.fromEntryBody] reads one.
  static DriverPoolStopped fromEntryBody(
    Uint8List body, [
    String field = 'stopped',
  ]) {
    final (pool, json) = _readPoolHeadedBody(body, field);
    return fromJson(pool, json, field);
  }

  final DriverPoolName pool;
  final UnitRun run;
  final ServiceResult result;

  /// The JSON after the entry's pool line.
  JsonObject toJson() => JsonObject.of({'run': run.id, 'result': result.wire});

  /// [json], the JSON after an entry's pool line naming [pool], read back
  /// strictly, as [DriverPoolServing.fromJson] reads.
  static DriverPoolStopped fromJson(
    DriverPoolName pool,
    JsonObject json, [
    String field = 'stopped',
  ]) => _at(field, () {
    _exactly(field, json, const {'run', 'result'});
    return DriverPoolStopped(
      pool: pool,
      run: _runFromJson(json, field),
      result:
          ServiceResult.parse(json.string('result')) ??
          (throw FormatException(
            '$field.result: not lowercase words joined by hyphens',
          )),
    );
  });
}

/// [json] after [pool]'s line, written by is_logbook_format.
Uint8List _poolHeadedBody(DriverPoolName pool, JsonObject json) =>
    DriverPoolHeadedBody(pool, _jsonLine(json)).encode();

/// [json] as the one line after an entry's head.
Uint8List _jsonLine(JsonObject json) => utf8.encode('${jsonEncode(json)}\n');

/// [rest], the bytes after an entry's head, as exactly one line of JSON:
/// UTF-8, one object, one newline at its end. Anything else throws a
/// [FormatException] naming [field].
JsonObject _oneJsonLine(Uint8List rest, String field) {
  final String text;
  try {
    text = utf8.decode(rest);
  } on FormatException {
    throw FormatException('$field: not UTF-8 after the head');
  }
  if (!text.endsWith('\n') || text.indexOf('\n') != text.length - 1) {
    throw FormatException('$field: not one line of JSON after the head');
  }
  try {
    return JsonObject.decode(text.substring(0, text.length - 1));
  } on FormatException catch (e) {
    throw FormatException('$field: not a JSON object: ${e.message}');
  }
}

/// [body]'s pool, read by is_logbook_format, and the one line of JSON after
/// it.
(DriverPoolName, JsonObject) _readPoolHeadedBody(Uint8List body, String field) {
  final headed =
      DriverPoolHeadedBody.parse(body) ??
      (throw FormatException('$field: no pool line'));
  return (headed.pool, _oneJsonLine(headed.rest, field));
}

UnitRun _runFromJson(JsonObject json, String field) =>
    UnitRun.parse(json.string('run')) ??
    (throw FormatException('$field.run: not a unit run'));
