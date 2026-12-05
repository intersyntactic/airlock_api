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

  @override
  bool operator ==(Object other) => other is UnitRun && other.id == id;

  @override
  int get hashCode => id.hashCode;
}

/// How a driver unit's run ended, as systemd's `$SERVICE_RESULT` says it.
enum ServiceResult {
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

  const ServiceResult(this.wire);

  final String wire;

  /// [wire] as a result; null for one systemd doesn't write.
  static ServiceResult? parse(String wire) =>
      values.where((r) => r.wire == wire).firstOrNull;
}

/// A run of a driver in [pool] started serving: written by the driver as
/// it starts, before it subscribes. The pool is serving from this entry
/// until a [DriverPoolStopped] with the same [run], and a serving entry
/// with a new run ends any earlier run of that pool left without one, as
/// after a power loss. The airlock denies at once an action whose pool has
/// no run serving.
final class DriverPoolServing {
  const DriverPoolServing({required this.pool, required this.run});

  /// The kind of its logbook entry.
  static const kind = 'driver-pool-serving';

  final DriverPoolName pool;
  final UnitRun run;

  JsonObject toJson() => JsonObject.of({'pool': pool.name, 'run': run.id});

  /// [json] read back, strictly: a key it does not know, or a part that
  /// is not what it names, throws a [FormatException] naming the part.
  static DriverPoolServing fromJson(
    JsonObject json, [
    String field = 'serving',
  ]) => _at(field, () {
    _exactly(field, json, const {'pool', 'run'});
    return DriverPoolServing(
      pool: _poolFromJson(json, field),
      run: _runFromJson(json, field),
    );
  });
}

/// A run of a driver in [pool] stopped: written by the unit's stop hook,
/// which runs as the driver's user, naming the [run] it ends and how it
/// ended. It ends only its own run, so one that arrives late cannot end
/// the run after it.
final class DriverPoolStopped {
  const DriverPoolStopped({
    required this.pool,
    required this.run,
    required this.result,
  });

  /// The kind of its logbook entry.
  static const kind = 'driver-pool-stopped';

  final DriverPoolName pool;
  final UnitRun run;
  final ServiceResult result;

  JsonObject toJson() =>
      JsonObject.of({'pool': pool.name, 'run': run.id, 'result': result.wire});

  /// [json] read back, strictly, as [DriverPoolServing.fromJson] reads.
  static DriverPoolStopped fromJson(
    JsonObject json, [
    String field = 'stopped',
  ]) => _at(field, () {
    _exactly(field, json, const {'pool', 'run', 'result'});
    return DriverPoolStopped(
      pool: _poolFromJson(json, field),
      run: _runFromJson(json, field),
      result:
          ServiceResult.parse(json.string('result')) ??
          (throw FormatException('$field.result: not a service result')),
    );
  });
}

DriverPoolName _poolFromJson(JsonObject json, String field) =>
    DriverPoolName.parse(json.string('pool')) ??
    (throw FormatException('$field.pool: not a pool name'));

UnitRun _runFromJson(JsonObject json, String field) =>
    UnitRun.parse(json.string('run')) ??
    (throw FormatException('$field.run: not a unit run'));
