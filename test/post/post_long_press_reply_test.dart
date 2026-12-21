import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hive/hive.dart';
import 'package:treehole/models/post/comment.model.dart';
import 'package:treehole/models/post/post.model.dart';
import 'package:treehole/storage/account.storage.dart';
import 'package:treehole/storage/credential.storage.dart';
import 'package:treehole/storage/draft.storage.dart';
import 'package:treehole/theme/common/app_colors.dart';
import 'package:treehole/widgets/post/post_card.dart';

const _first = Post(id: 41, title: '周末散步', content: '河边的步道修好了吗？');
const _second = Post(id: 42, title: '新书到了', content: '图书馆二楼有新书展。');
const _reply = Comment(id: 82, postId: 42, content: '我明天去看看。');

Widget _feed() => MaterialApp(
  theme: ThemeData(
    platform: TargetPlatform.android,
    extensions: const [AppColors.light],
  ),
  home: const Scaffold(
    body: SingleChildScrollView(
      padding: EdgeInsets.all(16),
      child: Column(
        children: [
          PostCard(post: _first),
          PostCard(post: _second, comments: [_reply]),
          SizedBox(height: 900),
        ],
      ),
    ),
  ),
);

Future<TextField> _expectEditor(WidgetTester tester, String draft) async {
  await tester.pump();
  // 等待输入栏聚焦，以及无软键盘高度变化时的滚动对齐。
  await tester.pump(const Duration(milliseconds: 300));
  await tester.pumpAndSettle();
  final field = find.byType(TextField);
  expect(field, findsOneWidget);
  final editor = tester.widget<TextField>(field);
  expect(editor.controller!.text, draft);
  expect(editor.focusNode!.hasPrimaryFocus, isTrue);
  expect(tester.testTextInput.isVisible, isTrue);
  expect(find.text('举报'), findsNothing);
  return editor;
}

Future<void> _closeEditor(WidgetTester tester) async {
  tester.widget<TextField>(find.byType(TextField)).focusNode!.unfocus();
  await tester.pumpAndSettle();
  expect(find.byType(TextField), findsNothing);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() async {
    // 只模拟已注册的输入界面，保持空会话，ensureSession 会直接返回。
    expect(CredentialStorage.current, isNull);
    await Hive.openBox<dynamic>('account', bytes: Uint8List(0));
    await Hive.openBox<dynamic>('comments', bytes: Uint8List(0));
    await AccountStorage.setRegistered(true);
    await DraftStorage.saveCommentDraft(_first.id, '散步草稿');
    await DraftStorage.saveCommentDraft(_second.id, '新书草稿');
  });
  tearDown(Hive.close);

  testWidgets('长按标题和正文聚焦对应帖子的唯一回复框，重复长按保留输入，草稿不串帖', (tester) async {
    await tester.pumpWidget(_feed());
    final title = tester.getCenter(find.text(_first.title));
    await tester.longPressAt(title);
    final original = await _expectEditor(tester, '散步草稿');
    await tester.enterText(find.byType(TextField), '改到下午散步');
    await tester.longPressAt(title);
    final stillOpen = await _expectEditor(tester, '改到下午散步');
    expect(stillOpen.focusNode, same(original.focusNode));
    await _closeEditor(tester);

    await tester.longPress(find.text(_second.content));
    await _expectEditor(tester, '新书草稿');
    await tester.enterText(find.byType(TextField), '想看哪本书？');
    await _closeEditor(tester);
    expect(DraftStorage.getCommentDraft(_first.id), '改到下午散步');
    expect(DraftStorage.getCommentDraft(_second.id), '想看哪本书？');
    await tester.longPress(find.text(_first.content));
    await _expectEditor(tester, '改到下午散步');
    await _closeEditor(tester);
  });

  testWidgets('长按卡框右侧留白和点原回复按钮都能打开本帖回复框', (tester) async {
    await tester.pumpWidget(_feed());
    final card = find.widgetWithText(PostCard, _second.title);
    final right = tester.getTopRight(card).dx;
    await tester.longPressAt(
      Offset(right - 4, tester.getCenter(find.text(_second.title)).dy),
    );
    await _expectEditor(tester, '新书草稿');
    await _closeEditor(tester);
    final button = find.descendant(
      of: card,
      matching: find.byIcon(Icons.expand_less),
    );
    await tester.tapAt(tester.getCenter(button));
    await _expectEditor(tester, '新书草稿');
    await _closeEditor(tester);
  });

  testWidgets('从帖子正文开始纵向拖动可以滚动列表，不会误开回复', (tester) async {
    await tester.pumpWidget(_feed());
    final body = find.text(_second.content);
    final top = tester.getTopLeft(body).dy;
    await tester.drag(body, const Offset(0, -100));
    await tester.pump(const Duration(seconds: 1));
    await tester.pumpAndSettle();
    expect(tester.getTopLeft(body).dy, lessThan(top));
    expect(find.byType(TextField), findsNothing);
    expect(find.text('举报'), findsNothing);
  });

  testWidgets('长按评论与点帖子更多仍只打开对应的操作菜单', (tester) async {
    await tester.pumpWidget(_feed());
    await tester.longPress(find.text(_reply.content));
    await tester.pumpAndSettle();
    expect(find.text('复制'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    final dots = find.descendant(
      of: find.widgetWithText(PostCard, _second.title),
      matching: find.text('·'),
    );
    await tester.tapAt(
      (tester.getCenter(dots.first) + tester.getCenter(dots.last)) / 2,
    );
    await tester.pumpAndSettle();
    expect(find.text('刷新帖子'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
  });
}
