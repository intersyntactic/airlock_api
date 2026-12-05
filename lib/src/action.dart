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
        DriverPoolHeadedBody,
        DriverPoolName,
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
part 'waiting_to_start.dart';
part 'model_request.dart';
part 'decision_entry.dart';
part 'reply_requests.dart';
part 'call_settings.dart';
part 'dispatch.dart';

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
  Future<Outcome<O>> propose<I, O>(Program<I, O> program, I input);
}

/// An [Action] of a [Program] taking [I] and giving [O].
///
/// Made only by its program ([Program.run], [Program.runOrFail]), so [I]
/// is the program's own input type. Built from a program and an input side
/// by side, inference would widen [I] to fit both, and a [WriteFile] given a
/// `String` would compile.
final class _Action<I, O, A> extends Action<A> {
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
sealed class Program<I, O> {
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

  /// [input], as [allowed] grants it, carried out by [by]'s method for this
  /// program; null when [by] cannot run it. A web program sends the
  /// requests [allowed] itself holds, each bound to its redirect rule
  /// ([Allow.grantedWeb]), never [input]'s. A model call is handed
  /// [Allow.grantedCall] and a reply [Allow.grantedReply]. Each sends
  /// nothing when [allowed] holds no grant of its kind.
  Future<Outcome<O>>? carriedOutBy(
    CarriesOutEachProgram by,
    I input,
    Allow allowed,
  );

  /// The body of an [ActionProposedByAgentLoop.kind] logbook entry
  /// proposing this program on [input] at [place].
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
  /// [FormatException] naming the field.
  Outcome<O> outcomeFromJson(Object? json) => Outcome.fromJson(
    json,
    (output) => _wire.outputFromJson(output, 'output'),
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
  Future<Outcome<ReadResult>>? carriedOutBy(
    CarriesOutEachProgram by,
    RelativePath path,
    Allow allowed,
  ) => by.readFile(path);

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
  Future<Outcome<BytesReadResult>>? carriedOutBy(
    CarriesOutEachProgram by,
    RelativePath path,
    Allow allowed,
  ) => by.readFileBytes(path);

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
  Future<Outcome<Wrote>>? carriedOutBy(
    CarriesOutEachProgram by,
    FileText file,
    Allow allowed,
  ) => by.writeFile(file);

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
  Future<Outcome<ExecResult>>? carriedOutBy(
    CarriesOutEachProgram by,
    Args args,
    Allow allowed,
  ) => by.runExecutable(program, args);

  @override
  _Wire<Args, ExecResult> get _wire => _Wire(
    {'program': 'start', 'executable': program.value},
    inputToJson: (args) => args.toJson(),
    inputFromJson: _namingField(Args.fromJson),
    outputToJson: (result) => result.toJson(),
    outputFromJson: _namingField(ExecResult.fromJson),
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

/// What a web program's carrying out comes to when its [Allow] holds no
/// grant of that program's kind: nothing is sent.
const _notGranted = NothingRan('the allow grants no web request of this kind');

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
  Future<Outcome<List<WebResponse>>>? carriedOutBy(
    CarriesOutEachProgram by,
    ChangingRequests requests,
    Allow allowed,
  ) => switch (allowed.grantedWeb) {
    GrantedWebRequests(:final requests) => by.makeWebRequests(requests),
    GrantedFetch() || null => Future.value(_notGranted),
  };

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
  Future<Outcome<WebResponse>>? carriedOutBy(
    CarriesOutEachProgram by,
    WebFetch fetch,
    Allow allowed,
  ) => switch (allowed.grantedWeb) {
    GrantedFetch(:final request) => by.fetchFromWeb(request),
    GrantedWebRequests() || null => Future.value(_notGranted),
  };

  @override
  _Wire<WebFetch, WebResponse> get _wire => const _Wire(
    {'program': 'fetch'},
    inputToJson: _webFetchToJson,
    inputFromJson: _webFetchFromJson,
    outputToJson: encodeWebResponse,
    outputFromJson: decodeWebResponse,
  );
}

/// Replies to the conversation the trajectory was started from: posts the
/// [ReplyContent] there and nowhere else, as the sign-in the airlock chose.
///
/// The model gives the content alone. Where it goes and as whom are
/// [Allow.grantedReply]: the endpoint the docking station recorded when it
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
  Future<Outcome<List<PostedMessage>>>? carriedOutBy(
    CarriesOutEachProgram by,
    ReplyContent content,
    Allow allowed,
  ) => switch (allowed.grantedReply) {
    final granted? => by.replyToOwnConversation(granted),
    null => Future.value(
      const NothingRan('the allow grants no reply endpoint'),
    ),
  };

  @override
  _Wire<ReplyContent, List<PostedMessage>> get _wire => const _Wire(
    {'program': 'reply-to-own-conversation'},
    inputToJson: encodeReplyContent,
    inputFromJson: decodeReplyContent,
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
/// sign-in, model or effort: the airlock allows it as
/// [Allow.toCallTheModel], with the settings the person's newest allowed
/// choice names, or the rules' starting model when there is none.
///
/// Once allowed, the airlock reads the [ModelRequestFromPieces] and each of
/// its pieces from this trajectory's own chain, joins each text, checks it
/// against its sha256, and hands the driver exactly those texts. Any piece
/// missing, on another chain, or not joining to its hash refuses the call
/// before the driver is reached. The whole [ModelReply] is the outcome,
/// written once.
final class AskTheModel extends Program<ModelRequestEntryId, ModelReply> {
  const AskTheModel();

  @override
  String get name => 'model';

  @override
  Reach reachOf(ModelRequestEntryId call) => CallsTheModel(call);

  @override
  Future<Outcome<ModelReply>>? carriedOutBy(
    CarriesOutEachProgram by,
    ModelRequestEntryId call,
    Allow allowed,
  ) => switch (allowed.grantedCall) {
    final granted? => by.askTheModel(call, granted),
    null => Future.value(const NothingRan('the allow grants no call settings')),
  };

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

/// What the airlock decided about one action.
sealed class Decision {
  const Decision({this.reliedOn = const []});

  /// The logbook entries the airlock read to decide, beyond the rules: what
  /// held for the trajectory at that moment, such as the lease of the bot it
  /// may post as. Empty when the rules alone decided.
  final List<EntryId> reliedOn;
}

/// What an allowed web action is granted: each exact request it sends,
/// bound to the one redirect rule it may follow. Made only with the reach
/// it grants, by [Allow.toMakeWebRequests] or [Allow.toFetch], so it can't
/// be paired with any other requests.
sealed class GrantedWeb {
  const GrantedWeb();

  /// The reach this was made from, whose requests it lets out.
  Reach get reach;

  /// Each request this lets out, in order.
  List<GrantedRequest> get requests;
}

/// A [MakesWebRequests]' requests, each bound to its own redirect rule.
final class GrantedWebRequests extends GrantedWeb {
  GrantedWebRequests._(this.reach, List<GrantedRequest> requests)
    : requests = List.unmodifiable(requests);

  @override
  final MakesWebRequests reach;

  @override
  final List<GrantedRequest> requests;
}

/// A [FetchesFromWeb]' GET, bound to its redirect rule.
final class GrantedFetch extends GrantedWeb {
  const GrantedFetch._(this.reach, this.request);

  @override
  final FetchesFromWeb reach;

  final GrantedRequest request;

  @override
  List<GrantedRequest> get requests => [request];
}

/// [reach]'s requests, each bound to the rule [ruleFor] gives it; null when
/// [GrantedRequest.under] refuses one.
GrantedWebRequests? _grantedWebRequests(
  MakesWebRequests reach,
  RedirectRule Function(ProposedRequest request) ruleFor,
) {
  final granted = <GrantedRequest>[];
  for (final request in reach.requests) {
    final bound = GrantedRequest.under(request, ruleFor(request));
    if (bound == null) return null;
    granted.add(bound);
  }
  return GrantedWebRequests._(reach, granted);
}

/// [reach]'s GET bound to [rule]; null when [GrantedRequest.under] refuses.
GrantedFetch? _grantedFetch(FetchesFromWeb reach, RedirectRule rule) =>
    switch (GrantedRequest.under(reach.fetch.asRequest, rule)) {
      final bound? => GrantedFetch._(reach, bound),
      null => null,
    };

/// A driver may carry the action out.
///
/// Every allow is [addressedTo] one pool of drivers, until an instant: the
/// logbook lets only that pool take it, and only before then. There is no
/// allow without an address, since an action no driver may take is denied.
///
/// An allowed web action holds [grantedWeb]: its own exact requests, each
/// bound to its redirect rule, which are what is sent. Every other allowed
/// action holds none.
final class Allow extends Decision {
  const Allow._web(
    GrantedWeb this.grantedWeb, {
    required this.addressedTo,
    required AllowedByRowOrPerson? this.by,
    super.reliedOn,
  }) : grantedReply = null,
       grantedCall = null;

  /// An allowed [MakesWebRequests], each of [reach]'s requests granted the
  /// redirect rule [ruleFor] gives it; null when a rule can't be granted
  /// to its request ([GrantedRequest.under] refuses it).
  static Allow? toMakeWebRequests(
    MakesWebRequests reach, {
    required AllowHead addressedTo,
    required AllowedByRowOrPerson? by,
    List<EntryId> reliedOn = const [],
    required RedirectRule Function(ProposedRequest request) ruleFor,
  }) => switch (_grantedWebRequests(reach, ruleFor)) {
    final granted? => Allow._web(
      granted,
      addressedTo: addressedTo,
      by: by,
      reliedOn: reliedOn,
    ),
    null => null,
  };

  /// An allowed [FetchesFromWeb], its GET granted [rule]; null when [rule]
  /// can't be granted to it.
  static Allow? toFetch(
    FetchesFromWeb reach, {
    required AllowHead addressedTo,
    required AllowedByRowOrPerson? by,
    List<EntryId> reliedOn = const [],
    required RedirectRule rule,
  }) => switch (_grantedFetch(reach, rule)) {
    final granted? => Allow._web(
      granted,
      addressedTo: addressedTo,
      by: by,
      reliedOn: reliedOn,
    ),
    null => null,
  };

  /// An allowed action granted no web request. A web action allowed this
  /// way sends nothing.
  const Allow.withNoWebRequests({
    required this.addressedTo,
    required AllowedByRowOrPerson? this.by,
    super.reliedOn,
  }) : grantedWeb = null,
       grantedReply = null,
       grantedCall = null;

  /// An allowed [RepliesToOwnConversation], granted the trajectory's own
  /// endpoint [to] to post to, as [asSignIn].
  Allow.toReplyTo(
    GrantedReply this.grantedReply, {
    required this.addressedTo,
    required AllowedByRow this.by,
    super.reliedOn,
  }) : grantedWeb = null,
       grantedCall = null;

  /// An allowed [CallsTheModel], going out as [call] grants. Whom it was
  /// allowed by is read from [call], so the two can't disagree.
  Allow.toCallTheModel(
    CallSettingsGranted call, {
    required this.addressedTo,
    super.reliedOn,
  }) : grantedWeb = null,
       grantedReply = null,
       grantedCall = call,
       by = call.allowedBy;

  /// The pool of drivers that may take this allow, and the last instant,
  /// by the logbook's clock, a take is accepted: the head the logbook reads
  /// from the decision entry.
  final AllowHead addressedTo;

  /// What an allowed [RepliesToOwnConversation] sends, where and as whom:
  /// drawn when it was decided, to the endpoint the docking station
  /// recorded for the trajectory, never one the proposal names. Null for
  /// every other reach, and a reply allowed without one is refused before
  /// anything is sent.
  final GrantedReply? grantedReply;

  /// The sign-in, model and effort an allowed [CallsTheModel] goes out as,
  /// and why: the proposal names none of them. Null for every other reach,
  /// and a model call allowed without one is refused before the driver is
  /// reached.
  final CallSettingsGranted? grantedCall;

  /// What let it through, so the logbook can say which row of which rules
  /// version allowed it, or that the person said yes; null when no rule
  /// governs this reach, such as a read or write bounded only by the file
  /// driver's root.
  final AllowedBy? by;

  /// The exact requests an allowed web action sends, each bound to its
  /// redirect rule. Null for every other action, and for a web action
  /// allowed without one, which sends nothing.
  final GrantedWeb? grantedWeb;
}

/// What let an action through.
sealed class AllowedBy {
  const AllowedBy();
}

/// A row of the rules, or the person: what can let through any action but
/// a model call, which only [Allow.toCallTheModel] allows.
sealed class AllowedByRowOrPerson extends AllowedBy {
  const AllowedByRowOrPerson();
}

/// The row named [rule] of the rules version written as [rules].
final class AllowedByRow extends AllowedByRowOrPerson {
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
/// it, and only through [Allow.toCallTheModel].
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
final class AllowedByPerson extends AllowedByRowOrPerson {
  const AllowedByPerson();

  @override
  bool operator ==(Object other) => other is AllowedByPerson;

  @override
  int get hashCode => (AllowedByPerson).hashCode;
}

/// No driver carries the action out, because of [reason]; its continuation
/// is handed [NothingRan] with [why].
final class Deny extends Decision {
  const Deny(this.reason, {super.reliedOn});

  final DenialReason reason;

  /// Why, in words, for the model.
  String get why => reason.why;

  /// Whom it was denied by.
  DecidedBy get by => reason.by;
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

/// What an action changes outside the station: what a trajectory may not
/// change again without a person once an action on it stopped partway.
sealed class WhatAnActionChanges {
  const WhatAnActionChanges();

  /// What [reach] changes. A read and a model call change nothing. A reply
  /// is left out: whether a partly posted reply stops further replies is
  /// not decided.
  static Set<WhatAnActionChanges> of(Reach reach) => switch (reach) {
    Reads() || CallsTheModel() || RepliesToOwnConversation() => const {},
    Writes(:final file) => {ChangesFileAt(file.path)},
    Starts(:final program) => {ChangesThroughProgram(program)},
    MakesWebRequests(:final requests) => {
      for (final request in requests) ChangesAtOrigin(request.origin),
    },
    FetchesFromWeb(:final fetch) => {ChangesAtOrigin(fetch.origin)},
  };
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

/// The file at [path], compared by its text: a link to it under another
/// path is another target.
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

/// What the airlock decided about an action that would do [reach], on the
/// trajectory named [trajectoryId], at [place] in a step, before any driver
/// is reached. With no result written after it, the logbook shows the
/// action was cut short.
///
/// [place] is of type [P], which the agent loop supplies, since it knows
/// where in its trajectory it is, and the airlock writes; nothing here computes
/// one.
final class AirlockDecisionOnAction<P> {
  /// The decision on [reach]. An allowed web action's reach is the one its
  /// [Allow.grantedWeb] was made from, and [reach] is not read, so the
  /// logbook records exactly the requests that are sent.
  AirlockDecisionOnAction(
    this.trajectoryId,
    this.place,
    Reach reach,
    this.decision, {
    required this.proposed,
  }) : reach = switch (decision) {
         Allow(grantedWeb: final granted?) => granted.reach,
         Allow() || Deny() => reach,
       };

  /// The kind of the logbook entry the airlock keeps it as.
  static const kind = 'airlock-decision-on-action';

  /// This decision as the body of its logbook entry, its place written by
  /// [placeToJson]:
  ///
  /// - the [DecisionBody] the logbook reads: [proposed] as the parent line,
  ///   then, for an [Allow], its [Allow.addressedTo] pool and valid-until
  ///   lines, written only by is_logbook_format;
  /// - one line for a person, `<trajectory>@<place> <what> -> <answer>` as
  ///   one JSON string, so a newline in it is escaped, never lost, and the
  ///   line can't begin as a pool line;
  /// - one line of JSON: the reach, as the program and input that make it,
  ///   and what the allow grants. A driver sends only the grant
  ///   ([Allow.grantedWeb], [Allow.grantedReply], [Allow.grantedCall]),
  ///   never the reach: for a reply the reach still holds the proposal's
  ///   content, which the grant was drawn from.
  Uint8List toEntryBody(Object? Function(P place) placeToJson) {
    final placeJson = placeToJson(place);
    return DecisionBody(
      ObjectId.parse(proposed.hex)!,
      switch (decision) {
        Allow(:final addressedTo) => addressedTo,
        Deny() => DenyHead.deny,
      },
      utf8.encode(
        '${_lineForPeople(trajectoryId, jsonEncode(placeJson), reach, decision)}\n'
        '${jsonEncode({'trajectory': trajectoryId.hex, 'place': placeJson, 'reach': _reachToJson(reach), 'decision': _decisionToJson(decision)})}\n',
      ),
    ).encode();
  }

  /// [body] read back as [toEntryBody] wrote it, its place read by
  /// [placeFromJson], null for one that is not a place. The head is read
  /// only by is_logbook_format's [DecisionBody.parse]; after it come
  /// exactly the person's line and the JSON line. Each part is checked as
  /// its type's `parse` checks it; throws a [FormatException] naming the
  /// part.
  static AirlockDecisionOnAction<P> fromEntryBody<P>(
    Uint8List body,
    P? Function(Object? json) placeFromJson, [
    String field = 'decided',
  ]) {
    final parsed =
        DecisionBody.parse(body) ??
        (throw FormatException('$field: not a decision entry body'));
    final lines = switch (utf8.decode(parsed.rest, allowMalformed: false)) {
      final text when text.endsWith('\n') =>
        text.substring(0, text.length - 1).split('\n'),
      _ => throw FormatException('$field: its last line has no newline'),
    };
    if (lines.length != 2) {
      throw FormatException(
        '$field: not one line for a person and one of JSON after the head',
      );
    }
    return _at(field, () {
      final json = JsonObject.decode(lines[1]);
      _exactly(field, json, const {'trajectory', 'place', 'reach', 'decision'});
      final reach = _reachFromJson(json.object('reach'), '$field.reach');
      return AirlockDecisionOnAction(
        TrajectoryId.parse(json.string('trajectory')) ??
            (throw FormatException('$field.trajectory: not a trajectory')),
        placeFromJson(json.raw('place')) ??
            (throw FormatException('$field.place: not a place')),
        reach,
        _decisionFromJson(
          json.object('decision'),
          reach,
          parsed.head,
          '$field.decision',
        ),
        proposed: EntryId.parse(parsed.proposal.hex)!,
      );
    });
  }

  final TrajectoryId trajectoryId;
  final P place;
  final Reach reach;
  final Decision decision;

  /// The [ActionProposedByAgentLoop] logbook entry that asked for the
  /// action.
  final EntryId proposed;
}
