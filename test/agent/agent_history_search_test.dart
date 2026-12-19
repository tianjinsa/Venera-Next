import 'dart:collection';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:venera_next/components/mobile_ui.dart';
import 'package:venera_next/features/agent/agent_history_view.dart';
import 'package:venera_next/features/agent/agent_models.dart';

class _Rows extends ListBase<AgentConversation> {
  final List<AgentConversation> rows;
  int reads = 0;

  _Rows(this.rows);

  @override
  int get length => rows.length;
  @override
  set length(int value) => throw UnsupportedError('read only');
  @override
  AgentConversation operator [](int index) {
    reads++;
    return rows[index];
  }

  @override
  void operator []=(int index, AgentConversation value) =>
      throw UnsupportedError('read only');
}

AgentConversation _row(int index, {int bytes = 10}) => AgentConversation(
  id: 'id-$index',
  title: '会话 $index',
  createdAt: 1,
  updatedAt: 1,
  storageBytes: bytes,
);

void main() {
  for (final (mobile, scale) in [(false, 1.0), (true, 1.0), (false, 2.0)]) {
    testWidgets('history protects selection, mobile=$mobile, text=$scale', (
      tester,
    ) async {
      tester.view
        ..devicePixelRatio = 1
        ..physicalSize = Size(mobile ? 390 : 240, 844);
      addTearDown(tester.view.reset);
      tester.platformDispatcher.textScaleFactorTestValue = scale;
      addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
      final search = TextEditingController(text: 'query');
      addTearDown(search.dispose);
      final original = _Rows(List.generate(1000, _row));
      final actions = <String>[];
      Future<void> show(
        AgentHistorySearchState state,
        List<AgentConversation> rows,
      ) async {
        await tester.pumpWidget(
          MaterialApp(
            localizationsDelegates: const [MobileUiLocalizations.delegate],
            builder: (_, child) => MobileUiTheme(glass: 'off', child: child!),
            home: Scaffold(
              body: AgentHistoryPanel(
                mobile: mobile,
                conversations: rows,
                currentId: 'id-0',
                search: search,
                searchState: state,
                onSearch: actions.add,
                onNew: () {},
                onSelect: (c) => actions.add(c.id),
                onRename: (_) {},
                onDelete: (selected) async {
                  actions.add(selected.map((c) => c.id).join(','));
                  return true;
                },
              ),
            ),
          ),
        );
        await tester.pump();
      }

      const ready = AgentHistorySearchState.ready;
      await show(ready, original);
      await tester.pumpAndSettle();
      final first = find.byKey(const ValueKey('history-id-0'));
      final second = find.byKey(const ValueKey('history-id-1'));
      final delete = find.byKey(
        const ValueKey('agent-history-delete-selected'),
      );
      final all = find.byKey(const ValueKey('agent-history-select-all'));
      original.reads = 0;
      await tester.longPress(first);
      await tester.pumpAndSettle();
      final reads = original.reads;
      expect(tester.getRect(all).overlaps(tester.getRect(delete)), isFalse);
      expect(
        tester.getRect(delete).right,
        lessThanOrEqualTo(mobile ? 390 : 240),
      );
      expect(delete.hitTestable(), findsOneWidget);
      expect(find.text('所选内容约 10 B'), findsOneWidget);
      await tester.tap(second);
      await tester.pumpAndSettle();
      expect(find.text('所选内容约 20 B'), findsOneWidget);

      await show(AgentHistorySearchState.searching, original);
      expect(find.byType(LinearProgressIndicator), findsOneWidget);
      for (final item in [first, all, delete]) {
        await tester.tapAt(tester.getCenter(item));
        await tester.pump();
      }
      expect(find.text('已选 2 段'), findsOneWidget);
      expect(actions, isEmpty);
      await show(AgentHistorySearchState.failed, original);
      await tester.pumpAndSettle();
      expect(first, findsNothing);
      await tester.tap(find.text('搜索失败，点击重试'));
      expect(actions, ['query']);

      await show(ready, [_row(1, bytes: 50), _row(2)]);
      await tester.pumpAndSettle();
      expect(find.text('所选内容约 50 B'), findsOneWidget);
      await tester.tap(all);
      await tester.pumpAndSettle();
      expect(find.text('所选内容约 60 B'), findsOneWidget);
      await tester.tap(second);
      await tester.pumpAndSettle();
      expect(find.text('所选内容约 10 B'), findsOneWidget);
      await tester.tap(delete);
      await tester.pumpAndSettle();
      expect(actions, ['query', 'id-2']);
      expect(find.text('历史对话'), findsOneWidget);
      expect(
        reads,
        lessThan(original.length),
        reason: 'a single toggle must not scan all rows',
      );
    });
  }
}
