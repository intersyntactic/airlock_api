# is_airlock_api

**Retired.** 0.43.0 is the last release, and no r4 build may depend on it.
Don't move it to new dependency versions; move what uses it to the packages
its contents went to:

| What | Now in |
|---|---|
| Actions (`Action<O>`, `ReadAction`, `RunAction`…, `CarriesOutEachAction`) | `is_action_vocabulary` |
| The proposal and model-request entries | `is_agent_loop_entries` |
| A tool's result (`NeedsAction`), `CarriesOutActions` | `is_tool_call_handler` |
| Rulings and what an action changes (`Reach` is gone) | `is_flight_rules` |
| The outcome entry and its reader | `is_outcome_vocabulary` |
| Driver-process bodies (`UnitRun`, `TakeNonce`…) | `is_driver_unit_take_loop` |
| Post requests, `GrantToPost` | `is_conversation_vocabulary` |
| The decision and call-settings entries, `readForDriver` | `is_flight_director_entries` |

What follows describes 0.43.0.

The airlock's contract: types and their JSON, nothing that carries an
action out. Tools describe actions; the agent loop proposes each one
through the logbook; the airlock (`is_airlock`) decides it, writes its
decision to the logbook, and has a driver carry it out.

What an action takes and gives back, and the drivers that carry it out, are
each action's own vocabulary's (files, programs, web requests, the model).
Joining an `is_tool_definition_vocabulary` definition to what a tool does is
`is_tool`'s.

```dart
final dart = Executable.parse('dart')!;

/// Writes [file], then formats it.
Result<ExecResult> writeAndFormat(FileText file) => Program.write.runOrFail(
  file,
  then: (wrote) =>
      dart.runOrFail(Args(['format', file.path.value]), then: Done.new),
);

// `proposer` is the agent loop's: it writes each proposal to the logbook
// and waits for the outcome the airlock writes back.
var result = writeAndFormat(file);
while (result is Action<ExecResult>) {
  result = await result.next(proposer);
}
```

## A result

- `Result<A>`: what a tool returns for a call, where `A` is its output type.
  `Action` (do this, then hand what happened to the continuation),
  `Done(value)` (the answer), or `Failed(why)` (it couldn't). `Failed` is a
  `Result<Never>`, so one fits every tool. A tool may take several actions,
  with ordinary logic between them; each is decided on its own.
- `result.map(f)`: the same result with its answer, once there is one, given
  to `f`. It proposes nothing: an action's continuation is extended.
- `action.next(proposer)`: the action proposed through a
  `ProposesActions`, and the result it leads to. `ProposesActions` has one
  method, `propose(program, input)`, giving the action's `Outcome`. The
  agent loop implements it over the logbook; a test can implement it
  directly.

## An action

- `Program`: a closed set, `ReadFile` (`Program.read`), `ReadFileBytes`
  (`Program.readBytes`), `WriteFile` (`Program.write`), `Executable` (a
  `ProgramName`, with plain `Args`), `FetchFromWeb` (`Program.fetch`),
  `MakeWebRequests` (`Program.makeWebRequests`), `AskTheModel`
  (`Program.askTheModel`) and `ReplyToOwnConversation`
  (`Program.replyToOwnConversation`).
- `Action<A>`: a program, its input and the continuation, all private. Made
  only by its program (`program.run(input, then:)`, `program.runOrFail`), so
  its input is the program's own type.
- `program.reachOf(input)`: what the input would do to the world, which the
  airlock decides and the logbook keeps: `Reads(path, as:)`,
  `Writes(file)`, `Starts(program, args)`, `FetchesFromWeb(fetch)`,
  `MakesWebRequests(requests)`, `CallsTheModel(call)` or
  `RepliesToOwnConversation(content)`.
- `CarriesOutEachProgram`: one method per program, each given that
  program's own input type (a web program's requests bound to their
  redirect rules), returning null when the machine cannot run it.
  `program.carriedOutBy(by, input, allowed)` calls the program's own method, so
  whoever carries programs out (the airlock, over its drivers) never casts,
  and a new program is a new method there that the compiler asks for.

## The web

- `FetchFromWeb` (proposed as `fetch`) takes a `WebFetch`: an origin, a
  `WebPath`, a sign-in, and what of the response to keep (is_web_request_vocabulary's
  `BodyToKeep`). A proposal carrying a body or headers is rejected, not
  stripped.
- `MakeWebRequests` (proposed as `make-web-requests`) takes the exact
  requests a tool built, as `ChangingRequests`: at least one, none a GET,
  no headers, and a body only with its content type. Any key a request
  doesn't carry, a redirect rule named by the tool included, is rejected
  when the proposal is read.
- An `Allow` for either comes from the airlock's ruling, `GrantWebRequests`
  (a rule for each request) or `GrantFetch`, given to `decided`. It holds
  that proposal's own requests, each bound to two rules
  (is_web_request_vocabulary's `GrantedRequest`): a `RedirectRule` (follow
  none, stay under an address prefix, or one hop to another https site) and
  a `ResponseBodyRule`, `keeps`, which every ruling must choose: the body
  as the request's `BodyToKeep` asks (`KeepsWholeBody`), or only the named
  fields of a JSON body (`KeepsJsonFields`). A keep rule the request's
  `BodyToKeep` can't pair with is denied as `KeepRuleDoesNotFit`.
- Carrying either out sends the requests the `Allow` holds, and the
  airlock's driver methods take only `GrantedRequest`s. An `Allow` with no
  grant of that program's kind sends nothing.

## A reply

- `ReplyToOwnConversation` (proposed as `reply-to-own-conversation`) takes
  a `ReplyContent` alone: the model names no conversation and no sign-in.
  Its reach, `RepliesToOwnConversation(content)`, holds the text and footer
  exactly.
- `Allow.toReplyTo(endpoint, asSignIn:, by:)` grants the `ReplyEndpoint`
  the docking station recorded for the trajectory and the sign-in a reply
  to it goes as, kept in the decision entry as `grantedReply`, under the
  row (`AllowedByRow`) that let it. Its outcome is a
  list of `PostedMessage`s.

## A model call

- The loop writes what it will send to the logbook first: each text as a
  `ModelRequestPiece` entry (kind `model-request-piece`, `{"text"}`), then
  a `ModelRequestFromPieces` (kind `model-request`) naming them:
  `systemPrompt` and `request`, each a `TextFromPieces` (its pieces in
  order and the sha256 of its UTF-8 bytes), and `builtFrom`, the messages they
  were drawn from. `TextFromPieces.join` checks the joined text against its
  hash.
- `AskTheModel` (proposed as `model`) takes a `ModelRequestEntryId`: the
  `ModelRequestFromPieces` entry, and nothing else. The loop names no
  sign-in, model or effort.
- To allow it, the airlock reads the request and its pieces from the
  trajectory's own chain and hands their bytes, as the logbook stores
  them, to `GrantModelCall(settings, entries:)`. Deciding checks them
  against the call with `ModelRequestAsRead.of`, naming each entry by the
  sha256 of its bytes, never by an id passed in. An entry missing, of
  another kind, or unreadable, or a text not matching its sha256, denies
  the call with a `ModelRequestNotAsNamed`, which names entry ids, never
  what they hold. Entries the request doesn't name are ignored.
- `AllowedModelCall` holds the checked `ModelRequestAsRead`. Its head lists
  the request, then the system prompt's pieces, then the request's, each
  once, as its `reads`: the only entries its driver may read. Every other
  allow reads none. Its `granted` is what the call goes out as, a
  `CallSettingsGranted`, kept as `granted`:
  - `CallGoesAsStartingModel`: no one has chosen, so it goes as the rules'
    starting model, at the model's own default effort.
  - `CallGoesAsChoice`: it goes as the person's newest allowed choice, at
    exactly the effort they chose.
  - `CallGoesAsStartingModelAfterWithdrawal`: the choice's row no longer
    covers it, so it goes as the starting model, and the record names the
    choice withdrawn.

  The airlock never fills in an effort level.
- `AirlockAllowedCallSettingsChoice` (kind
  `airlock-allowed-call-settings-choice`): the airlock's decision that a
  person may choose these settings, at this effort, under a row of a rules
  version. It answers the docking station's settings choice.
- `AirlockRefusedCallSettingsChoice` (kind
  `airlock-refused-call-settings-choice`): the airlock's decision that a
  settings choice is refused, naming the choice it answers and a
  `ChoiceRefusal`: `ChooserIsOnNoList`, `NoRowLetsPersonChoose`,
  `NoRulesEntry` or `UnreadableRules`. A refused choice changes no call;
  the entry is there so the person can be told why. It is a kind of its
  own, so reading the newest allowed choice never picks up a refusal.
- `AirlockWithdrewCallSettingsChoice` (kind
  `airlock-withdrew-call-settings-choice`): the airlock's record that an
  allowed choice is no longer covered by the rules, naming the choice
  withdrawn, the rules version, and the starting model calls fall back to.
  It is written once, at the first model call that finds the choice
  withdrawn, so the person is told once.

Each of these three rulings can start a step of the agent loop's with no
model call, only a reply that tells the person, at `ProposedForTheReply`.

## Decisions

- A `Decision` is `Allow` or `Deny(reason)`.
  - `Allow.by` is what let it through: an `AllowedByRow` (a row of a rules
    version), `AllowedByStartingModel` or `AllowedByPerson`. It's null when
    no rule governs the reach.
  - `Deny.reason` is a `DenialReason`. It is a sealed class, so its cases
    are the list of reasons: a `switch` over it must name every one, and
    the compiler says when a case is added. `Deny.why` is its words for
    the model, and `Deny.by` is the `DecidedBy`.
  `reliedOn` names the logbook entries the airlock read to decide beyond
  the rules.
- `AirlockDecisionOnAction.toEntryBody()`: a decision of every reach as the
  logbook holds it (kind `airlock-decision-on-action`), its reach written
  as the program and input that make it, naming the proposal it answers.
  A driver reads one back with `AirlockDecisionOnAction.readForDriver`,
  and the airlock with `AirlockDecisionEntry.readFromHistory`.

## Between the agent loop and the airlock

The logbook is the only channel between them: the airlock has no door of
its own.

- `program.proposal(input, at: place)`: the body of an
  `action-proposed-by-agent-loop` logbook entry. It names no trajectory:
  the airlock takes the path from the chain the entry is on, which only the
  path's loop user writes.
- `ActionProposedByAgentLoop.read(body)` gives an
  `ActionProposedByAgentLoop` or `Rejected(why)`, checking every part as
  its type's own `parse` does. `proposal.open(<I, O>(program, input) => …)`
  hands back the program and its input with their types matched.
- `PlaceInTrajectory`, sealed: `ProposedForTheModelCall(step)`, written
  `[step, "model-call"]`; `ProposedForAnIntent(step, intent, action)`,
  written `[step, intent, action]`; or `ProposedForTheReply(step, action)`,
  written `[step, "reply", action]`, in that order within a step. A step is
  one model call and what it caused, counted across the trajectory. `parse`
  gives null for anything else.
- A result (kind `outcome-of-proposed-action`, body
  `{"proposed": <hex>, "result": <outcome>}`): `program.outcomeToJson`
  writes the outcome and `program.outcomeFromJson` reads it back;
  `outcomeOfProposedActionToJson(proposed, resultAsJson)` writes the body,
  and `readOutcomeOfProposedAction(body)` reads one back as
  `(proposed:, result:)`, or null. An outcome always extends a decision.
- A refusal (kind `airlock-decision-on-action`, deny head, body line
  `{"undecided": <why>}`): `AirlockRefusalOfUndecidedEntry`, the airlock's
  deny on an entry it did not decide. It is made only by
  `NotAProposalToDecide.refused()`,
  `ProposalToDecide.refusedAsDecidingFailed()`, or
  `AirlockRefusalOfUndecidedEntry.onTrajectoryNeverDecided(storedRequest,
  because)`, and its `outcomeToJson()` is the outcome that extends it.
  `AirlockDecisionEntry.readFromHistory(body)` reads back either a decision
  or a refusal.
- The OS users trajectory_runner hands each path, `LoopUser` and `Suit`, live
  in is_pool_user_vocabulary; this package doesn't name them.

## What this package holds

Types and their JSON. Two tests hold it there: one reads every directive's
URI from Dart's parse tree and allows only the vocabularies; the other finds every `async` function body in `lib` and
allows none, since waiting on something is carrying an action out.
