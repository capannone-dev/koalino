// Specifies meeting notes on computers (#227): edited in place and saved 800 ms after typing
// stops or with Ctrl+S, Enter continuing Markdown lists, and the separate editor page asking
// before unsaved changes are lost.

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:note_taker_ui/presentation/inline_notes_editor.dart';
import 'package:note_taker_ui/presentation/meeting_edit_widgets.dart';

TextEditingValue _at(String text) => TextEditingValue(
    text: text, selection: TextSelection.collapsed(offset: text.length));

void main() {
  group('Enter in a list', () {
    test('continues bullets, numbers and task boxes', () {
      expect(continueMarkdownList(_at('- milk'))!.text, '- milk\n- ');
      expect(continueMarkdownList(_at('  * one'))!.text, '  * one\n  * ');
      expect(continueMarkdownList(_at('9. nine'))!.text, '9. nine\n10. ');
      expect(
          continueMarkdownList(_at('- [x] done'))!.text, '- [x] done\n- [ ] ');
    });

    test('ends the list on an empty item, and leaves other lines alone', () {
      final TextEditingValue ended = continueMarkdownList(_at('- a\n- '))!;
      expect(ended.text, '- a\n');
      expect(ended.selection.baseOffset, 4);
      expect(continueMarkdownList(_at('Plain text')), isNull);
      expect(
          continueMarkdownList(const TextEditingValue(
              text: '- milk', selection: TextSelection.collapsed(offset: 3))),
          isNull,
          reason: 'only at the end of the item');
    });
  });

  testWidgets('notes are edited in place and saved by themselves',
      (WidgetTester tester) async {
    final List<String> saved = <String>[];
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: InlineNotesEditor(
          notes: 'Agenda',
          onSave: (String text) async {
            saved.add(text);
            return null;
          },
        ),
      ),
    ));
    await tester.tap(find.byKey(inlineNotesViewKey));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(inlineNotesFieldKey), 'Agenda\nBudget');
    await tester.pump(const Duration(milliseconds: 400));
    expect(saved, isEmpty, reason: 'still typing');
    await tester.pump(notesAutosaveDelay);
    await tester.pump();
    expect(saved, <String>['Agenda\nBudget']);
    expect(find.text('Saved'), findsOneWidget);

    await tester.enterText(find.byKey(inlineNotesFieldKey), 'Agenda\nBudget!');
    await tester.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyS);
    await tester.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await tester.pump();
    expect(saved.last, 'Agenda\nBudget!', reason: 'Ctrl+S saves at once');

    await tester.sendKeyEvent(LogicalKeyboardKey.escape);
    await tester.pumpAndSettle();
    expect(find.byKey(inlineNotesFieldKey), findsNothing);
    expect(saved.length, 2, reason: 'nothing new to save');
  }, variant: TargetPlatformVariant.only(TargetPlatform.linux));

  testWidgets('the editor page asks before losing changes',
      (WidgetTester tester) async {
    bool? result;
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (BuildContext context) => TextButton(
          onPressed: () async => result = await showMarkdownEditor(context,
              title: 'Prompt',
              initialText: 'Old',
              onSave: (String text) async => null),
          child: const Text('open'),
        ),
      ),
    ));
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(markdownEditorFieldKey), 'New');
    await tester.pump();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Discard your changes?'), findsOneWidget);
    await tester.tap(find.text('Keep editing'));
    await tester.pumpAndSettle();
    expect(find.byKey(markdownEditorFieldKey), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    await tester.tap(find.text('Discard'));
    await tester.pumpAndSettle();
    expect(find.byKey(markdownEditorFieldKey), findsNothing);
    expect(result, isFalse);
  });
}
