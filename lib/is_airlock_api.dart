/// The airlock's contract: what a tool returns for a call, the programs its
/// actions run, what each would do to the world ([Reach]), what the airlock
/// decided ([AirlockDecisionOnAction]), and how proposals and their outcomes
/// are written in the logbook.
///
/// Types and their JSON only. Proposing an action is the agent loop's,
/// through [ProposesActions]; deciding and carrying one out is the
/// airlock's (`is_airlock`), through [CarriesOutEachProgram]. Writing the
/// web requests that post a reply under a web address is a module's,
/// through [WritesReplyRequests]; splitting a pinned-body reply into the
/// text of each message is one's through [WritesPinnedBodyReplyRequests],
/// and the airlock builds those requests; drawing a reply a driver sends is
/// one's through [WritesReplyContentForDriver]. What an action takes and
/// gives back, and the drivers that carry it out, are each
/// action's own vocabulary's (files, programs, web requests, the model);
/// joining an `is_tool_definition_vocabulary` definition to what a tool does
/// is `is_tool`'s.
library;

export 'src/action.dart';
