# Changelog

## 0.43.0

Breaking: moves to is_web_request_vocabulary ^0.11.0. A reply is read by
its writer's `CreationReadingRule`, which its grant records, and a program
is proposed and decided under `run`, no longer `start`. Move to `^0.43.0`
together with is_web_request_vocabulary.

- `WritesReplyRequests` and `WritesPinnedBodyReplyRequests` give a
  `readingRule` in place of `posted(WebResponse)`. The rule says which
  answers are a refusal that posted nothing and where a response names the
  message; this package names no service's codes.
- `GrantedReplyUnderWebAddress.of` and `GrantedReplyWithPinnedBody.of` take
  the rule, record it as `readingRule`, and grant each request
  `rule.keeps`, only the JSON fields the rule reads, in place of the whole
  body. A Teams writer's requests must keep their body as text
  (`keep: BodyToKeep.text`), or the reply is denied as
  `ReplyDoesNotFitEndpoint`.
- Each of those grants has `outcomeOf(sent)`: what the requests posted, as
  the rule reads their outcomes, each id a `PostedMessage` at the granted
  endpoint. An id that can't be one was still posted, so it stops the
  outcome partway, named in `why` when printable, keeping the messages
  read before it. A pinned-body reply's id must be all ASCII letters,
  digits, `.`, `_` or `-`; a Teams id may hold `:`.
- The logbook records the rule in a reply's grant as `readingRule`, and a
  recorded reply without one, or with one that doesn't read, is refused.
- A program is proposed as `{"program": "run", "executable": …}`, and an
  allow to run one is recorded under `run`. `start` is no longer read.

## 0.42.1

Moves to is_logbook_format ^0.9.0. Nothing in this package's API changes:
the logbook types it uses (`AllowHead`, `DecisionBody`, `DriverHeadedBody`
and `Kind`'s statics) keep their API across 0.6 to 0.9. `DriverHeadedBody`
now keeps an unmodifiable copy of the bytes after its driver line, and the
line and number readers moved inside is_logbook_format unchanged.

## 0.42.0

Breaking: moves to is_web_request_vocabulary ^0.10.0, whose types this
package's API carries. Move to `^0.42.0` together with it.

- Web request fields in a proposal or a recorded allow are read by
  is_web_request_vocabulary 0.10's decoders, from the field's own entry, so
  a refusal names the whole path from the logbook entry down to the field
  inside the rule (`decided.decision.fetch.keeps.rule`). Refusal wording
  changes with it: a request carrying a key its decoder doesn't read is now
  `not limited to the fields its decoder reads`.
- A granted `jsonFields` keep rule can carry `morePages: true`. A body kept
  under it then holds `@morePages`: true when the response's top object
  holds a non-empty `@odata.nextLink`, false when it holds none. The link
  itself is never kept.
- A response body can be `tooLargeToRecord`: a 2xx body the driver received
  whole and left out so the outcome fits one logbook write. The request ran,
  so it is not `StoppedPartway`.
- A response's `status` and a position in a JSON path read a whole number
  written as a decimal (`404.0`, `1.0`). `"404"` and `404.5` are still
  refused.

## 0.41.1

Moves to is_outcome_vocabulary ^0.4.0, with is_file_request_vocabulary
^0.6.1, is_model_vocabulary ^0.7.1, is_program_request_vocabulary ^0.4.1 and
is_web_request_vocabulary ^0.8.1, which moved with it.

- A `NothingRan` or `StoppedPartway` outcome can carry an optional
  `whatWouldFixIt`: `wait`, `changeSetup` or `changeRequest`. Any other value
  is refused. A reader on 0.41.0 refuses an outcome that has the key.
- `runOrFail` still reduces an outcome to `Failed(why)`, so the hint is not
  passed on; a tool that wants it uses `run`.

## 0.41.0

Breaking: moves to is_conversation_vocabulary ^0.11.0, whose types this
package's API carries. Move to `^0.41.0` together with it.

- A reply endpoint, posted message or reply content read back from the
  logbook is refused in is_conversation_vocabulary 0.11's wording. The
  refusal still starts at this package's own field
  (`<field>.to.addressPrefix.origin`), and names a sender's keys by
  position, never by the key.
- An address in an external system whose source isn't one of
  `AddressSource`'s (`teams`, `slack`, `whatsapp`, `whatsapp-linked`,
  `github`) no longer reads, so a reply endpoint naming one is refused.
- `README.md` points at the sealed `DenialReason` for the list of deny
  reasons, and doc references no longer dangle.

## 0.40.0

Breaking. An allowed model call lists the entries its driver may read,
checked before it is allowed, and a reply can be refused when its
trajectory's hops are spent. Moves to is_logbook_format ^0.6.0,
is_conversation_vocabulary ^0.10.0 and is_web_request_vocabulary ^0.8.0.

- Every allow's head carries `reads` (is_logbook_format 0.6.0), from the
  new `Allow.reads`: for an `AllowedModelCall`, the request entry, then
  the system prompt's pieces, then the request's, each once; for every
  other allow, none. The head ends with an empty line. A model allow
  read back whose head doesn't read its request first, or another allow
  whose head reads anything, is refused.
- `ModelRequestAsRead.of(call, stored)` checks a model call's entries,
  each the bytes the logbook stores (`<kind>`, `<previous>`, then the
  body), as the airlock read them from the call's own trajectory (it
  names no trajectory). It names each entry by the sha256 of its bytes,
  never by an id passed in, and ignores entries the request doesn't
  name. It gives either a `ModelRequestAsRead`, holding the pieces each
  once, or a `ModelRequestNotAsNamed` naming the first entry that failed
  (bytes that don't split into kind, previous and body, or aren't UTF-8,
  are unreadable):
  `ModelRequestEntryMissing`, `ModelRequestEntryOfWrongKind`,
  `ModelRequestEntryUnreadable`, or `ModelRequestTextDoesNotMatchHash`
  with which `TextOfModelRequest` it was. Each is a `DenialReason` with
  fixed words, naming ids only, written as
  `{"modelRequestEntryMissing": {"entry": <hex>}}` and so on, and
  `{"modelRequestTextDoesNotMatchHash": {"entry": <hex>, "text":
  "systemPrompt" | "request"}}`.
- `GrantModelCall(settings, entries:)` takes the stored bytes, and
  deciding checks them against the call it decides, so an allow is only
  ever made from entries checked against its own call. Nothing outside
  this package can make an allow from a `ModelRequestAsRead`; one read
  back from a decision is as the airlock recorded it.
  `AllowedModelCall.request` holds it; `call` is now a getter.
- `HopsSpent(spentAt:)`: a reply refused because the trajectory's count
  of hops left is zero. `spentAt` is the entry where the count reached
  zero, the first entry recording 0 since it was last above 0; a later
  entry that inherits 0 doesn't move it. Written as
  `{"hopsSpent": {"spentAt": <hex>}}`.
- New cases of the sealed `DenialReason` (`HopsSpent` and the
  `ModelRequestNotAsNamed` family) and of is_logbook_format's
  `WriteRefusal` stop a switch over every case compiling until it names
  them.

## 0.39.0

Breaking. The airlock can deny an entry it did not decide, so the outcome
answering that entry extends a decision, as is_logbook 0.9.0 and later
require. An outcome with no previous entry is refused there.

- `AirlockRefusalOfUndecidedEntry`: a deny head on the refused entry, then
  one JSON line holding only `undecided`, kept under
  `AirlockDecisionOnAction.kind`. It is made only from what the airlock
  read:
  - `NotAProposalToDecide.refused()`;
  - `ProposalToDecide.refusedAsDecidingFailed()`, whose words are fixed,
    so what threw never reaches the loop;
  - `AirlockRefusalOfUndecidedEntry.onTrajectoryNeverDecided(storedRequest,
    TrajectoryNeverDecided)`, which names the entry by the hash of its
    stored bytes.

  Its `outcomeToJson()` is the body of the outcome that extends it.
- `proposalRejectedToJson` is gone: it wrote an outcome with no decision
  before it, which the logbook refuses.
- `AirlockDecisionOnAction.readFromHistory` is now
  `AirlockDecisionEntry.readFromHistory`, which returns either an
  `AirlockDecisionOnAction` or an `AirlockRefusalOfUndecidedEntry`.
  `readForDriver` reads a refusal as `NotForThisDriver`.
- A module's reply writer that throws while deciding is a recorded deny
  (`ReplyDoesNotFitEndpoint`), not a throw out of `decided`.

## 0.38.0

- is_conversation_vocabulary ^0.9.0: printing a `ReplyText` or a
  `GrantedReplyKey` shows how long it is, never what it says, so a
  dependent that logs a granted reply's pieces no longer logs their text.
  The wire is unchanged: reply bodies and the logbook still carry the text.

## 0.37.0

Breaking. No refusal repeats text it read: each names where the bad value
was and what was wanted, as is_web_address_vocabulary and checked_json
already do. The wire is unchanged.

- `WaitingToStart` is gone; import it from is_trajectory_runner_api.
- An unknown case is `<field>: not a case`, without its name:
  `decided.decision: not a case: remove` is now
  `decided.decision: not a case`. An unknown case holding something other
  than an object used to be refused by a path that named it
  (`decided.decision.<case>: not an object`); it is now `not a case` too.
- An unknown program is `not a program`, without its name, from
  `ProgramWithInput.read` and in a reach (`decided.decision.reach.program:
  not a program`).
- A key nothing expects is `<field>: carries a key not expected here`,
  without naming it, as is_web_request_vocabulary words it:
  `input: unexpected (headers)` is now
  `input: carries a key not expected here`.
- A null is looked for only under the keys a case has, so an unexpected
  key holding null is refused as unexpected rather than as
  `<field>.<key>: null`. A null under a key the case has still reads
  `<field>.<key>: null`.
- An allow under a driver of the wrong kind is
  `<field>: addressed to a driver not of its kind`, without the driver's
  name: `decided.decision.write: addressed to web-driver, which is not a
  driver of its kind` is now
  `decided.decision.write: addressed to a driver not of its kind`.
- An allow's `reliedOn` is read after its keys are checked, so an
  unexpected key is refused before a bad entry id beside it.

## 0.36.0

is_web_request_vocabulary ^0.7.0, is_web_address_vocabulary ^0.3.0 and
is_conversation_vocabulary ^0.8.0, the versions the checked_json 0.6
generation locks. Nothing changes in this package's API or on the wire.

- A dependent that reads origins or web paths itself moves to
  is_web_address_vocabulary ^0.3.0 with this release: its decoders take a
  `JsonValue` and no field name.
- A refused origin or web path still reads `<field>: not <what>` and
  carries nothing of the refused value.

## 0.35.0

Breaking, wire included: checked_json ^0.6.0 and every package below it
that moved with it (is_shapes ^0.8.0, is_outcome_vocabulary ^0.3.0,
is_file_request_vocabulary ^0.6.0, is_model_vocabulary ^0.7.0,
is_program_request_vocabulary ^0.4.0, is_conversation_vocabulary ^0.7.0,
is_web_request_vocabulary ^0.6.0).

- Nothing is re-exported. Import checked_json, is_shapes,
  is_logbook_format and is_content_id yourself for `JsonObject`,
  `JsonFieldException`, `ObjectId`, `AllowHead`, `DriverName`, `ActorId`,
  `DecidedBy`, `EntryId`, `PersonName`, `RuleName` and `TrajectoryId`.
- A program's output type is non-null: `Program<I, O extends Object>`,
  and so `Allow`, `ProgramWithInput` and `ProposesActions.propose`.
  Every program's output already was.
- `Program.outcomeFromJson` takes a `JsonValue`: decode the entry with
  `JsonValue.decode`, which refuses a key named twice. A bad output is
  refused under the field it was read from, `output` or `done`; a bad
  `done` used to be refused as `output`. `readOutcomeOfProposedAction`'s
  `result` is that `JsonValue`, so a refusal names `result.output`.
- A web grant keeps only what its rule lets through of the response body.
  `GrantFetch` takes a required `keeps`, and `GrantWebRequests.ruleFor`
  returns one with each rule: `KeepsWholeBody()` does what every grant did
  before, and `KeepsJsonFields` keeps only the named fields of a JSON text
  body. A keep rule that can't pair with what the request keeps is denied
  as the new `KeepRuleDoesNotFit`. Replies keep the whole body.
- On the wire: a web-request or fetch allow carries `keeps` beside
  `redirects`, and is refused without it; a deny can be
  `keepRuleDoesNotFit`. From is_outcome_vocabulary, a stopped-partway
  outcome whose finished steps are unknown has no `done`, never a `done`
  of null. From is_web_address_vocabulary, `RedirectsTo`'s sites are
  `HttpsOrigin`s.

## 0.34.0

Breaking, wire included: is_logbook_format ^0.5.0, which calls a pool a
driver, a pool member a driver unit, and one run of a unit a driver
process. No old name or line is read, and no alias is kept.

- `DriverPool` is `Driver`, and its cases `FilePool`, `ProgramPool`,
  `WebPool` and `ModelPool` are `FileDriver`, `ProgramDriver`,
  `WebDriver` and `ModelDriver`. Every allow's `pool` is `driver`.
- `programPoolOf`, `filePoolOf` and `modelPoolOf` are `programDriverOf`,
  `fileDriverOf` and `modelDriverOf`; `suitOfProgramPool` and
  `suitOfFilePool` are `suitOfProgramDriver` and `suitOfFileDriver`.
- `DriverPoolServing` is `DriverProcessServing`, with cases
  `ProgramDriverProcessServing` (was `ProgramPoolServing`) and
  `OtherDriverProcessServing` (was `PoolServing`). `DriverPoolStopped` is
  `DriverProcessStopped`. Each one's `pool` is `driver`.
- `ReadForDriverPool`, `ForThisPool`, `NotForThisPool` and
  `readForDriverPool` are `ReadForDriver`, `ForThisDriver`,
  `NotForThisDriver` and `readForDriver`.
- On the wire, from is_logbook_format: an allow's head line and a serving
  or stopped entry's first line are `driver <name>`, not `pool <name>`,
  and those entries' kinds are `driver-process-serving` and
  `driver-process-stopped`. `UnitRun`, systemd's id for one run, and the
  driver name `web-driver` are unchanged.
- is_sign_in_vocabulary ^0.1.4: a refused sign-in or bot pool no longer
  repeats the refused value in its `FormatException`.

## 0.33.0

Breaking: is_conversation_vocabulary ^0.6.0, whose types are in this
package's API, so a package on 0.32.0 can't share a pinned reply endpoint
or source message id with one on 0.33.0.

- A pinned reply endpoint always has a text field: `PinnedBodyFields`
  has no `pinningOnly`, and its record without a `textField` is refused.
  `GrantedReplyWithPinnedBody.of` is null only when there are no pieces.
- `SourceMessageId.parse` accepts only 1 to 512 printable ASCII
  characters other than space.

## 0.32.0

Breaking, wire included. An allow holds what it was decided for, one case
per kind of program, and the decision entry is what a driver runs.

- `Decision` is a `Deny` or a sealed `Allow<O>`: `AllowedRead`,
  `AllowedReadBytes`, `AllowedWrite`, `AllowedStart`, `AllowedWebRequests`,
  `AllowedFetch`, `AllowedModelCall` and `AllowedReply`. Each has
  `carryOut(CarriesOutEachProgram)` and `outcomeToJson`. Deleted: every
  public `Allow` constructor and factory, `withNoWebRequests`, the nullable
  grant slots, `Program.carriedOutBy`, the public `AirlockDecisionOnAction`
  constructor and its `reach`. `AirlockDecisionOnAction` is no longer
  generic: its place is a `PlaceInTrajectory`.
- Deciding: `ProposalToDecide.read(storedRequest, trajectory)` reads the
  logbook's stored request (header and body) and names it `ObjectId.of`
  those bytes. `decided` takes one callback per kind, each returning a
  ruling with no payload (`GrantRead`, `GrantWrite`, `GrantStart`,
  `GrantWebRequests`, `GrantFetch`, `GrantModelCall`, `GrantReply`, or
  `Refuse` with its `reliedOn`), and builds every allow and deny from the
  proposal's own action and the `TrajectoryOnRecord` (id, suit, and the
  reply endpoint with its writer).
- Pools are typed: `DriverPool` is a `FilePool(suit)`, `ProgramPool(suit)`,
  `WebPool.web` (`web-driver`: web requests, fetches and replies) or
  `ModelPool`, from a deployment map from sign-in to model pool that
  `decided` takes as `modelPoolOf`. Each case fixes its kind of pool.
- Two readers replace `fromEntryBody`: `readForDriverPool(body, pool)`
  requires the driver's pool and gives `ForThisPool` with the allow, or
  `NotForThisPool` for a deny or another pool's allow, throwing only for
  malformed bytes; `readFromHistory(body)`, for the airlock, gives every
  decision.
- New denial reasons: `WaitsOn` (an overlapping allow is in flight; propose
  again later) and the sealed `GrantDoesNotFit` (the rules allowed what
  can't be bound or sent): `NoModelDriverForSignIn` (the sign-in kept for
  the record, never in `why`), `RedirectRuleDoesNotFit`,
  `ReplyDoesNotFitEndpoint` and `NoDriverForReplyEndpoint`, each with fixed
  `why` text.
- Blocking: `decided` takes `Blocked`, a set of `StoppedPartwayAt` and
  `InFlight` entries, one per entry. A partial run gives `MayHaveRunBefore`,
  then an allow in flight gives `WaitsOn`, each naming the blocking entry's
  target. `changesOf(Decision)` counts every origin a redirect rule can
  reach (`ChangesAtAnyOrigin` for any public site). A start also changes
  `ChangesAnything`, which meets every target both ways, since a program's
  effects aren't confined. A reply changes nothing to block on.
- The cost of that: once a program start has stopped partway, it blocks
  every change on the trajectory except a reply, and a partial write or web
  change blocks every program start, until a person clears it.
- A start may be allowed by `AllowedByMakeup`, naming the admission entry.
- The decision entry's JSON line is `{"trajectory", "place", "decision"}`.
  An allow's `decision` is one key naming its case; a deny's holds its
  reach, why and `reliedOn`. Web and fetch write each request with its own
  redirect rule and row.

## 0.31.0

Breaking, wire included: on the web_address 0.2 line, with
is_web_address_vocabulary ^0.2.0, is_web_request_vocabulary ^0.5.0 (was
^0.1.1; a `to` redirect rule now names a set of https sites, on the wire
a sorted list), is_conversation_vocabulary ^0.5.0, is_outcome_vocabulary ^0.2.0,
is_model_vocabulary ^0.6.0, is_program_request_vocabulary ^0.3.0,
is_file_request_vocabulary ^0.5.0, is_relative_path_vocabulary ^0.2.1,
is_shapes ^0.7.1 and is_sign_in_vocabulary ^0.1.3. New:
is_logbook_format ^0.3.0 and is_pool_user_vocabulary ^0.2.0.

The airlock dispatches through the logbook (step A, its types):

- Every `Allow` is `addressedTo` an `AllowHead` (is_logbook_format's, and
  re-exported with `DriverPoolName`): the driver pool that may take it and
  the last instant a take is accepted. Every allowing constructor
  requires it.
- A decision is written as its entry body, not JSON:
  `AirlockDecisionOnAction.toEntryBody` / `fromEntryBody` replace
  `toJson` / `fromJson`. The body is is_logbook_format's `DecisionBody`
  head (the proposal as the parent line; an allow's pool and valid-until
  lines), then exactly one line of JSON, which begins `{` and so never
  reads as a pool line. The head alone says allow or deny; the JSON holds
  no `allow` and no `proposed`, and a JSON line of the wrong shape for its
  head, a second line, or bytes that aren't UTF-8 are refused.
- A reply's allow holds what it sends: `Allow.toReplyTo` takes a sealed
  `GrantedReply`, `GrantedReplyUnderWebAddress` (the writer's drawn
  requests, each sent as the granted sign-in and bound to stay under the
  endpoint's prefix), `GrantedReplyWithPinnedBody` (the drawn text, each
  piece one POST of `replyBody`, following no redirect) or
  `GrantedReplyThroughDriver` (the pieces). Each is made only by its
  `of`, and the logbook keeps what was drawn.
  `CarriesOutEachProgram.replyToOwnConversation` takes only the grant.
- `WhyAnUntakenAllowEnded` (`closed`, `expired`): the only two ways the
  airlock ends an allow no driver took, as `NothingRan` with that text.
- A pool's liveness: `DriverPoolServing` (sealed: `PoolServing`, and
  `ProgramPoolServing` with a suit's installed programs) and
  `DriverPoolStopped`, each written by `toEntryBody` as
  is_logbook_format's `DriverPoolHeadedBody` (the pool line, the only
  place the pool is written) and one line of JSON, and read by
  `fromEntryBody`.
  `UnitRun` is systemd's `INVOCATION_ID`; `ServiceResult` is a known
  systemd result or an unrecognised one kept as given. `programPoolOf`,
  `suitOfProgramPool` and `filePoolOf` name a suit's pools in one place.

- `ModelCallNamingRequestEntry` is `ModelRequestEntryId`: it holds only
  the id of the `ModelRequestFromPieces` logbook entry. Its JSON is
  unchanged.
- `WritesPinnedBodyReplyRequests` writes no request: its `draw` returns
  the text of each message, a `List<ReplyText>`, and the airlock builds
  each POST with the endpoint's `PinnedBodyFields.replyBody`, its pins and
  that text and nothing else. It no longer implements
  `WritesReplyRequests`, which is now only for a `RepliesUnderWebAddress`
  endpoint, so a writer that drafts a pinned-body request doesn't compile.
- The outcome of each file and program action is written by its type's
  own `toJson` and read by its `fromJson`, and an outcome by
  `Outcome.toJson` and `Outcome.fromJson`.
- A decision entry's `grantedRedirects` may hold web_request 0.3's
  `RedirectsToAnyPublicSite` (`{"rule": "toAnyPublicSite"}`): up to five
  redirects to any public http(s) site, never with a sign-in, and never a
  hop to a local-network address.
- A `MakeWebRequests` proposal's requests carry no headers: a body is a
  `RequestBody`, text with its `ContentType`. The airlock's own header
  check is gone, since the vocabulary can't build or read a header.
  A request naming a redirect rule, headers, or any key it doesn't carry
  is rejected when the proposal is read.
- `Allow.grantedPathPrefixes` is gone. An allowed web action holds
  `Allow.grantedWeb`, a sealed `GrantedWeb`: `GrantedWebRequests` or
  `GrantedFetch`, the action's own requests each bound to its
  `RedirectRule` (`FollowsNoRedirect`, `RedirectsStayUnder` an
  `AddressPrefix`, `RedirectsTo` one https origin, or
  `RedirectsToAnyPublicSite`). It is made only from
  the reach it grants: `Allow.toMakeWebRequests(reach, ruleFor: ...)`,
  which asks for each request's rule, or `Allow.toFetch(reach, rule: ...)`.
  Each returns null when `GrantedRequest.under` refuses a rule for its
  request. The general `Allow(grantedPathPrefixes: ...)` constructor is
  gone.
- The decision entry writes the rules as `grantedRedirects`, one per
  request of the reach beside it, and reading one back binds them to that
  reach's requests: a count that doesn't match, a rule `under` refuses, or
  rules on a reach with no web request are refused.
- `Allow.withNoPaths` is now `Allow.withNoWebRequests`.
- `Program.carriedOutBy` takes the `Allow` too. A web program sends the
  requests the `Allow` holds, never its input's, and
  `CarriesOutEachProgram.makeWebRequests` / `fetchFromWeb` take only
  `GrantedRequest`s. An `Allow` with no grant of that program's kind sends
  nothing: the outcome is `NothingRan`.
- A model call and a reply are handed their grant the same way.
  `CarriesOutEachProgram.askTheModel` takes the `Allow.grantedCall` it
  goes out as, and `replyToOwnConversation` takes the `Allow.grantedReply`
  endpoint and sign-in it posts to, so a driver can't send either without
  one. An `Allow` that holds none answers `NothingRan` without reaching
  the driver.
- `MayHaveRunBefore(target, previous:)`, a new `DenialReason`: an earlier
  action that changed `target` stopped partway, in the outcome `previous`,
  so nothing may change `target` again on that trajectory without a
  person. `target` is a sealed `WhatAnActionChanges`: `ChangesAtOrigin`,
  `ChangesThroughProgram` or `ChangesFileAt` (compared by path text).
  `WhatAnActionChanges.of(reach)` says what a reach changes: nothing for a
  read, a model call or a reply. On the wire it is
  `{"mayHaveRunBefore": {"target": {"origin" | "program" | "file": ...},
  "previous": <id>}}`.
- `MakeWebRequests`' input and the `MakesWebRequests` reach hold
  `ChangingRequests`: never empty and never a GET, made by
  `ChangingRequests.of`, which returns null otherwise.
- `WritesReplyRequests.draw` still returns `ProposedRequest`s, so a reply
  writer under a web address builds them with `ProposedRequest.change`
  and a `RequestBody`, and no headers.
- `WebResponse` is the vocabulary's sealed type, so a fetch's or a
  request's output reads back as `SuccessfulResponse`,
  `RedirectNotFollowedResponse` or `UnsuccessfulResponse`.

What any earlier version recorded that this one doesn't read: a decision
with `grantedPathPrefixes`; a `make-web-requests` proposal (its requests
carry `headers` and a bare body); and the outcome of any `fetch` or
`make-web-requests` (a 0.1 web response has no `outcome` field); an origin
web_address 0.2's stricter `Origin.parse` refuses, such as a trailing-dot
or non-ASCII domain or a non-decimal port; and a pinned-body reply
endpoint in conversation 0.3's form, before `textField`. A logbook
is read by the versions that wrote it, so a running logbook doesn't cross
this release. A `fetch` proposal is still written to the same bytes.

## 0.30.0

Breaking only for code that names `LoopUser` or `Suit`; no wire format
changed.

- `LoopUser` and `Suit` are gone from this package. They live, unchanged,
  in is_pool_user_vocabulary ^0.1.0: a program that names them depends on
  it directly.

## 0.29.1

- `AirlockWithdrewCallSettingsChoice`, kind
  `airlock-withdrew-call-settings-choice`: the airlock's record that an
  allowed choice no longer covers its trajectory, naming the choice
  withdrawn, the rules version and the starting model calls fall back to.
  Written once, at the first model call that finds it withdrawn.
- A step may be an airlock ruling on a settings choice with no model call,
  only the reply that tells the person. `PlaceInTrajectory` already allowed
  a reply place at such a step; the docs now say so.

## 0.29.0

Breaking only in what it resolves with; no type or wire format changed.

- checked_json ^0.5.0 (was ^0.4.0), is_shapes ^0.7.0 (was ^0.6.1),
  is_conversation_vocabulary ^0.3.3 and is_model_vocabulary ^0.5.1. A build
  gets one version of each, so a program on is_airlock_api 0.29 needs every
  other package it uses on checked_json 0.5 and is_shapes 0.7 too.
- The tests make made-up ids with `package:is_shapes/testing.dart`, since
  is_shapes 0.7.0 removes `EntryId.of` and `TrajectoryId.of`.

## 0.28.1

- `AirlockRefusedCallSettingsChoice`, kind
  `airlock-refused-call-settings-choice`: the airlock's decision that a
  settings choice is refused, so the person can be told why. It names the
  choice it answers, the chooser, and a sealed `ChoiceRefusal`:
  `ChooserIsOnNoList(rules:)`, `NoRowLetsPersonChoose(person, rules:)`,
  `NoRulesEntry` or `UnreadableRules`, the last two shared with
  `DenialReason`. Read back strictly, like every recorded decision.

## 0.28.0

Breaking: live rules. Call settings bind, and every decision names the
row and rules version behind it. Decisions written by 0.27.0 don't read
back, so it ships into a fresh logbook.

- `ModelCallNamingRequestEntry` names only its `request`. The loop no
  longer sends a sign-in or model, and a proposal that names either is
  refused.
- `Allow.toCallTheModel(CallSettingsGranted)`, kept as `grantedCall`:
  `CallGoesAsStartingModel`, `CallGoesAsChoice` (at exactly the effort
  chosen) or `CallGoesAsStartingModelAfterWithdrawal`. The airlock never
  fills in an effort level, so a call under the starting model, which
  names none, goes at the model's own default.
- `AirlockAllowedCallSettingsChoice`, kind
  `airlock-allowed-call-settings-choice`: the airlock's decision that a
  person may choose settings at an effort. `effortChosen` is never null.
- `Allow.by` is an `AllowedBy`: `AllowedByRow(rule, rules:)`,
  `AllowedByStartingModel(rules:)` or `AllowedByPerson`, in place of
  `DecidedBy`. `Allow` and `Allow.withNoPaths` take only an
  `AllowedByRowOrPerson`, since only a model call is allowed by the
  starting model. `Allow.toReplyTo` takes the `AllowedByRow` that let the
  reply.
- `Deny(reason)` takes a `DenialReason`: `NoRowCovers`, `GrantWithdrawn`,
  `NoRulesEntry`, `UnreadableRules`, `RefusedByRules` or
  `RefusedByPerson`. `Deny.why` and `Deny.by` are read from it.
- A recorded decision is read strictly: a key it doesn't know is refused,
  and so is a case that carries no value written as an object.
- On `is_shapes` ^0.6.1, and exports `ActorId`, `PersonName` and
  `RuleName`.

## 0.27.0

Breaking: on `is_conversation_vocabulary` ^0.3.0, whose types this
package's API carries (`ReplyEndpoint`, `PostedMessage`, `ReplyContent`).

- A recorded `Allow.grantedReply` reads back the vocabulary's new
  `RepliesThroughDriverToAddress`, and a reply's posted messages read
  back `PostedThroughDriverToAddress`. A `switch` over `ReplyEndpoint`
  needs the first as an arm, and one over `PostedMessage` needs the
  second. `origin`, `admitsAddress` and `redirectsStayUnder` are now on
  `WebReplyEndpoint`.
- `WritesReplyRequests<E>` takes only a `WebReplyEndpoint`, since only
  that kind has an address a web request can go to. A reply a driver
  sends is written by `WritesReplyContentForDriver`.
- `WritesReplyContentForDriver.draw`'s doc says an over-limit footer is
  split like the text.

## 0.26.2

- `ProgramWithInput.read(program, input, executable:)`: a program and its
  input JSON read as the airlock reads a proposal's, giving a typed
  `ProgramWithInput` that writes its own proposal, or
  `NotAProgramWithInput` with why. So an agent loop can check what a tool
  built before writing it. `ActionProposedByAgentLoop.read` is built on
  it, so the two can't disagree. What it accepts is unchanged; a proposal
  bad in both place and input is now refused for its input.

## 0.26.1

- `WritesReplyContentForDriver`: the writer for a reply a driver sends,
  such as a WhatsApp linked device. It draws only the pieces of text, as
  `ReplyText`s in send order, never an address; the airlock attaches the
  one it granted. An empty draw is refused as `NothingRan`.
- On `is_web_request_vocabulary` ^0.1.1, whose decoder refuses a header
  named twice in any case. Under 0.1.0, a proposed request could carry
  `Content-Type` and `content-type` both, and both passed the
  `content-type`-only check.
- `LoopUser.parse` and `Suit.parse` return null for a number too long for
  an int, rather than throwing.
- Docs name `is_tool_definition_vocabulary`, not the retired
  `is_tools_api`.

## 0.26.0

Breaking: off `is_effects`, which is broken up, and onto the vocabulary
of each action. The JSON of every type is unchanged.

- Depends on `is_outcome_vocabulary`, `is_relative_path_vocabulary`,
  `is_file_request_vocabulary`, `is_program_request_vocabulary` and
  `is_web_request_vocabulary` ^0.1.0, `is_model_vocabulary` ^0.5.0 and
  `is_sign_in_vocabulary` ^0.1.2, in place of `is_effects`. The types this
  API hands over (`Outcome`, `ProposedRequest`, `WebResponse`,
  `BodyToKeep`, `RelativePath`, `ExecResult` and the rest) now come from
  those packages, so a dependent imports them from there too.
- `ModelCall` is now `ModelCallNamingRequestEntry`: is_model_vocabulary
  0.5.0 has its own `ModelCall`, the envelope sent to a model driver with
  the request text inline. This one names the request's logbook entry.
  Its JSON is unchanged.

## 0.25.0

Breaking: new dependency ranges, and one reply-writer interface in place of
two.

- On `checked_json` ^0.4.0, `is_model_vocabulary` ^0.4.0, `is_effects`
  ^0.19.0 and `is_conversation_vocabulary` ^0.2.0. A `JsonObject` in this
  API is now checked_json 0.4.0's, which nothing can change.
- `WritesReplyRequests<E extends ReplyEndpoint>` replaces
  `WritesSlackReplyRequests` and `WritesWebAddressReplyRequests`, since
  the vocabulary's endpoints no longer name a chat service. `posted`
  returns a `ServerAssignedMessageId` for every kind. A Teams writer is a
  `WritesReplyRequests<RepliesUnderWebAddress>`.
- `WritesPinnedBodyReplyRequests` is a writer for
  `RepliesWithPinnedBodyFields`, such as Slack's or WhatsApp's. It names
  the `addresses` it writes to, so the airlock can pick a writer by the
  endpoint's address and refuse two writers that claim the same one.

## 0.24.0

- `WritesSlackReplyRequests` and `WritesWebAddressReplyRequests` move here
  from `is_reply_requests_api`, unchanged, and that package is retired. The
  airlock calls them and the Slack and Teams modules implement them, so
  they are the airlock's interface. Breaking only for a package that
  imports both: drop `is_reply_requests_api` and import these from here.

## 0.23.0

Breaking: new dependency ranges. The types and their JSON are unchanged.

- On `checked_json` ^0.3.0, `is_model_vocabulary` ^0.3.0 and `is_effects`
  ^0.18.0. Reading a proposal or an outcome now refuses text that names a
  key twice in one object, or holds an integer past 2^53 - 1, where it used
  to keep the last value.
- The reply types come from `is_conversation_vocabulary` ^0.1.0, which
  replaces `is_conversation_reply_vocabulary`. The types are the same.

## 0.22.0

Breaking, in Dart only; nothing changes on the wire.

- `PlaceInTrajectory.turn` is now `step`, and so is the first parameter of
  `ProposedForTheModelCall.at`, `ProposedForAnIntent.at` and
  `ProposedForTheReply.at`. A step is one model call and what it caused,
  counted across the trajectory. A turn, a user's message through to its
  final reply, may take several steps, and a place never counts turns. A
  place is still written `[n, "model-call"]`, `[n, intent, action]` or
  `[n, "reply", action]`.
- Docs: what `ModelRequestFromPieces.builtFrom` names are messages, not
  turns; a tool's actions come from its propose expressions.

## 0.21.0

Breaking: the package holds types and their JSON only. Carrying an action
out moves to the packages that do it.

- To `is_airlock`: `Trajectory` (deciding, writing to the logbook, running
  the driver, writing the result), each program's dispatch to its driver,
  the web request and reply checks, the model request read from the
  logbook, `DecidesActionsAndWritesToTheLogbook` and `Underway`.
- To the agent loop: the logbook proposer (`Crux.forIntent`,
  `forTheModelCall`, `forTheReply`) and `ProposesActionsThroughTheLogbook`.
- `Crux` is now the interface `ProposesActions`, with one method,
  `propose(program, input)`; `action.next` takes one.
- New: `CarriesOutEachProgram`, one method per program, and
  `program.carriedOutBy(by, input)`, so the airlock carries a program out
  with its own input type and no cast.
- New: `program.reachOf(input)`, `program.proposal(input, at:)`,
  `program.outcomeToJson` / `outcomeFromJson`, and
  `ActionProposedByAgentLoop.open`.
- No longer depends on `is_reply_requests_api`.
- Reply types come from `is_conversation_reply_vocabulary` ^0.1.0, the
  renamed `is_reply_vocabulary` (same types).
- A test fails on any `async` function in `lib`.

## 0.20.0

Breaking, through is_effects ^0.17.0, which drops the reply drivers: a
reply is now drawn by the module that owns its system and sent through the
ordinary web driver, which knows nothing of Slack or Teams.

- `ReplyToOwnConversation` takes a `ReplyContent` (text and an optional
  footer, is_reply_vocabulary ^0.2.1), and `RepliesToOwnConversation` holds
  it.
- `Allow.toReplyTo(endpoint, asSignIn:)` grants the sign-in a reply goes
  as, chosen by the airlock, along with the endpoint. `Allow.grantedReply`
  replaces `grantedReplyEndpoint`, and the decision entry writes
  `grantedReply: {"to", "asSignIn"}`.
- `Trajectory` takes the modules' writers, `slackReplies` and
  `webAddressReplies` (is_reply_requests_api ^0.1.0). The reply draws with
  the writer, refuses before sending if any request leaves the endpoint's
  address or names a sign-in, sends each as the granted sign-in through
  `CarriesOutWebRequests`, and reads what posted with the writer.

## 0.19.0

Breaking, through is_effects ^0.16.0: `Reach` has a new case, so an
exhaustive switch over it needs one more arm.

- `ReplyToOwnConversation` (`Program.replyToOwnConversation`, proposed as
  `reply-to-own-conversation`) posts a `ReplyText` to the conversation the
  trajectory was started from. Its reach is `RepliesToOwnConversation`.
- `Allow.toReplyTo(endpoint)` grants it the trajectory's own
  `ReplyEndpoint`, kept in the decision entry as `grantedReplyEndpoint`;
  every other `Allow` has none. A decision read back with both path
  prefixes and a reply endpoint is refused.
- A reply driver returns its server's ids only; each `PostedMessage` is
  made from the granted endpoint, so the logbook's conversation is the
  grant's.
- Depends on is_model_vocabulary, is_reply_vocabulary,
  is_sign_in_vocabulary and is_web_address_vocabulary directly, since
  is_effects 0.16.0 re-exports none of them. Neither does this package: a
  caller that names their types depends on them itself.

## 0.18.1

- A driver that throws no longer leaves a decision with no result, which
  reads the same as the airlock crashing. Its result is written as
  `StoppedPartway` with `done` null, since it may have reached the world
  first, and the throw still ends the call.

## 0.18.0

Breaking, through is_effects ^0.15.0, which splits `Refused` by whether
the world changed: `NothingRan(why)` or `StoppedPartway(why, done)`.

- `runOrRefusal` is now `runOrFail`. A tool fails unless the program ran to
  the end; one that stopped partway says so in its failure.
- A denied action, one this machine has no driver for, and a model request
  whose entries are missing or malformed are `NothingRan`.
- `MakeWebRequests` is `NothingRan` only when its first request never went
  out. After that it is `StoppedPartway`, its `done` the response to each
  request that finished, a non-2xx one included. A request that went out
  with no response is named in `why`, never in `done`.
- A rejected proposal's result is written as `nothingRan`.
- `Allow.by` is `DecidedBy?`, required but nullable: null means no rule
  governs the reach, such as a read or write bounded only by the file
  driver's root, so the logbook no longer says "rules" when none exist. It
  is left out of the decision entry when null. `Deny.by` stays required,
  and a denial read back without one is refused. `by` moved from
  `Decision` onto `Allow` and `Deny`.
- `ModelRequest` is now `ModelRequestFromPieces`, so it no longer shares a
  name with is_model_vocabulary's `ModelRequest`, which is what the joined
  request text holds. Its logbook kind stays `model-request`.

## 0.17.0

Breaking, through is_effects ^0.14.0, which splits `Request` into
`ProposedRequest` and `GrantedRequest`.

- `MakeWebRequests` takes `ProposedRequest`s, read and written with
  `decodeProposedRequest` and `encodeProposedRequest`, which refuse a
  `grantedPathPrefix`.
- `Allow` names `grantedPathPrefixes`, required: one per request of a
  `MakesWebRequests`, in order, and one for a `FetchesFromWeb`.
  `Allow.withNoPaths` is for every other reach.
- A web action reaches its driver only as `GrantedRequest`s built under
  those prefixes, so a redirect on the same site stays where the rule
  granted. Allowed with the wrong number of prefixes, or under one that
  doesn't cover its path, it is refused and nothing is sent.
- The decision entry writes `grantedPathPrefixes` and leaves it out when
  empty, so a decision that grants no path keeps its bytes.

## 0.16.0

Breaking, through is_effects ^0.13.0, whose types this API names.

- `Executable.parse` refuses a name with `/`, a NUL, or `.` or `..` alone,
  since a program is named, never located. `WebPath.parse` refuses a path
  the URI parser would rewrite. A proposal carrying either is rejected.
- A dependent can now take is_effects 0.13 alongside this package, for
  its `PathPrefix`, `AddressPrefix` and `Request.grantedPathPrefix`.
- A proposal's request that names a `grantedPathPrefix` is rejected: only
  a grant gives one, never the tool.

## 0.15.0

Breaking. The airlock knows no module: the tool on the other side of a
proposal builds what it sends, and the airlock decides where it may go.

- `MakeWebRequests` (`Program.makeWebRequests`, proposed as
  `make-web-requests`) replaces `AnswerEvent`. Its input is the exact
  `Request`s the tool built, in is_effects's codec; its reach is
  `MakesWebRequests(requests)`. The airlock grants each request's
  origin, sign-in and path together, all or none, so the path prefix a
  rule grants is what keeps a reply in its own conversation. It checks
  where a body goes, never what it says. At the boundary, a GET (a fetch),
  any header but `content-type`, and an empty list are refused. Sent in
  order; the first failure stops the rest.
- Removed: `AnswerEvent`, `Answer`, `ReplyToEvent`, `TrajectoryOpened`,
  `RefusalNoticeToEvent`, `AnswersEvent`, and
  `DecidesAndRecordsActions.replyRequests`, `trajectoryOpenedRequests` and
  `refusalNoticeRequests`. An airlock no longer picks a module or builds
  a request, so it never reads what strangers sent. A tool tells a person
  why an action was refused by building that message itself.
- With nothing left to build before deciding, a reach is always what its
  input says; the "refused build is a Deny" path is gone.
- The chain of entries is the logbook, never "the record", and the airlock
  writes to it. Renamed, with no old names kept:
  `ProposesActionsThroughTheRecord` → `ProposesActionsThroughTheLogbook`;
  `DecidesAndRecordsActions` → `DecidesActionsAndWritesToTheLogbook`, with
  `recordDecision` → `writeDecision`, `recordResult` → `writeResult` and
  `recordedOn` → `entryOn`; `RecordedText` → `TextFromPieces`. The docs
  and README say "the logbook" and "entry" throughout. Entry kinds are
  unchanged.
- `PlaceInTrajectory` is sealed: `ProposedForTheModelCall(turn)`, written
  `[turn, "model-call"]`; `ProposedForAnIntent(turn, intent, action)`,
  written `[turn, intent, action]`; or `ProposedForTheReply(turn, action)`,
  written `[turn, "reply", action]`, in that order within a turn. A place is
  fixed by where an action sits in the model's reply, never by the order
  things ran in, so two tools running at once can no longer swap places
  across a restart. 0.14's `[turn, step]` is not a place. `Crux.through` is
  gone: `Crux.forTheModelCall(link, turn:)` carries exactly one action, and
  `Crux.forIntent(link, turn:, intent:)` and `Crux.forTheReply(link,
  turn:)` number theirs. A reply has several actions because the message
  is built by a program on the box (such as a `teams-message` app, run by
  name through the program driver) and then sent exactly as built, so the
  airlock never holds a module's code.
- README: the example and the trajectory section no longer show
  `Trajectory.at`, which 0.14.0 removed.

## 0.14.0

Breaking. An action reaches a trajectory's drivers only through the
record: the airlock service has no crux of its own.

- `Trajectory.at(place)` is removed. It proposed actions inside the
  airlock service's own process, with no `ActionProposedByAgentLoop`
  logbook entry for the decision to answer. No production code called it.
  `Crux.through(link, turn:)` is the only crux, and the airlock service
  decides only what `Trajectory.consider` hands it from the record.
- `AirlockDecisionOnAction.proposed` is a required `EntryId`, never null:
  every decision names the proposal it answers. `fromJson` refuses a
  decision without one, as 0.13 wrote for an action proposed in-process.
- `DecidesAndRecordsActions.replyRequests(trajectory, place, respondsTo,
  reply)` and `trajectoryOpenedRequests(trajectory, place)` take the place
  the answer was proposed at, so the module that builds its requests can
  show it (a Teams card prints "turn N"). It is the loop's claim; the
  airlock checks nothing about it.
- `RefusalNoticeToEvent(respondsTo:, refusal:)` (proposed as
  `{"answer": "refusal-notice", …}`) answers an event with the notice that
  an action was refused, and why, so the person who sent it decides what to
  do. `refusal` names an outcome of a proposal on this trajectory whose
  result is `Refused`; an outcome that ran is refused, so what an action
  gave back never leaves as a notice. The module builds its requests
  through the new `DecidesAndRecordsActions.refusalNoticeRequests(
  trajectory, place, respondsTo, why)`, given only the recorded reason.
- `DecidesAndRecordsActions.recordResult` always keeps an
  `outcome-of-proposed-action` logbook entry; there is no decision without
  a proposal to answer.
- Tests that drove a trajectory with `.at` drive it through
  `Crux.through` with an in-memory `ProposesActionsThroughTheRecord`
  instead, which calls `Trajectory.consider` for each proposal it is
  written.

## 0.13.1

- `ActionProposedByAgentLoop.reach`: what a proposal read back proposes to
  do, as far as its input alone says, so a loop can tell its own
  `AnswersEvent(answer: TrajectoryOpened())` from a reply in its history.
  An `AnswersEvent`'s requests are empty here; they are built when it is
  decided.

## 0.13.0

Breaking, for the agent loop and the airlock alike. The airlock knows no
chat: nothing here builds or checks a Teams body any more.

- `AnswerEvent` (`Program.answerEvent`, proposed as `answer`) replaces
  `MakeWebRequest`. It answers an event admitted to the mission with an
  `Answer`: `ReplyToEvent(respondsTo:, reply:)` or `TrajectoryOpened()`.
  The airlock builds the requests first, reaching nothing, then decides
  one reach holding every exact request, `AnswersEvent(answer, requests)`,
  and sends them in order, stopping at the first that fails:
  `Refused('sent k of n: …')`. A build that cannot be made is decided as
  `Deny(why)` with no requests.
- `DecidesAndRecordsActions` gains `replyRequests(trajectory, respondsTo,
  reply)` and `trajectoryOpenedRequests(trajectory)`: the airlock checks
  the admission, picks the module and the sign-in, and the module builds
  the requests (is_effects's `BuildsRequestsAnsweringEvents`).
- Removed: `MakeWebRequest`, `WebRequest`, `MakesWebRequest`,
  `Projection` (with `teamsMessageFromModelReply` and
  `trajectoryOpenCard`), `trajectoryOpenCardBody`, and
  `AirlockDecisionOnWebRequest` with its entry kind. Every decision is an
  `AirlockDecisionOnAction`; an `AnswersEvent`'s requests are written in it
  with is_effects's `encodeRequest`, exact bodies included.
- `FetchFromWeb` (`Program.fetch`, proposed as `fetch`): a GET with no body
  or headers, taking a `WebFetch` (origin, path, sign-in, `keep`), and
  giving the `WebResponse` with the body it kept. Its path is decided as
  written. Its own reach, `FetchesFromWeb`, so a grant to post to a site
  is not a grant to fetch from it.
- `ReadFileBytes` (`Program.readBytes`, proposed as `read-bytes`): a
  file's exact bytes. It shares the `Reads` reach, which now carries
  `as: ReadsAs.text | bytes`, so a rule granting a path grants both reads
  and the record says which ran.
- `Program._reachOn`: a program may work out its reach before it is
  decided, reaching no driver. Every program but `AnswerEvent` uses its
  input alone.

## 0.12.1

- Takes is_effects `^0.11.0`. Its one break is
  `ReadsAndWritesFiles.readBytes`, which matters only to a file driver that
  implements it; nothing in this package's API changes.

## 0.12.0

Breaking, for the agent loop and the airlock alike.

- `PlaceInTrajectory(turn, step)`: where in its trajectory a loop proposed
  an action, written `[turn, step]`, ordered by turn then step.
  `ActionProposedByAgentLoop.place` is one, and a proposal without one is
  `Rejected('not a place')`.
- `Crux.through(link, turn:)` replaces `Crux.through(link, place:)`. Make
  one per turn: it proposes each action at the turn's next step from 0, so
  a tool that takes several actions gives each its own place, and a
  restarted loop gives each the same place again.
- `ProposesActionsThroughTheRecord` is `writeProposal(body)`, giving the id
  the logbook gave the entry, and `outcomeNaming(id)`, giving the outcome
  entry's body. `propose` is gone. This package joins the two and refuses
  an outcome that names another proposal, so a loop never works out an id.
- `DecidesAndRecordsActions.decide(trajectory, reach, rules)`: the airlock
  is told which trajectory acts, so it can read what holds for it now,
  such as the bot leased to it.
- `Decision.reliedOn`: the logbook entries the airlock read to decide,
  beyond the rules. `AirlockDecisionOnWebRequest` writes them as
  `decision.reliedOn` only when there are any, so a decision kept before
  reads back to the same bytes.
- `AirlockDecisionOnAction.toJson(placeToJson)` and
  `AirlockDecisionOnAction.fromJson(json, placeFromJson)`: a decision of
  every reach, as the logbook holds it under `airlock-decision-on-action`.
  The reach is written as the program and input that make it, exactly as a
  proposal writes them, so the airlock can rebuild from history which
  places it decided and which decisions have no result after them, for
  every kind of action. A web request's decision keeps its own entry,
  byte for byte.

## 0.11.1

- A `teams-message-from-model-reply` request is sent only when the
  outcome it is drawn from answers a proposal that asked the model. A
  read's result, `{"kind":"text","text":…}`, also reads as a model reply,
  so a loop could have sent a file's contents to Teams. The airlock reads
  the proposal from the trajectory's own chain: one more logbook read per
  send.

## 0.11.0

Breaking. Takes is_effects `^0.9.0`, reads JSON with checked_json, and adds
a trajectory open card.

- is_effects 0.9.0: `WebRequestOutcome` is `WebResponse`, and a
  `ModelReply` is `FinishedReply` or `CutOffReply`, with token usage.
- A cut-off reply reaches Teams with a blank line and `_(reply cut off)_`
  after its text, so it never reads as the whole answer.
- `Projection.trajectoryOpenCard`: the card that shows a trajectory is
  open, with one Close action (verb `close`), exactly
  `trajectoryOpenCardBody`. Its request's `drawnFrom` is the trajectory's
  own id, and the airlock reads nothing to check it.
- JSON is read with checked_json's `JsonObject`, checked once where it is
  decoded.
- Every `fromJson` takes a `JsonObject`: `AirlockDecisionOnWebRequest`,
  `ModelRequest`, `ModelRequestPiece`, `RecordedText` and `WaitingToStart`.
  Decode a logbook entry's body with `JsonObject.decode(body)`, which throws
  a `FormatException` for anything but an object. `JsonObject` and
  `JsonFieldException` are exported.
- `ActionProposedByAgentLoop.read` and `readOutcomeOfProposedAction` take
  the logbook entry's body text, not decoded JSON, and still never throw:
  a body that is not a JSON object is `Rejected('not a proposal')` or
  null.
- Error messages are unchanged: a field of the wrong shape is still named
  by its dotted path, as `decided.request.body: not a string`.
- `Projection.teamsMessageFromModelReply` reads the reply with is_effects's
  `decodeModelReply`, not a pattern of its own, so a reply that gains a
  field there (token usage, coming) is still drawn from. Same bytes out.

## 0.10.2

- `ActionProposedByAgentLoop.program`: the program a proposal names, as a
  type, so a reader of the record tells a model call from a web request
  with `ActionProposedByAgentLoop(program: AskTheModel())` rather than
  comparing the wire's `program` string.

## 0.10.1

- Takes the newest is_effects and is_shapes, `^0.8.0` and `^0.6.0`, not a
  range reaching back to 0.7.0 and 0.5.0. No code changes: nothing here
  uses `ProgramMessage`, the one thing is_effects 0.8.0 broke.

## 0.10.0

Breaking.

- A proposal's answer is the logbook kind `outcome-of-proposed-action`
  (was `result-of-action-or-why-refused`): `outcomeOfProposedActionKind`,
  written by `outcomeOfProposedActionToJson` and `proposalRejectedToJson`,
  read by `readOutcomeOfProposedAction`. The body is unchanged,
  `{"proposed": <hex>, "result": <outcome>}`, and reads back as the record
  `(proposed:, result:)`, not a type.
- Takes is_effects `>=0.7.0 <0.9.0` and is_shapes `>=0.5.0 <0.7.0`, not
  `^0.7.0` and `^0.5.0`, so it resolves alongside is_effects 0.8.0 and
  is_shapes 0.6.0 (which drops `RendererId`, used nowhere here). Built and
  tested at both ends of each range.

## 0.9.0

Breaking. Every name says what the thing is, and the airlock's two writes
are two methods.

- `Proposal` is `ActionProposedByAgentLoop`, kind
  `action-proposed-by-agent-loop` (was `proposed`). Same body.
- `Decided<P>` is `AirlockDecisionOnAction<P>`, with
  `AirlockDecisionOnAction.kind` = `airlock-decision-on-action` for the
  logbook entry the airlock keeps it as. It no longer extends anything.
- `DecidedWebRequest` is `AirlockDecisionOnWebRequest`, kind
  `airlock-decision-on-web-request` (was `web-request-decided`). It
  carries the request's exact body, no renderer, and now `proposed`, the
  proposal it answers, so no two decisions start byte-identical chains:
  the logbook service refuses a repeated chain start once it names entries
  by the hash of their text.
- The renderer is gone: `Renderer`, `RendererName`, `Rendered` (kind
  `rendered`), `DecidesAndRecordsActions.renderer` and `.rendered`, and
  the `RendererId` export. A `WebRequest` carries its exact `body`, the
  `Projection` it is drawn by, and `drawnFrom`, the recorded entry it is
  drawn from, in place of a renderer's name and entries. Once allowed, the
  airlock reads `drawnFrom` through `recordedOn`, draws the body by the
  projection, and reaches the web driver only when it is byte-identical
  to `body`. One projection: `teamsMessageFromModelReply`
  (`teams-message-from-model-reply`), a Teams message whose text is a
  model's reply. A web request's chain is its decision, then its result.
- `DecidesAndRecordsActions.recordedOn` gives `({kind, body})`, the body
  after its header, of an entry that belongs to the trajectory: on its own
  chain, or a `result-of-action-or-why-refused` the airlock kept for one of
  its proposals. Each reader checks the kind it expects, since a loop may
  write a body of any shape under its own kinds: a web request draws only
  from a `result-of-action-or-why-refused`, and a model call reads only a
  `model-request` and its `model-request-piece`s.
- `Entry<P>`, `Returned<P>` and `ReturnedProposal` are gone.
  `DecidesAndRecordsActions.record(entry)` is
  `recordDecision(decision)` and `recordResult(decision, result,
  resultAsJson:)`; a result is handed the decision it follows, so a web
  request's result names its decision as its previous without a lookup.
  `Trajectory.entries` is `decisions` and `results`, the latter
  `({decision, result})`.
- A proposal's answer is the logbook kind
  `result-of-action-or-why-refused` (was `returned`), body
  `{"proposed": <hex>, "result": <outcome>}` (the `outcome` key is now
  `result`), written by `resultOfActionOrWhyRefusedToJson` and
  `proposalRejectedToJson` and read by `readResultOfActionOrWhyRefused`,
  which gives `(proposed:, result:)` or null when the body is not one.
- Docs: the journal is the logbook (is_logbook, run on the box by the
  logbook service), and links and `Logbook.builtDefine` point at
  https://github.com/intersyntactic/logbook. A web request's chain is
  written out in full: the decision starts it, since the proposal's chain
  is its loop user's alone. A model call goes out as a sign-in the rules
  let it go out as; the loop holds none.

## 0.8.0

The model call is an action (Nick, 17 Nov 20:12: "shit so the model call
should really go through the airlock hey?", 20:16: "we do it tonight";
https://github.com/enspyrco/intersyntactic/pull/1168, replacing the
12 Nov ruling that the model is the agent planning). Breaking.

- `AskTheModel` (`Program.askTheModel`, proposed as `model`): a
  `ModelCall` of a `ModelSignInName`, a `ModelName` and the `ModelRequest`
  entry, answered by a `ModelReply`. Its reach is `CallsTheModel`. The one
  action the loop proposes for itself.
- `ModelRequest` (kind `model-request`) and `ModelRequestPiece` (kind
  `model-request-piece`): what a step sends, recorded before it is sent,
  its `systemPrompt` and `request` each a `RecordedText` of piece entries
  and a sha256, with `join`.
- `DecidesAndRecordsActions.recordedOn(trajectory, entry)`, new and
  required: an entry's content, only from that trajectory's own chain.
  `AskTheModel` reads its request and pieces through it, joins and checks
  each text, and hands is_effects's `AsksTheModel` driver exactly those.
- The reply streams as is_effects's `ReplyArriving` in `underway`, never
  recorded. Depends on is_effects ^0.7.0.

## 0.7.1

- Takes is_effects `>=0.6.0 <0.8.0`, not `^0.6.0`. is_flight_rules 0.1.0
  needs is_effects 0.7.0, and below 1.0 `^0.6.0` excludes it, so nothing
  could depend on both (loop-launcher-5b found it). is_effects 0.7.0 only
  adds to what this package uses: its new `Progress` case,
  `ReplyArriving`, is never switched over here. Built and tested against
  0.7.0.

## 0.7.0

Breaking. "Send" is retired (Nick, 17 Nov 13:31: no tiny words for
complex things), and an interface is named for what it can do, so
`implements` reads as a true sentence (Nick, 17 Nov 13:55: "\"What it can
do\", yes naming rule";
https://github.com/enspyrco/intersyntactic/pull/1164). A journey is now a
mission, and a journey path a trajectory (Nick, 17 Nov 19:07 and 19:09;
19:15: "Rename tonight, before any real write").

- `JourneyPath<R, P>` is `Trajectory<R, P>`, and `JourneyPathId` is
  is_shapes 0.5.0's `TrajectoryId` (it hashes as before). Every
  `journeyPath` field is `trajectory`, on the wire too: `WaitingToStart`
  is `{"trajectory": <hex>}`, and `DecidedWebRequest` writes `trajectory`.
  Depends on is_shapes ^0.5.0.
- `Apex` is `Crux` (Nick, 17 Nov 20:17: "CRUX! That's what I was thinking
  of when I said 'apex'"): a trajectory's crux is its agent loop, the one
  holder that extends it (https://github.com/enspyrco/intersyntactic/pull/1168).
  `Trajectory.at(place)` and `Crux.through(link, place:)` give it at one
  place; one step's tool calls go through the one crux at their places.
- `Airlock<R, P>` is `DecidesAndRecordsActions<R, P>`, and `RecordLink` is
  `ProposesActionsThroughTheRecord`. The airlock and its drivers are still
  called that: only the interfaces are renamed, since a noun is kept for
  a thing that exists. No alias is kept.
- Depends on is_effects ^0.6.0, whose 0.4.0 renamed its driver interfaces
  the same way and whose 0.5.0 renamed one again: `Driver` is
  `CarriesOutActions`, `FileDriver` is `ReadsAndWritesFiles`,
  `ProgramDriver` is `RunsPrograms` (its `start` is `runProgram`), and
  `WebDriver` is `CarriesOutWebRequests`. So `JourneyPath(drivers:)`
  takes `Iterable<CarriesOutActions>`. 0.6.0 renamed codecs this package
  does not call.

- `Send` is `WebRequest` (Nick, 16 Nov 18:46), `WebSend` is
  `MakeWebRequest`, and `Sends` is `MakesWebRequest`, whose field `send` is
  `request`. These read with the other programs and reaches (`ReadFile`,
  `Reads`).
- `DecidedSend` is `DecidedWebRequest`, kind `web-request-decided`, with
  the JSON key `request` in place of `send`. No entry was ever written with
  the old kind. `send_entries.dart` is `web_request_entries.dart`.
- is_effects 0.3.0 made the same change:
  `WebDriver.send` is `carryOutWebRequest`, and `Sent` is
  `WebRequestOutcome`, so `MakeWebRequest` gives a `WebRequestOutcome`.
  "Renderer" is not decided and is unchanged.

## 0.6.0

Breaking.

- `Run` is now `Action`, and the library's file `run.dart` is `action.dart`
  (Nick, 17 Nov: "we retired 'run' did we not?", then "So it goes Turn ->
  Step -> Tool Call -> Action" and "'The airlock sits between intents and
  action' just sounds so good"). An action is one round trip to the world,
  which the airlock decides, with exactly one `Outcome`. The verb stays:
  `Program.run(input, then:)` and `runOrRefusal` still run a program, and
  a loop still runs as its user.
- `Held` (kind `held`) is now `WaitingToStart` (kind `waiting-to-start`),
  named for what happens: the path has started and its work has not
  begun (Nick, 17 Nov: "waiting-to-start"; a traveller does not know what
  a loop is or what held means). `Held` shipped in 0.5.0 but was missing
  from its changelog. No entry was ever written with the old kind.
- Docs: "follow" is retired (https://github.com/enspyrco/intersyntactic/pull/1155).
  A reader subscribes to the record, an entry names its previous, and a
  tool's result is run through at an apex. No API changes.

## 0.5.0

Breaking. The agent loop and the airlock in separate processes (RULINGS,
"No server"), and the renderer following the journal instead of being run
by the airlock
(https://github.com/enspyrco/intersyntactic/issues/1147#issuecomment-6905923566).

- The airlock never talks to a renderer. `Renderers` is gone, and with it
  `JourneyPath.start(renderers:)`. `Airlock` gains `renderer(name)`, which
  resolves a name for the `Decided` entry as `Renderers.find` did, and
  `rendered(decided)`: the body the renderer recorded after that `Decided`,
  which the airlock follows the journal to, or why there is none. It is
  called only once `Decided` is kept, and what it gives is what is sent,
  so the exact bytes sent are in the record. The check that a renderer was
  built from the source its id names moves to the entry it records.
- A proposal is an entry in the record, and the airlock has no door of its
  own (Nick, 16 Nov, https://github.com/enspyrco/intersyntactic/pull/1156).
  `Apex.through(link, place:)`: an apex in the agent loop that proposes each
  run's program and input over a `RecordLink` as a `Proposal` (kind
  `proposed`), an effect not yet decided, on the loop's journey path's
  chain, and keeps the continuation. `JourneyPath.at` is unchanged, and
  `Apex` is now sealed, with the two kinds, so a tool does not change.
- A `Proposal` names no journey path: the journal takes a path's chain only
  from its loop user, so the airlock takes the path from the chain.
  `Proposal.read(json)` gives a `Proposal` or `Rejected`;
  `JourneyPath.consider(proposal, place, proposed:)` decides and records
  it, and `Decided` and `Returned` gain `proposed`, the entry that asked.
- What an effect returns is in the record, once (Nick, 16 Nov,
  https://github.com/enspyrco/intersyntactic/pull/1157): `ReturnedProposal`
  (kind `returned`) holds what came back in full, by the program's codec,
  or the refusal, naming the `proposed` entry; loop_launcher hands it to
  the path's loop. `ReturnedProposal.refused` answers a `Rejected` entry.
  `Returned`'s constructor is private, since only a journey path knows the
  program's codec.
- `JourneyPath.start(...)` is now the unnamed `JourneyPath(...)`, taking
  the same arguments: it is the airlock service's side of a journey path,
  and the airlock starts nothing; the docking station starts journey paths
  (Nick, 16 Nov).
- `LoopUser` (`loop-<n>`) and `Suit` (`suit-<n>`), moved here from
  loop_launcher so both services read one type: the OS users loop_launcher
  hands each path from pools made ahead of time and records in the path's
  `assigned` entry. A path's loop runs as its loop user and its programs as
  its suit, one per path, contained or open (Nick, 16 Nov: "suit";
  https://github.com/enspyrco/intersyntactic/pull/1158). `JourneyPath`
  takes `suit`.
- loop_launcher records itself (Nick, 16 Nov, 19:22), so the airlock
  service learns each path from the record: the path-start message
  (`PathStarted`, `Ready`), the path token and `JourneyPath.reissue`,
  briefly on main, never shipped.
- `Post` is now `Send`, and `WebPost` is `WebSend`; `Sends` holds `send`
  where it held `post` (Nick, 16 Nov: "post" is ambiguous, beside the HTTP
  method `Method.post` and a chat's posts). So the family reads `Send`,
  `Sends`, and is_effects's `Sent`.
- Programs, inputs and outputs travel by is_effects's codecs; a `Send` by
  its own, built on them.
- One send's chain in the journal has wire forms: `DecidedSend` (kind
  `send-decided`: journey path, place, the whole `Send`, the exact
  `Renderer` or none, and the decision), which a renderer follows the
  journal for and reads, and `Rendered` (kind `rendered`: the `EntryId` of
  the `DecidedSend` it follows, the renderer's source id as it reports it,
  and the body or why there is none), which the renderer writes and the
  airlock reads. `Returned` follows `Rendered`, or follows the
  `DecidedSend` directly when the renderer did not answer in time. Only a
  send's entries have a wire form: other runs' entries still record what a
  run reached and why, never a file's text or a program's output.
- Depends on `is_effects` ^0.2.1, for its codecs.

## 0.4.0

Breaking. The post design decided in
https://github.com/enspyrco/intersyntactic/issues/1147: everything a post
says is drawn from recorded journal entries, by a renderer the record names
exactly.

- `Program.web` is a `WebPost`, a `Program<Post, Sent>`, in place of
  `WebRequest`, a `Program<Request, Sent>`. A `Post` has an origin, method,
  `WebPath`, sign-in, headers (checked by is_effects's `validatedHeaders`),
  a `RendererName` and the `EntryId`s of the recorded entries its words are
  drawn from. It has no body, so a tool cannot put words in.
- `Renderers`, which the service that starts journey paths implements and
  passes to `JourneyPath.start(renderers:)`: `find` resolves a
  `RendererName` to an exact `Renderer` (its `RendererId` and the `ObjectId`
  of the executable run); `render` reads and checks each entry and runs the
  renderer, giving the body or why there is none. A render is refused
  when the executable reports being built from source other than the
  renderer's id, which rules out a stale or mis-built executable, not one
  built to lie.
- A post's renderer is resolved before the decision, and `Sends` holds the
  whole `Post` and that `Renderer`, so the `Decided` entry records which
  code will write the words. A name that resolves to nothing, or a journey
  path with no `Renderers`, is denied before the rules are asked. The body
  is drawn only once `Decided` is kept, and a render that is refused (an
  entry the journal does not hold, say) refuses the post with nothing sent.
- `Airlock.decide` takes the `Reach`, not the `Run`, and `Decided`,
  `Returned` and `Underway` hold the `reach` in place of the `run`. The
  public `Run.reach` is gone: a post's reach needs its renderer resolved.
- `Airlock.record`'s doc says what kept means: it survives the journal
  crashing or being killed, not a power cut
  (https://github.com/intersyntactic/journal/pull/12).
- Re-exports `EntryId` and `RendererId` from `is_shapes`, and `ObjectId`
  from `is_content_id`.
- Depends on `is_effects` ^0.2.0, `is_shapes` ^0.4.4 and `is_content_id`
  ^0.2.0.

## 0.3.1

- `DecidedBy` is `is_shapes`'s, re-exported, so the airlock and the docking
  port record who decided with one type. The values and their order are
  unchanged (`rules`, `person`), and so is `Decision.by`. Code written
  against 0.3.0 compiles as it was; code importing both packages now sees
  one `DecidedBy`, not two that clash.
- Depends on `is_shapes` ^0.4.3.

## 0.3.0

Breaking.

- `JourneyPathId` is `is_shapes`'s: a journey path is named by the hash of
  the record entry that started it, which whoever starts it writes
  (`JourneyPathId.of(entryBytes)`), the way a `JourneyId` names a journey.
  This package's own `JourneyPathId`, whose `parse` took any non-blank
  string, is gone, and it re-exports `is_shapes`'s.
- Narrowing is removed: `JourneyPath.narrowed`, the `Narrowed` entry and
  `Airlock.narrows`. A `Narrowed` entry went into the parent's record and
  named the child, so the child's id had to exist before the entry that
  would name it, and could not be its hash. Nothing narrowed. With it go
  stopping a child when its parent stops, and entries and progress
  reaching a parent's streams.
- `Entry<R, P>` is `Entry<P>` again, with `Decided<P>` and `Returned<P>`:
  only `Narrowed` held rules.
- Depends on `is_shapes` as well as `is_effects`.

## 0.2.0

Breaking.

Added to this entry with 0.3.0: the 0.2.0 release also made these changes,
which its own changelog left out.

- Every entry is at a place `P` in a turn, which the agent loop supplies:
  `JourneyPath<R, P>`, `Airlock<R, P>`, and a `place` on each entry and on
  `Underway`.
- `journeyPath.at(place)` gives an `Apex`, and a run is carried out with
  `run.next(apex)`.
- `Entry<R, P>`, so a switch over the kinds of entry is exhaustive.
- `WebRequest` (`Program.web`) sends an `is_effects` `Request` through a
  `WebDriver`. Its reach is `Sends(origin, signIn)`, which a rule grants
  together and which never holds the body; a null sign-in means none.
- `Result.map`, which gives a result's answer to a function and carries out
  nothing.
- `PathInRepo` is `is_effects`'s `RelativePath`.

The changes it did list:

- The vocabulary of effects and the driver interfaces move to `is_effects`:
  `PathInRepo`, `FileText`, `Args`, `ReadResult`, `Wrote`, `ExecResult`,
  `Outcome`, and `FileDriver` and `ProgramDriver`. A driver depends on
  `is_effects` alone and sees no run, journey path or decision. This package
  depends on `is_effects` and nothing else of ours.
- `Tool`, `answeredBy`, `Reply` and `ExecResult.output` move to `is_tool`
  (as `Answer`, `answeredBy`, `Reply` and `execResultOutput`), so a
  consumer can take this up before its tools move to `is_tools_api` 0.2.
- `Executable` wraps an `is_effects` `ProgramName`, compares by it, and has
  `Executable.parse`; `Starts.program` is the `ProgramName`.
- `Allow` and `Deny` take `by: DecidedBy.rules` or `DecidedBy.person`, so
  the record tells the rules' decision from the person's.
- Drivers report while a run is underway, on `JourneyPath.underway`.
- `Settled` is renamed `Returned`: a run goes out and comes back with its
  outcome, so a run's entries are `Decided`, then `Returned`.

## 0.1.0

- First release: `Result` (`Run`, `Done`, `Failed`), the closed set of
  programs (`ReadFile`, `WriteFile`, `Executable`) and their `Reach`,
  `Outcome` (`Ran`, `Refused`), `FileDriver` and `ProgramDriver`,
  `ExecResult`, and `PathInRepo`.
- `JourneyPath`, `JourneyPathId`, `Airlock`, `Decision` (`Allow`, `Deny`)
  and `Entry` (`Decided`, `Settled`, `Narrowed`): `Run.next` is the one way
  to carry out a run, and each run is decided and recorded before its driver
  is reached, and recorded again before its outcome flows on. Each narrowing
  is recorded, granted or not, before the new journey path exists.
- `Tool`, `answeredBy` and `Reply`: a tool's code attached to its
  `is_tools_api` definition, and a call followed to what the model is told.
