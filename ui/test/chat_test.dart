// Verifies the chat page (#97) over a fake core: the kept chat is shown, a question is sent with
// its topic and the answer says what it was given, failures are worded, and the chat is deleted.

import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:note_taker_ui/infrastructure/chat_bridge.dart';
import 'package:note_taker_ui/presentation/chat_screen.dart';

Map<String, Object?> message(String role, String text,
        {List<String> included = const <String>[]}) =>
    <String, Object?>{
      'role': role,
      'text': text,
      'created_at': '2026-11-09T12:00:00Z',
      'included': included,
      'omitted': <String>[],
      'connection': role == 'assistant' ? 'Office' : null,
    };

void main() {
  late List<Map<String, Object?>> requests;
  late List<Map<String, Object?>> answers;

  Future<String> call(String function, List<String?> arguments) async {
    expect(function, 'note_taker_chat');
    requests.add(jsonDecode(arguments.single!) as Map<String, Object?>);
    return jsonEncode(answers.removeAt(0));
  }

  setUp(() {
    requests = <Map<String, Object?>>[];
    answers = <Map<String, Object?>>[
      <String, Object?>{
        'ok': true,
        'messages': <Object?>[
          message('user', 'Who came?'),
          message('assistant', 'Anna and Bo.'),
        ],
      },
    ];
  });

  Future<void> show(WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ChatScreen(
        bridge: ChatBridge(call: call),
        topic: const ChatTopic.meeting('m-1'),
        title: 'Chat: Review',
      ),
    ));
    await tester.pumpAndSettle();
  }

  testWidgets('a question is sent and the answer says what it was given',
      (WidgetTester tester) async {
    await show(tester);
    expect(requests.single, <String, Object?>{
      'command': 'history',
      'scope': 'meeting',
      'id': 'm-1'
    });
    expect(find.text('Who came?'), findsOneWidget);
    expect(find.text('Anna and Bo.'), findsOneWidget);

    answers.add(<String, Object?>{
      'ok': true,
      'question': message('user', 'When do we ship?'),
      'answer': message('assistant', 'On Friday.',
          included: <String>['Meeting "Review"']),
    });
    await tester.enterText(
        find.byKey(chatQuestionFieldKey), 'When do we ship?');
    await tester.tap(find.byTooltip('Ask'));
    await tester.pumpAndSettle();

    expect(requests.last['question'], 'When do we ship?');
    expect(requests.last['scope'], 'meeting');
    expect(find.text('On Friday.'), findsOneWidget);
    expect(find.text('Given: Meeting "Review"'), findsOneWidget);
    expect(find.textContaining('Answered by Office'), findsWidgets);
  });

  testWidgets('a failure is worded and the question stays',
      (WidgetTester tester) async {
    await show(tester);
    answers.add(<String, Object?>{'ok': false, 'error_code': 'no_connection'});
    await tester.enterText(find.byKey(chatQuestionFieldKey), 'Anything?');
    await tester.tap(find.byTooltip('Ask'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Add an AI connection'), findsOneWidget);
    expect(find.text('Anything?'), findsOneWidget, reason: 'kept in the field');
  });

  testWidgets("a rejected question shows the AI server's own reason",
      (WidgetTester tester) async {
    await show(tester);
    answers.add(<String, Object?>{
      'ok': false,
      'error_code': 'llm_rejected',
      'error_detail': 'model_not_found: no such model',
    });
    await tester.enterText(find.byKey(chatQuestionFieldKey), 'Anything?');
    await tester.tap(find.byTooltip('Ask'));
    await tester.pumpAndSettle();

    expect(
        find.textContaining('The server said: model_not_found: no such model'),
        findsOneWidget);
  });

  testWidgets('the chat is deleted after asking', (WidgetTester tester) async {
    await show(tester);
    await tester.tap(find.byTooltip('Delete this chat'));
    await tester.pumpAndSettle();
    answers.add(<String, Object?>{'ok': true, 'cleared': true});
    await tester.tap(find.text('Delete'));
    await tester.pumpAndSettle();

    expect(requests.last['command'], 'clear');
    expect(find.text('Who came?'), findsNothing);
  });

  testWidgets('a cited source opens its meeting at the moment (#110)',
      (WidgetTester tester) async {
    answers = <Map<String, Object?>>[
      <String, Object?>{
        'ok': true,
        'messages': <Object?>[
          <String, Object?>{
            ...message('assistant', 'Bo will send the budget [1, 00:01:05].'),
            'sources': <Object?>[
              <String, Object?>{
                'number': 1,
                'label': 'Meeting "Review"',
                'at_ms': 65000,
                'meeting_id': 'm-1',
              },
              <String, Object?>{
                'number': 2,
                'label': 'File plan.md',
                'at_ms': null,
                'project_id': 'p-1',
                'resource_id': 'a-1',
              },
            ],
          },
        ],
      },
    ];
    final List<(String, int?)> opened = <(String, int?)>[];
    await tester.pumpWidget(MaterialApp(
      home: ChatScreen(
        bridge: ChatBridge(call: call),
        topic: const ChatTopic.meeting('m-1'),
        title: 'Chat: Review',
        openMeeting: (BuildContext context, String meetingId, int? atMs) =>
            opened.add((meetingId, atMs)),
      ),
    ));
    await tester.pumpAndSettle();

    expect(find.text('[1] Meeting "Review" · 1:05'), findsOneWidget);
    expect(find.text('[2] File plan.md'), findsOneWidget);
    await tester.tap(find.text('[1] Meeting "Review" · 1:05'));
    await tester.pumpAndSettle();
    expect(opened, <(String, int?)>[('m-1', 65000)]);
  });

  testWidgets(
      "a phone's chat asks the paired computer, or its own connection (#107)",
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ChatScreen(
        bridge: ChatBridge(call: call, canAskPairedComputer: true),
        topic: const ChatTopic.meeting('m-1'),
        title: 'Chat: Review',
      ),
    ));
    await tester.pumpAndSettle();
    expect(find.textContaining('Answers come from your paired computer'),
        findsNothing,
        reason: 'the chat already has messages');

    answers.add(<String, Object?>{
      'ok': true,
      'question': message('user', 'When do we ship?'),
      'answer': message('assistant', 'On Friday.'),
    });
    await tester.enterText(
        find.byKey(chatQuestionFieldKey), 'When do we ship?');
    await tester.tap(find.byTooltip('Ask'));
    await tester.pumpAndSettle();
    expect(requests.last['on_paired_computer'], true);

    await tester.tap(find.byTooltip('Who answers'));
    await tester.pumpAndSettle();
    await tester.tap(find.text("This phone's AI connection"));
    await tester.pumpAndSettle();
    answers.add(<String, Object?>{'ok': false, 'error_code': 'no_connection'});
    await tester.enterText(find.byKey(chatQuestionFieldKey), 'And then?');
    await tester.tap(find.byTooltip('Ask'));
    await tester.pumpAndSettle();
    expect(requests.last.containsKey('on_paired_computer'), isFalse);
  });

  testWidgets('a computer chat that is not answered says why (#107)',
      (WidgetTester tester) async {
    await tester.pumpWidget(MaterialApp(
      home: ChatScreen(
        bridge: ChatBridge(call: call, canAskPairedComputer: true),
        topic: const ChatTopic.meeting('m-1'),
        title: 'Chat: Review',
      ),
    ));
    await tester.pumpAndSettle();
    answers.add(
        <String, Object?>{'ok': false, 'error_code': 'no_paired_computer'});
    await tester.enterText(find.byKey(chatQuestionFieldKey), 'Anything?');
    await tester.tap(find.byTooltip('Ask'));
    await tester.pumpAndSettle();

    expect(
        find.textContaining('Summaries for my other devices'), findsOneWidget);
  });

  test('every paired-computer code is worded', () {
    for (final String code in <String>[
      'no_paired_computer',
      'paired_computer_timeout',
      'paired_computer_left',
      'rate_limited',
      'busy',
      'p2p_unavailable',
    ]) {
      expect(ChatException(code).message,
          isNot('Something went wrong. Try again.'),
          reason: code);
    }
  });

  testWidgets('a computer without the choice only asks its own connection',
      (WidgetTester tester) async {
    await show(tester);
    expect(find.byTooltip('Who answers'), findsNothing);
  });

  testWidgets('an empty chat on a computer offers questions to start with',
      (WidgetTester tester) async {
    answers = <Map<String, Object?>>[
      <String, Object?>{'ok': true, 'messages': <Object?>[]},
      <String, Object?>{
        'ok': true,
        'question': message('user', 'What was decided?'),
        'answer': message('assistant', 'To ship on Friday.'),
      },
    ];
    await show(tester);
    expect(find.text('What would you like to know?'), findsOneWidget);
    expect(
        find.descendant(
            of: find.byKey(chatSuggestionsKey),
            matching: find.byType(ActionChip)),
        findsNWidgets(3));
    await tester.tap(find.text('What was decided?'));
    await tester.pumpAndSettle();
    expect(requests.last['question'], 'What was decided?');
    expect(find.text('To ship on Friday.'), findsOneWidget);
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));
}
