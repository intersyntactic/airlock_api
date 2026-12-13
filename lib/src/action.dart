import 'dart:convert' show jsonEncode, utf8;
import 'dart:typed_data' show Uint8List;

import 'package:checked_json/checked_json.dart';

import 'package:is_content_id/is_content_id.dart' show ObjectId;
import 'package:is_file_request_vocabulary/is_file_request_vocabulary.dart';
import 'package:is_logbook_format/is_logbook_format.dart'
    show
        AllowHead,
        DecisionBody,
        DecisionHead,
        DenyHead,
        DriverHeadedBody,
        DriverName,
        Kind;
import 'package:is_outcome_vocabulary/is_outcome_vocabulary.dart';
import 'package:is_pool_user_vocabulary/is_pool_user_vocabulary.dart' show Suit;
import 'package:is_program_request_vocabulary/is_program_request_vocabulary.dart';
import 'package:is_relative_path_vocabulary/is_relative_path_vocabulary.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart';
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart';
import 'package:is_sign_in_vocabulary/is_sign_in_vocabulary.dart';
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart';
import 'package:is_shapes/is_shapes.dart'
    show ActorId, DecidedBy, EntryId, PersonName, RuleName, TrajectoryId;

part 'wire_reading.dart';
part 'proposal.dart';
part 'model_request.dart';
part 'decision_entry.dart';
part 'reply_requests.dart';
part 'call_settings.dart';
part 'dispatch.dart';
part 'allow.dart';
part 'deciding.dart';

/// What a tool's code returns for a call: an action whose outcome it needs
/// before it can answer, its answer, or that it could not answer. [A] is the
/// type of the answer, the tool's output type.
///
/// A tool holds no driver and touches nothing. Each action it returns is
/// proposed through [ProposesActions], which has it decided by the airlock
/// and gives what became of it to the action's continuation. So a tool can
/// describe nothing an action cannot express.
///
/// Not an [Outcome], which is what happened to one action. An [Action] never
/// reaches the model: [Done]'s value does, written out by the tool's
/// definition, and [Failed]'s reason does, as an error.
sealed class Result<A> {
  const Result();

  /// This result with its answer, once there is one, given to [f].
  ///
  /// Proposes nothing: an action's continuation is extended, so [f] is
  /// applied when a later [Action.next] reaches an answer, and every action
  /// on the way is still proposed. So whoever turns a tool's answer into
  /// what the model is told can do it without proposing the actions.
  Result<B> map<B>(B Function(A answer) f);
}

/// Run a program on an input, then continue with what became of it.
///
/// One round trip to the world, which the airlock decides: what a tool asks
/// for to carry out an intent. A read, a write, `git diff` and a web request
/// to a chat are all actions, each one program on an input, and each has
/// exactly one [Outcome].
///
/// The continuation travels with the action, not in the tool, so one tool
/// can serve concurrent calls without keeping state for any of them. It is
/// private: what it is given comes from [next], never from whoever holds
/// the action.
///
/// Typed only by the answer it leads to, [A]. The program's input and output
/// types stay inside, where [next] uses them, so whoever holds an action
/// never handles either, and a switch over a [Result] covers every action
/// with `case Action()`. Dart's generics are covariant: a caller passing an
/// outcome to the continuation itself would be checked only when it ran.
abstract final class Action<A> extends Result<A> {
  const Action._();

  /// This action proposed through [proposer], and the result it leads to.
  Future<Result<A>> next(ProposesActions proposer);

  @override
  Action<B> map<B>(B Function(A answer) f);
}

/// Proposes an action and gives back what became of it: in the agent loop,
/// through the logbook, for the airlock to decide and a driver to carry
/// out.
abstract interface class ProposesActions {
  /// [program] run on [input], proposed; its outcome once the airlock has
  /// decided it and, if allowed, a driver has carried it out.
  Future<Outcome<O>> propose<I, O extends Object>(
    Program<I, O> program,
    I input,
  );
}

/// An [Action] of a [Program] taking [I] and giving [O].
///
/// Made only by its program ([Program.run], [Program.runOrFail]), so [I]
/// is the program's own input type. Built from a program and an input side
/// by side, inference would widen [I] to fit both, and a [WriteFile] given a
/// `String` would compile.
final class _Action<I, O extends Object, A> extends Action<A> {
  const _Action(this._program, this._input, this._then) : super._();

  final Program<I, O> _program;
  final I _input;
  final Result<A> Function(Outcome<O> outcome) _then;

  @override
  Future<Result<A>> next(ProposesActions proposer) =>
      proposer.propose(_program, _input).then(_then);

  @override
  Action<B> map<B>(B Function(A answer) f) =>
      _Action(_program, _input, (outcome) => _then(outcome).map(f));
}

/// The tool's answer. [value] reaches the model as its definition's
/// `Output` writes it out.
final class Done<A> extends Result<A> {
  const Done(this.value);

  final A value;

  @override
  Done<B> map<B>(B Function(A answer) f) => Done(f(value));
}

/// The tool could not answer, because [why]. A [Result] of every tool, since
/// [Never] is a subtype of every type; the model is told [why] as an error.
final class Failed extends Result<Never> {
  const Failed(this.why);

  final String why;

  /// Itself: there is no answer to give [f].
  @override
  Failed map<B>(B Function(Never answer) f) => this;
}

/// A program an action may run: what it takes, [I], and what it gives
/// back, [O].
///
/// A closed set: [ReadFile], [ReadFileBytes], [WriteFile], [Executable],
/// [MakeWebRequests], [FetchFromWeb], [AskTheModel] and
/// [ReplyToOwnConversation]. Whoever carries one out implements
/// [CarriesOutEachProgram], which names each, so a new kind of action is a
/// new program here and a new method there.
///
/// A model call is one too, [AskTheModel]: the model is outside the
/// station, so the case's words leave the machine with every call.
sealed class Program<I, O extends Object> {
  const Program();

  static const read = ReadFile();
  static const readBytes = ReadFileBytes();
  static const write = WriteFile();
  static const makeWebRequests = MakeWebRequests();
  static const fetch = FetchFromWeb();
  static const askTheModel = AskTheModel();
  static const replyToOwnConversation = ReplyToOwnConversation();

  /// For the model and the logbook; an [Executable] is compared by it.
  String get name;

  /// The action of running this program on [input], continuing with [then].
  Action<A> run<A>(
    I input, {
    required Result<A> Function(Outcome<O> outcome) then,
  }) => _Action(this, input, then);

  /// An action that fails the tool unless it ran to the end: [then] is
  /// called only with the output. Stopping partway says so in the failure,
  /// since unlike nothing running, the world has changed.
  Action<A> runOrFail<A>(
    I input, {
    required Result<A> Function(O output) then,
  }) => _Action(
    this,
    input,
    (outcome) => switch (outcome) {
      Ran(:final output) => then(output),
      NothingRan(:final why) => Failed(why),
      StoppedPartway(:final why) => Failed('stopped partway: $why'),
    },
  );

  /// What [input] would do to the world, as far as the input alone says:
  /// what the airlock decides and the logbook keeps.
  Reach reachOf(I input);

  /// The body of an [ActionProposedByAgentLoop.kind] logbook entry
  /// proposing this program on [input] at [at].
  String proposal(I input, {required PlaceInTrajectory at}) => jsonEncode({
    'place': at.toJson(),
    ..._wire.program,
    'input': _wire.inputToJson(input),
  });

  /// [outcome] as the airlock writes it in an
  /// [outcomeOfProposedActionKind] logbook entry, by this program's codec.
  Object? outcomeToJson(Outcome<O> outcome) =>
      outcome.toJson(_wire.outputToJson);

  /// [json], as [outcomeToJson] wrote it, read back. Throws a
  /// [JsonFieldException] for the outcome's own fields and a
  /// [FormatException] naming the field for its output's.
  Outcome<O> outcomeFromJson(JsonValue json) => Outcome.fromJson(
    json,
    (output) => _wire.outputFromJson(output.toJson(), '${output.path}'),
  );

  /// How this program, its input and its output travel between the agent
  /// loop and the airlock.
  _Wire<I, O> get _wire;

  /// This program with the input [json] holds. Throws a [FormatException]
  /// when it holds none.
  ProgramWithInput<I, O> _work(Object? json, [String field = 'input']) =>
      ProgramWithInput._(this, _wire.inputFromJson(json, field));
}

/// Carries out each kind of [Program]: one method per program, each given
/// that program's own input type. What the airlock implements over its
/// drivers. A method returns null when this machine cannot run that
/// program.
abstract interface class CarriesOutEachProgram {
  Future<Outcome<ReadResult>>? readFile(RelativePath path);

  Future<Outcome<BytesReadResult>>? readFileBytes(RelativePath path);

  Future<Outcome<Wrote>>? writeFile(FileText file);

  Future<Outcome<ExecResult>>? runExecutable(ProgramName program, Args args);

  /// Exactly [requests], in order, each following only the redirects its
  /// own rule lets it.
  Future<Outcome<List<WebResponse>>>? makeWebRequests(
    List<GrantedRequest> requests,
  );

  /// The GET [fetch], following only the redirects its own rule lets it.
  Future<Outcome<WebResponse>>? fetchFromWeb(GrantedRequest fetch);

  /// [call] sent as the sign-in, model and effort [granted] names: the
  /// call names none of them.
  Future<Outcome<ModelReply>>? askTheModel(
    ModelRequestEntryId call,
    CallSettingsGranted granted,
  );

  /// Exactly what [granted] holds, posted to its endpoint as its sign-in:
  /// the requests or pieces drawn when the reply was decided, never the
  /// proposal's content.
  Future<Outcome<List<PostedMessage>>>? replyToOwnConversation(
    GrantedReply granted,
  );
}

/// Reads the file at a path under the file driver's root.
final class ReadFile extends Program<RelativePath, ReadResult> {
  const ReadFile();

  @override
  String get name => 'read';

  @override
  Reach reachOf(RelativePath path) => Reads(path);

  @override
  _Wire<RelativePath, ReadResult> get _wire => _Wire(
    {'program': 'read'},
    inputToJson: (path) => path.toJson(),
    inputFromJson: _namingField(RelativePath.fromJson),
    outputToJson: (result) => result.toJson(),
    outputFromJson: _namingField(ReadResult.fromJson),
  );
}

/// Reads the exact bytes of the file at a path under the file driver's root,
/// such as a .docx's zip. Every byte returned goes into the logbook, so the
/// driver refuses a file over its size limit.
final class ReadFileBytes extends Program<RelativePath, BytesReadResult> {
  const ReadFileBytes();

  @override
  String get name => 'read-bytes';

  @override
  Reach reachOf(RelativePath path) => Reads(path, as: ReadsAs.bytes);

  @override
  _Wire<RelativePath, BytesReadResult> get _wire => _Wire(
    {'program': 'read-bytes'},
    inputToJson: (path) => path.toJson(),
    inputFromJson: _namingField(RelativePath.fromJson),
    outputToJson: (result) => result.toJson(),
    outputFromJson: _namingField(BytesReadResult.fromJson),
  );
}

/// Writes a file, creating its folder.
final class WriteFile extends Program<FileText, Wrote> {
  const WriteFile();

  @override
  String get name => 'write';

  @override
  Reach reachOf(FileText file) => Writes(file);

  @override
  _Wire<FileText, Wrote> get _wire => _Wire(
    {'program': 'write'},
    inputToJson: (file) => file.toJson(),
    inputFromJson: _namingField(FileText.fromJson),
    outputToJson: (wrote) => wrote.toJson(),
    outputFromJson: _namingField(Wrote.fromJson),
  );
}

/// A program started as a process, such as `git`: its input is plain
/// arguments, and it reaches whatever the process can.
final class Executable extends Program<Args, ExecResult> {
  const Executable(this.program);

  /// [raw] as a program, or null when it is not a [ProgramName].
  static Executable? parse(String raw) => switch (ProgramName.parse(raw)) {
    final program? => Executable(program),
    null => null,
  };

  final ProgramName program;

  @override
  String get name => program.value;

  @override
  Reach reachOf(Args args) => Starts(program, args);

  @override
  _Wire<Args, ExecResult> get _wire => _Wire(
    {'program': 'start', 'executable': program.value},
    inputToJson: (args) => args.toJson(),
    inputFromJson: _namingField(_fromPlain(Args.fromJson)),
    outputToJson: (result) => result.toJson(),
    outputFromJson: _namingField(_fromPlain(ExecResult.fromJson)),
  );

  /// By [program], so a rule naming a program matches every action that
  /// runs it.
  @override
  bool operator ==(Object other) =>
      other is Executable && other.program == program;

  @override
  int get hashCode => program.hashCode;
}

/// The requests a [MakeWebRequests] sends: at least one, and none a GET,
/// since a GET is a [FetchFromWeb].
final class ChangingRequests {
  ChangingRequests._(List<ProposedRequest> requests)
    : requests = List.unmodifiable(requests);

  /// [requests], or null when there are none or one of them is a GET.
  static ChangingRequests? of(List<ProposedRequest> requests) =>
      requests.isEmpty || requests.any((r) => r.method.changing == null)
      ? null
      : ChangingRequests._(requests);

  final List<ProposedRequest> requests;
}

/// Makes [ProposedRequest]s to the web, exactly these, in order, each to
/// its origin as its sign-in: what the tool that proposed them built.
///
/// The airlock knows no chat and no module. It decides the exact requests,
/// so the decision is about exactly what will be sent and can refuse any
/// of it before a byte leaves. It checks where a body goes, never what it
/// says. A request carries no headers, only a body with its content type.
/// Once allowed, the web driver is given the requests the [Allow] itself
/// holds, each bound to its redirect rule ([GrantedWebRequests]). It sends
/// them in order and stops at the first that fails, without retrying.
final class MakeWebRequests
    extends Program<ChangingRequests, List<WebResponse>> {
  const MakeWebRequests();

  @override
  String get name => 'make-web-requests';

  @override
  Reach reachOf(ChangingRequests requests) => MakesWebRequests(requests);

  @override
  _Wire<ChangingRequests, List<WebResponse>> get _wire => const _Wire(
    {'program': 'make-web-requests'},
    inputToJson: _requestsToJson,
    inputFromJson: _requestsFromJson,
    outputToJson: _webResponsesToJson,
    outputFromJson: _webResponsesFromJson,
  );
}

/// Fetches from a site, through the sign-in it names, with a GET that sends
/// no body and no headers, and keeps the response's body as [WebFetch.keep]
/// asks: a document's bytes, or a listing's text.
///
/// Nothing is drawn from the logbook, since nothing is sent but the
/// address. The path is decided as written, so what the model chose for it
/// reaches only the origin the rules grant with that sign-in; a rule can
/// bound it further by prefix. Once allowed, the driver is given the GET
/// the [Allow] itself holds, bound to its redirect rule ([GrantedFetch]).
/// Every byte kept goes into the logbook in the outcome.
final class FetchFromWeb extends Program<WebFetch, WebResponse> {
  const FetchFromWeb();

  @override
  String get name => 'fetch';

  @override
  Reach reachOf(WebFetch fetch) => FetchesFromWeb(fetch);

  @override
  _Wire<WebFetch, WebResponse> get _wire => _Wire(
    {'program': 'fetch'},
    inputToJson: _webFetchToJson,
    inputFromJson: _webFetchFromJson,
    outputToJson: encodeWebResponse,
    outputFromJson: _namingField(_fromPlain(decodeWebResponse)),
  );
}

/// Replies to the conversation the trajectory was started from: posts the
/// [ReplyContent] there and nowhere else, as the sign-in the airlock chose.
///
/// The model gives the content alone. Where it goes and as whom are
/// [AllowedReply.granted]: the endpoint the docking station recorded when it
/// admitted the event that started the trajectory, and the sign-in the
/// rules let a reply to it go as. The outcome is each [PostedMessage],
/// answering the granted endpoint, so the conversation the logbook records
/// is the grant's.
final class ReplyToOwnConversation
    extends Program<ReplyContent, List<PostedMessage>> {
  const ReplyToOwnConversation();

  @override
  String get name => 'reply-to-own-conversation';

  @override
  Reach reachOf(ReplyContent content) => RepliesToOwnConversation(content);

  @override
  _Wire<ReplyContent, List<PostedMessage>> get _wire => _Wire(
    {'program': 'reply-to-own-conversation'},
    inputToJson: encodeReplyContent,
    inputFromJson: _namingField(_fromPlain(decodeReplyContent)),
    outputToJson: _postedMessagesToJson,
    outputFromJson: _postedMessagesFromJson,
  );
}

/// A GET a tool asks for: where to, as whom, and what of the response's
/// body to keep. It has no body or headers to carry words.
final class WebFetch {
  const WebFetch(
    this.origin, {
    required this.keep,
    this.path = WebPath.root,
    this.signIn,
  });

  final Origin origin;
  final WebPath path;

  /// Who it goes as; null goes under no sign-in.
  final SignIn? signIn;
  final BodyToKeep keep;

  /// The GET this fetch sends.
  ProposedRequest get asRequest =>
      ProposedRequest.get(origin, path: path, signIn: signIn, keep: keep);
}

/// Asks the model, through the model driver, with the system prompt and
/// request its [ModelRequestFromPieces] entry holds.
///
/// The one action the loop proposes for itself rather than drawing from an
/// intent in the model's reply: the loop holds no sign-in and has no
/// network, so this is its only way to reach the model. It names no
/// sign-in, model or effort: the airlock allows it as an
/// [AllowedModelCall], with the settings the person's newest allowed
/// choice names, or the rules' starting model when there is none.
///
/// To decide it, the airlock reads the [ModelRequestFromPieces] and each
/// of its pieces from this trajectory's own chain and hands their stored
/// bytes over in [GrantModelCall.entries]. Deciding checks them against
/// the call with [ModelRequestAsRead.of], naming each entry by its bytes:
/// any entry missing, on another chain, of another kind or unreadable, or
/// a text not joining to its sha256, denies the call as a
/// [ModelRequestNotAsNamed]. The allow lists those entries as its
/// [Allow.reads], the only entries its driver may read. The whole
/// [ModelReply] is the outcome, written once.
final class AskTheModel extends Program<ModelRequestEntryId, ModelReply> {
  const AskTheModel();

  @override
  String get name => 'model';

  @override
  Reach reachOf(ModelRequestEntryId call) => CallsTheModel(call);

  @override
  _Wire<ModelRequestEntryId, ModelReply> get _wire => const _Wire(
    {'program': 'model'},
    inputToJson: _modelCallToJson,
    inputFromJson: _modelCallFromJson,
    outputToJson: _modelReplyToJson,
    outputFromJson: _modelReplyFromJson,
  );
}

Object? _modelReplyToJson(ModelReply reply) => reply.toJson();

ModelReply _modelReplyFromJson(Object? json, String field) =>
    _at(field, () => ModelReply.fromJson(json));

/// A model call a loop proposes: the [ModelRequestFromPieces] entry,
/// written on its trajectory's chain before this, that holds exactly what
/// is sent. What it goes out as is the airlock's to grant.
final class ModelRequestEntryId {
  const ModelRequestEntryId({required this.request});

  /// The [ModelRequestFromPieces] entry.
  final EntryId request;
}

Object? _modelCallToJson(ModelRequestEntryId call) => {
  'request': call.request.hex,
};

ModelRequestEntryId _modelCallFromJson(Object? input, String field) {
  final json = _object(field, input);
  return _at(field, () {
    _exactly(field, json, const {'request'});
    return ModelRequestEntryId(
      request:
          EntryId.parse(json.string('request')) ??
          (throw FormatException('$field.request: not an entry id')),
    );
  });
}

/// What an action would do to the world, typed, so the airlock can decide
/// and write it to the logbook without knowing the action's types: one per
/// [Program].
sealed class Reach {
  const Reach();
}

/// Reads the file at [path], as text or as its exact bytes. Either way it
/// reveals the same file, so a rule granting [path] grants both.
final class Reads extends Reach {
  const Reads(this.path, {this.as = ReadsAs.text});

  final RelativePath path;

  /// Which program reads it, so the logbook names the one that ran.
  final ReadsAs as;
}

/// How a [Reads] reads its file: [ReadFile] or [ReadFileBytes].
enum ReadsAs { text, bytes }

final class Writes extends Reach {
  const Writes(this.file);

  final FileText file;
}

final class Starts extends Reach {
  const Starts(this.program, this.args);

  final ProgramName program;
  final Args args;
}

/// Reaches the world: makes [requests], exactly these, in order, each to its
/// origin as its sign-in.
///
/// Holds every exact request, bodies among them, so the decision is about
/// what will be sent: the airlock decides each request's origin, sign-in
/// and path together, never the origin alone, and grants each one a
/// redirect rule, all of them or none. Never empty and never a GET, since
/// it holds [ChangingRequests].
final class MakesWebRequests extends Reach {
  MakesWebRequests(this.changingRequests);

  final ChangingRequests changingRequests;

  List<ProposedRequest> get requests => changingRequests.requests;
}

/// Reaches the world with an address alone: a GET goes to [origin], as
/// [signIn] or under none when null, and its response's body is kept as
/// [fetch] asks. Its own reach, so a grant to post somewhere is not a grant
/// to fetch from it, or the other way round.
///
/// A null sign-in means no sign-in, never any: a rule granting a site under
/// no sign-in must not match a fetch that has one, or a grant to read a
/// page anonymously would let a trajectory read there as a bot. A rule
/// grants the origin and the sign-in together, never the origin alone.
final class FetchesFromWeb extends Reach {
  const FetchesFromWeb(this.fetch);

  final WebFetch fetch;

  Origin get origin => fetch.origin;
  SignIn? get signIn => fetch.signIn;
  WebPath get path => fetch.path;
}

/// Reaches the world: posts [content] to the conversation the trajectory
/// was started from, and only there. It names no conversation and no
/// sign-in, since the airlock grants the trajectory's own endpoint and the
/// sign-in to reply as, so a grant to reply is never a grant to post
/// anywhere else. Holds the exact text and footer, so the decision is
/// about what will be sent.
final class RepliesToOwnConversation extends Reach {
  const RepliesToOwnConversation(this.content);

  final ReplyContent content;
}

/// Reaches the model: [call] goes out with the texts its
/// [ModelRequestFromPieces] entry holds, as the [CallSettingsGranted] its
/// [Allow] carries.
final class CallsTheModel extends Reach {
  const CallsTheModel(this.call);

  final ModelRequestEntryId call;
}

/// What let an action through.
sealed class AllowedBy {
  const AllowedBy();
}

/// What can let a program start: a row, the person, or the trajectory's
/// makeup ([AllowedByMakeup]).
sealed class AllowedStartBy extends AllowedBy {
  const AllowedStartBy();
}

/// A row of the rules, or the person: what can let through any action but
/// a model call, whose settings say what let it through.
sealed class AllowedByRowOrPerson extends AllowedBy {
  const AllowedByRowOrPerson();
}

/// The makeup recorded in the logbook entry [admission], the one that
/// admitted the trajectory, which names the programs it may start.
final class AllowedByMakeup extends AllowedStartBy {
  const AllowedByMakeup({required this.admission});

  final EntryId admission;

  @override
  bool operator ==(Object other) =>
      other is AllowedByMakeup && other.admission == admission;

  @override
  int get hashCode => admission.hashCode;
}

/// The row named [rule] of the rules version written as [rules].
final class AllowedByRow extends AllowedByRowOrPerson
    implements AllowedStartBy {
  const AllowedByRow(this.rule, {required this.rules});

  final RuleName rule;
  final EntryId rules;

  @override
  bool operator ==(Object other) =>
      other is AllowedByRow && other.rule == rule && other.rules == rules;

  @override
  int get hashCode => Object.hash(rule, rules);
}

/// The starting model of the rules version written as [rules]: granted by
/// whoever wrote the rules, not by a row. Only a model call is allowed by
/// it, through its [CallSettingsGranted].
final class AllowedByStartingModel extends AllowedBy {
  const AllowedByStartingModel({required this.rules});

  final EntryId rules;

  @override
  bool operator ==(Object other) =>
      other is AllowedByStartingModel && other.rules == rules;

  @override
  int get hashCode => rules.hashCode;
}

/// The person said yes.
final class AllowedByPerson extends AllowedByRowOrPerson
    implements AllowedStartBy {
  const AllowedByPerson();

  @override
  bool operator ==(Object other) => other is AllowedByPerson;

  @override
  int get hashCode => (AllowedByPerson).hashCode;
}

/// Why an action was denied.
sealed class DenialReason {
  const DenialReason();

  /// Why, in words, for the model.
  String get why;

  /// Whom it was denied by.
  DecidedBy get by => DecidedBy.rules;
}

/// No row of the rules version written as [rules] covers the action.
final class NoRowCovers extends DenialReason {
  const NoRowCovers({required this.rules});

  final EntryId rules;

  @override
  String get why => 'no rule covers it';
}

/// The row [rule], which allowed an action of this kind in the decision
/// written as [allowedBefore], no longer covers it in the rules version
/// written as [rules].
final class GrantWithdrawn extends DenialReason {
  const GrantWithdrawn(
    this.rule, {
    required this.allowedBefore,
    required this.rules,
  });

  final RuleName rule;
  final EntryId allowedBefore;
  final EntryId rules;

  @override
  String get why => 'rule ${rule.value} no longer covers it';
}

/// The trajectory has no rules version yet, so nothing is allowed.
final class NoRulesEntry extends DenialReason implements ChoiceRefusal {
  const NoRulesEntry();

  @override
  String get why => 'no rules for this trajectory yet';
}

/// The newest rules version, written as [entry], can't be read, so nothing
/// is allowed until a readable one is written.
final class UnreadableRules extends DenialReason implements ChoiceRefusal {
  const UnreadableRules({required this.entry});

  final EntryId entry;

  @override
  String get why => 'the rules can not be read';
}

/// The rules refused it for a reason none of the other cases names, such
/// as a reply with nowhere granted to post to.
final class RefusedByRules extends DenialReason {
  const RefusedByRules(this.why);

  @override
  final String why;
}

/// An earlier action on the trajectory that changed [target] stopped
/// partway, in the outcome written as [previous], so it may have changed
/// [target] already. Nothing else may change [target] on this trajectory
/// until a person allows it.
final class MayHaveRunBefore extends DenialReason {
  const MayHaveRunBefore(this.target, {required this.previous});

  final WhatAnActionChanges target;

  /// The outcome that stopped partway.
  final EntryId previous;

  @override
  String get why =>
      'an earlier action on $target may have run partway, so a person must '
      'allow this one';
}

/// An allow on the trajectory, written as [allow], would change [target]
/// too and has no outcome yet. Ended by that allow's outcome, not by a
/// person: the loop can propose this again once it has one.
final class WaitsOn extends DenialReason {
  const WaitsOn(this.target, {required this.allow});

  final WhatAnActionChanges target;

  /// The allow still in flight.
  final EntryId allow;

  @override
  String get why =>
      'an earlier action on $target has not finished; propose this again '
      'once it has';
}

/// A reply refused because the trajectory's count of hops left is zero.
/// [spentAt] is the entry where the count reached zero: the first entry
/// recording 0 since the count was last above 0. A later entry that
/// inherits 0 doesn't move it, so only a person's stamp, which lifts the
/// count, can lead to a new [spentAt].
final class HopsSpent extends DenialReason {
  const HopsSpent({required this.spentAt});

  final EntryId spentAt;

  @override
  String get why =>
      'no hops left on this conversation; a person must speak before it '
      'replies again';
}

/// The rules allowed it, but what they granted can't be bound to it or
/// sent, so nothing is. Each case's [why] is fixed text: it names nothing
/// from the grant, since the model is told it.
sealed class GrantDoesNotFit extends DenialReason {
  const GrantDoesNotFit();
}

/// No model driver serves [signIn], the sign-in the granted settings go
/// as. [signIn] is kept for the record, never told the model.
final class NoModelDriverForSignIn extends GrantDoesNotFit {
  const NoModelDriverForSignIn(this.signIn);

  final ModelSignInName signIn;

  @override
  String get why => 'no model driver serves the sign-in it would go as';
}

/// A granted redirect rule can't be bound to its request or fetch.
final class RedirectRuleDoesNotFit extends GrantDoesNotFit {
  const RedirectRuleDoesNotFit();

  @override
  String get why => 'a redirect rule can not be granted to its request';
}

/// A granted keep rule can't be paired with what its request or fetch
/// keeps of the body, such as only some fields of a body kept as bytes.
final class KeepRuleDoesNotFit extends GrantDoesNotFit {
  const KeepRuleDoesNotFit();

  @override
  String get why => 'a keep rule can not be granted to its request';
}

/// The reply, as its endpoint's writer drew it, can't be sent to that
/// endpoint, or the writer threw while drawing it.
final class ReplyDoesNotFitEndpoint extends GrantDoesNotFit {
  const ReplyDoesNotFitEndpoint();

  @override
  String get why => 'the reply can not be sent to its endpoint as drawn';
}

/// No driver sends a reply to the trajectory's endpoint.
final class NoDriverForReplyEndpoint extends GrantDoesNotFit {
  const NoDriverForReplyEndpoint();

  @override
  String get why => 'no driver sends a reply to this endpoint';
}

/// What an action changes outside the station: what a trajectory may not
/// change again without a person once an action on it stopped partway.
sealed class WhatAnActionChanges {
  const WhatAnActionChanges();

  /// What [reach] changes, as far as the reach alone says. A read and a
  /// model call change nothing. A start changes its program and, since a
  /// program can change any file, [ChangesAnything]. A reply changes
  /// nothing to block on: a reply is never sealed, so one that posted
  /// partway never stops the next.
  static Set<WhatAnActionChanges> of(Reach reach) => switch (reach) {
    Reads() || CallsTheModel() || RepliesToOwnConversation() => const {},
    Writes(:final file) => {ChangesFileAt(file.path)},
    Starts(:final program) => {
      ChangesThroughProgram(program),
      const ChangesAnything(),
    },
    MakesWebRequests(:final requests) => {
      for (final request in requests) ChangesAtOrigin(request.origin),
    },
    FetchesFromWeb(:final fetch) => {ChangesAtOrigin(fetch.origin)},
  };

  /// Whether this, a target an earlier action may have changed, blocks a
  /// proposed action that would change [proposed]: when they're equal, when
  /// either is [ChangesAnything], or when one is [ChangesAtAnyOrigin] and
  /// the other changes at an origin.
  ///
  /// [ChangesAnything] meets every target both ways: a program's effects
  /// aren't confined, since it can change any file or open any socket, so
  /// a start overlaps every change, earlier or proposed.
  bool blocks(WhatAnActionChanges proposed) => switch ((this, proposed)) {
    (ChangesAnything(), _) || (_, ChangesAnything()) => true,
    (ChangesAtAnyOrigin(), ChangesAtAnyOrigin() || ChangesAtOrigin()) ||
    (ChangesAtOrigin(), ChangesAtAnyOrigin()) => true,
    _ => this == proposed,
  };
}

/// Anything sent to any origin, as a redirect to any public site may reach.
final class ChangesAtAnyOrigin extends WhatAnActionChanges {
  const ChangesAtAnyOrigin();

  @override
  bool operator ==(Object other) => other is ChangesAtAnyOrigin;

  @override
  int get hashCode => (ChangesAtAnyOrigin).hashCode;

  @override
  String toString() => 'any origin';
}

/// Anything at all, as a started program may change.
final class ChangesAnything extends WhatAnActionChanges {
  const ChangesAnything();

  @override
  bool operator ==(Object other) => other is ChangesAnything;

  @override
  int get hashCode => (ChangesAnything).hashCode;

  @override
  String toString() => 'anything';
}

/// Anything sent to [origin]: a GET is not assumed safe to repeat.
final class ChangesAtOrigin extends WhatAnActionChanges {
  const ChangesAtOrigin(this.origin);

  final Origin origin;

  @override
  bool operator ==(Object other) =>
      other is ChangesAtOrigin && other.origin == origin;

  @override
  int get hashCode => origin.hashCode;

  @override
  String toString() => origin.value.toString();
}

/// Whatever starting [program] changes.
final class ChangesThroughProgram extends WhatAnActionChanges {
  const ChangesThroughProgram(this.program);

  final ProgramName program;

  @override
  bool operator ==(Object other) =>
      other is ChangesThroughProgram && other.program == program;

  @override
  int get hashCode => program.hashCode;

  @override
  String toString() => program.value;
}

/// The file at [path], compared by its normal form, which [RelativePath]
/// keeps, so two spellings of one path are one target. A link to it under
/// another path is another target.
final class ChangesFileAt extends WhatAnActionChanges {
  const ChangesFileAt(this.path);

  final RelativePath path;

  @override
  bool operator ==(Object other) =>
      other is ChangesFileAt && other.path == path;

  @override
  int get hashCode => path.hashCode;

  @override
  String toString() => path.value;
}

/// The person refused it, or stopped the trajectory.
final class RefusedByPerson extends DenialReason {
  const RefusedByPerson(this.why);

  @override
  final String why;

  @override
  DecidedBy get by => DecidedBy.person;
}
