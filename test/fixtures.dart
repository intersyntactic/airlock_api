import 'dart:convert';

import 'package:is_airlock_api/is_airlock_api.dart'
    show AllowedByRow, GrantedReplyThroughDriver;
import 'package:is_conversation_vocabulary/is_conversation_vocabulary.dart'
    show AddressInExternalSystem, RepliesThroughDriverToAddress, ReplyText;
import 'package:is_logbook_format/is_logbook_format.dart';
import 'package:is_model_vocabulary/is_model_vocabulary.dart'
    show ModelAndSignIn, ModelName, ModelSignInName;
import 'package:is_shapes/is_shapes.dart';
import 'package:is_web_request_vocabulary/is_web_request_vocabulary.dart';
import 'package:is_shapes/testing.dart';
import 'package:is_sign_in_vocabulary/is_sign_in_vocabulary.dart';
import 'package:is_web_address_vocabulary/is_web_address_vocabulary.dart';

final hart = SignIn.parse('hart-bot')!;

/// An allow's address: the driver `web-driver`, takeable until a fixed
/// instant.
final addressed = AllowHead(
  DriverName.parse('web-driver')!,
  DateTime.utc(2026, 12, 5, 12),
);
final rules = fixtureEntryId('a rules version');
final byRow = AllowedByRow(RuleName.parse('everyone-sonnet')!, rules: rules);
final sonnet = ModelAndSignIn(
  signIn: ModelSignInName.parse('nick-claude-team')!,
  model: ModelName.parse('claude-sonnet-5-5')!,
);
final ownWhatsApp = RepliesThroughDriverToAddress(
  AddressInExternalSystem.parse('whatsapp:61400000000@s.whatsapp.net')!,
);

/// A reply to [ownWhatsApp] as [hart], drawn as one piece.
final replyToWhatsApp = GrantedReplyThroughDriver.of(
  ownWhatsApp,
  asSignIn: hart,
  pieces: [ReplyText.parse('done')!],
)!;
final teams = Origin.parse('https://smba.trafficmanager.net')!;
final conversation = WebPath.parse('/v3/conversations/c/activities')!;

TrajectoryId idOf(String startedBy) =>
    TrajectoryId.startedBy(fixtureEntryId(startedBy));

/// The body of a Teams message saying [text].
String teamsMessageOf(String text) =>
    jsonEncode({'type': 'message', 'text': text});

/// A POST of the Teams message [text] to [conversation] as [hart], as a tool
/// builds one.
ProposedRequest teamsPost(String text) => ProposedRequest.change(
  teams,
  method: ChangingMethod.post,
  path: conversation,
  signIn: hart,
  body: RequestBody(teamsMessageOf(text), ContentType.json),
);
