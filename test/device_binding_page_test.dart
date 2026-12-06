import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:treehole/pages/account/device_binding_page.dart';
import 'package:treehole/services/phone_account_store.dart';
import 'package:treehole/services/phone_auth_service.dart';
import 'package:treehole/services/session_service.dart';
import 'package:treehole/theme/app_colors.dart';
import 'package:treehole/widgets/device_card.dart';
import 'package:treehole_sdk/treehole_sdk.dart';

void main() {
  testWidgets(
    'device confirmation keeps its original session after a list refresh',
    (tester) async {
      FlutterSecureStorage.setMockInitialValues({});
      final previousSkipRealtime = SessionService.debugSkipRealtime;
      SessionService.debugSkipRealtime = true;
      addTearDown(
        () => SessionService.debugSkipRealtime = previousSkipRealtime,
      );
      await PhoneAccountStore.save(
        PhoneAccount(
          userId: 1,
          sessionId: 10,
          sessionSecret: 'current-access',
          refreshToken: 'current-refresh',
          expiresAt: DateTime.now().add(const Duration(hours: 1)),
          lastUsedAt: DateTime.now(),
        ),
      );
      await PhoneAccountStore.setCurrent(1);

      var listRequests = 0;
      final releaseStaleList = Completer<void>();
      final revoked = <int>[];
      final previousClient = PhoneAuthService.client;
      PhoneAuthService.debugClient = TreeholeClient(
        baseUri: Uri.parse('https://example.test/node/'),
        httpClient: MockClient((request) async {
          if (request.url.path.endsWith('/devices')) {
            listRequests++;
            if (listRequests == 3) await releaseStaleList.future;
            return http.Response(
              jsonEncode({
                'devices': [
                  {
                    'id': 20,
                    'device_name': '设备 A',
                    'last_seen_at': '2025-01-02T00:00:00Z',
                  },
                  {
                    'id': 30,
                    'device_name': '设备 B',
                    'last_seen_at': listRequests == 1
                        ? '2025-01-01T00:00:00Z'
                        : '2025-01-03T00:00:00Z',
                  },
                ],
              }),
              200,
              headers: {'content-type': 'application/json; charset=utf-8'},
            );
          }
          expectSync(request.url.path, endsWith('/devices/revoke'));
          revoked.add((jsonDecode(request.body) as Map)['id'] as int);
          return http.Response('{"success":true}', 200);
        }),
      );
      addTearDown(() => PhoneAuthService.debugClient = previousClient);

      await tester.pumpWidget(
        MaterialApp(
          theme: ThemeData(extensions: const [AppColors.light]),
          home: const DeviceBindingPage(),
        ),
      );
      await tester.pumpAndSettle();
      final selected = find.byType(DeviceCard).first;
      expect(tester.widget<DeviceCard>(selected).data.sessionId, 20);
      await tester.tap(
        find.descendant(of: selected, matching: find.byType(IconButton)),
      );
      await tester.pumpAndSettle();
      final refresh = find.byType(RefreshIndicator);
      await tester.widget<RefreshIndicator>(refresh).onRefresh();
      await tester.pumpAndSettle();
      expect(tester.widget<DeviceCard>(selected).data.sessionId, 30);

      final staleRefresh = tester.widget<RefreshIndicator>(refresh).onRefresh();
      await tester.pump();
      expect(listRequests, 3);
      await tester.tap(find.text('确认'));
      await tester.pumpAndSettle();
      expect(revoked, [20]);
      releaseStaleList.complete();
      await staleRefresh;
      await tester.pumpAndSettle();
      expect(
        tester.widget<DeviceCard>(find.byType(DeviceCard)).data.sessionId,
        30,
      );
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pump(const Duration(seconds: 3));
    },
  );
}
