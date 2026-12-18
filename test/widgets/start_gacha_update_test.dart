import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:silver_palace_revelation_gacha_analyzer/l10n/generated/app_localizations.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/banner_storage.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/gacha_repository.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/localization_metadata.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/platform.dart';
import 'package:silver_palace_revelation_gacha_analyzer/state/settings.dart';
import 'package:silver_palace_revelation_gacha_analyzer/theme/app_theme.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/cards/account_management.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/start_gacha_update.dart';
import 'package:silver_palace_revelation_gacha_analyzer/widgets/uid_indicator.dart';

/// 已有一個帳號、記錄更新呼叫次數的 repository 替身。
class _Repo extends GachaRepository {
  /// [update] 被呼叫的次數。
  int updates = 0;

  /// [forceRecaptureAndUpdate] 被呼叫的次數。
  int recaptures = 0;

  @override
  GachaState build() => GachaState(
    activeUid: '701000000',
    byUid: {
      '701000000': BannerStorage(
        playerId: '701000000',
        languageCode: 'zh-Hant',
        lastUpdated: DateTime.utc(2026, 12, 1),
        banners: const {},
      ),
    },
    isBootstrapping: false,
  );

  @override
  Future<void> update({bool afterPairing = false}) async => updates++;

  @override
  Future<void> forceRecaptureAndUpdate() async => recaptures++;
}

/// 直接呼叫 [startGachaUpdate] 的按鈕。
class _StartButton extends ConsumerWidget {
  /// 建立 [_StartButton]；[recapture] 轉交給 [startGachaUpdate]。
  const _StartButton({this.recapture = false});

  /// 是否走重新擷取。
  final bool recapture;

  @override
  Widget build(BuildContext context, WidgetRef ref) => TextButton(
    onPressed: () => startGachaUpdate(context, ref, recapture: recapture),
    child: const Text('start'),
  );
}

void main() {
  late _Repo repo;

  /// 以 [child] 開一個畫面；[android] 決定平台分支。
  Future<AppLocalizations> pump(
    WidgetTester tester,
    Widget child, {
    required bool android,
  }) async {
    SharedPreferences.setMockInitialValues({});
    repo = _Repo();
    final container = ProviderContainer(
      overrides: [
        gachaRepositoryProvider.overrideWith(() => repo),
        isAndroidProvider.overrideWithValue(android),
      ],
    );
    addTearDown(container.dispose);
    await tester.runAsync(
      () => container.read(settingsProvider.notifier).waitForLoad(),
    );
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          localizationsDelegates: appLocalizationsDelegates,
          supportedLocales: AppLocalizations.supportedLocales,
          locale: const Locale('zh', 'Hant'),
          theme: buildDarkTheme(),
          home: Scaffold(body: Center(child: child)),
        ),
      ),
    );
    await tester.pumpAndSettle();
    return AppLocalizations.of(tester.element(find.byWidget(child)))!;
  }

  testWidgets(
    'Android: startGachaUpdate shows the unavailable dialog and never starts an update',
    (tester) async {
      final l = await pump(tester, const _StartButton(), android: true);

      await tester.tap(find.text('start'));
      await tester.pumpAndSettle();

      expect(find.text(l.androidUpdateUnavailableTitle), findsOneWidget);
      expect(find.text(l.androidUpdateUnavailableBody), findsOneWidget);
      expect(repo.updates, 0);
    },
  );

  testWidgets('Android: account add shows the unavailable dialog', (
    tester,
  ) async {
    final l = await pump(tester, const AccountManagement(), android: true);

    await tester.tap(find.widgetWithText(FilledButton, l.accountAdd));
    await tester.pumpAndSettle();

    expect(find.text(l.androidUpdateUnavailableTitle), findsOneWidget);
    expect(repo.recaptures, 0);
  });

  testWidgets('Android: uid menu account add shows the unavailable dialog', (
    tester,
  ) async {
    final l = await pump(tester, const UidIndicator(), android: true);

    await tester.tap(find.byType(AccountTriggerButton));
    await tester.pumpAndSettle();
    await tester.tap(find.text(l.accountAdd).last);
    await tester.pumpAndSettle();

    expect(find.text(l.androidUpdateUnavailableTitle), findsOneWidget);
    expect(repo.recaptures, 0);
  });

  testWidgets('desktop: startGachaUpdate calls update', (tester) async {
    final l = await pump(tester, const _StartButton(), android: false);

    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();

    expect(repo.updates, 1);
    expect(find.text(l.androidUpdateUnavailableTitle), findsNothing);
  });

  testWidgets('desktop: recapture calls forceRecaptureAndUpdate', (
    tester,
  ) async {
    final l = await pump(
      tester,
      const _StartButton(recapture: true),
      android: false,
    );

    await tester.tap(find.text('start'));
    await tester.pumpAndSettle();

    expect(repo.recaptures, 1);
    expect(repo.updates, 0);
    expect(find.text(l.androidUpdateUnavailableTitle), findsNothing);
  });
}
