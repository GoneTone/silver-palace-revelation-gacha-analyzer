import 'package:flutter_test/flutter_test.dart';
import 'package:silver_palace_revelation_gacha_analyzer/models/gacha_record.dart';
import 'package:silver_palace_revelation_gacha_analyzer/services/record_merge.dart';

/// 測試輔助：[id] 寫進名稱（`n<id>`）方便斷言，`level` 預設 `id % 5`，讓同一秒的
/// 不同物品指紋也不同；time 由秒位帶入便於閱讀。
GachaRecord r(
  int id, {
  int? level,
  String type = '角色',
  String? name,
  int sec = 0,
  String lang = 'zh-Hant',
}) => GachaRecord(
  level: level ?? id % 5,
  resourceType: type,
  cardPoolType: '1001',
  name: name ?? 'n$id',
  time: DateTime(2026, 5, 21, 11, 0, sec),
  languageCode: lang,
);

/// 從 [r] 產生的名稱取回 id。
int id(GachaRecord e) => int.parse(e.name.substring(1));

/// 測試輔助：直接指定時間、level、名稱與語言。
GachaRecord rec(DateTime t, int level, String name, String lang) => GachaRecord(
  level: level,
  resourceType: '角色',
  cardPoolType: '2001',
  name: name,
  time: t,
  languageCode: lang,
);

void main() {
  group('recordsEqual', () {
    test('time 與 level 相同 → true', () {
      expect(recordsEqual(r(1, sec: 3), r(1, sec: 3)), isTrue);
    });
    test('name 不同（換語言）→ true（語言無關對齊指紋）', () {
      expect(recordsEqual(r(1, name: 'a'), r(1, name: 'b')), isTrue);
    });
    test('time 不同 → false', () {
      expect(recordsEqual(r(1, sec: 3), r(1, sec: 4)), isFalse);
    });
    test('level 不同 → false', () {
      expect(recordsEqual(r(1, level: 3), r(1, level: 4)), isFalse);
    });
  });

  group('mergeOrderedRecords 邊界', () {
    test('existing 空 → 回 fresh', () {
      final fresh = [r(3, sec: 3), r(2, sec: 2), r(1, sec: 1)];
      final merged = mergeOrderedRecords(fresh, const []);
      expect(merged.map(id), [3, 2, 1]);
    });

    test('fresh 空 → 回 existing', () {
      final existing = [r(2, sec: 2), r(1, sec: 1)];
      final merged = mergeOrderedRecords(const [], existing);
      expect(merged.map(id), [2, 1]);
    });

    test('兩者皆空 → 空', () {
      expect(mergeOrderedRecords(const [], const []), isEmpty);
    });
  });

  group('mergeOrderedRecords 增量', () {
    test('fresh 比 existing 多出新頂端 → 只接上新筆', () {
      // existing = 舊三筆；fresh = 新兩筆 + 同樣舊三筆
      final old3 = [r(30, sec: 30), r(20, sec: 20), r(10, sec: 10)];
      final fresh = [r(50, sec: 50), r(40, sec: 40), ...old3];
      final merged = mergeOrderedRecords(fresh, old3);
      expect(merged.map(id), [50, 40, 30, 20, 10]);
    });

    test('fresh == existing（無新增）→ 回原序、不重複', () {
      final list = [r(30, sec: 30), r(20, sec: 20), r(10, sec: 10)];
      final merged = mergeOrderedRecords(List.of(list), list);
      expect(merged.map(id), [30, 20, 10]);
    });

    test('新一期第一筆恰等於舊頂端（無新增）→ 不重複既有', () {
      final old3 = [r(30, sec: 30), r(20, sec: 20), r(10, sec: 10)];
      final fresh = [r(30, sec: 30), r(20, sec: 20), r(10, sec: 10)];
      final merged = mergeOrderedRecords(fresh, old3);
      expect(merged.map(id), [30, 20, 10]);
    });

    test('同十連同道具重複兩筆，anchor 仍正確對齊', () {
      // 同 time 同道具重複兩筆（sec 皆 20），不可用單筆 key
      final dupA = r(99, sec: 20);
      final dupB = r(99, sec: 20);
      final old4 = [dupA, dupB, r(10, sec: 10), r(5, sec: 5)];
      final fresh = [
        r(60, sec: 60),
        r(50, sec: 50),
        dupA,
        dupB,
        r(10, sec: 10),
        r(5, sec: 5),
      ];
      final merged = mergeOrderedRecords(fresh, old4);
      expect(merged.map(id), [60, 50, 99, 99, 10, 5]);
      expect(merged.length, 6);
    });

    test('existing 被回應從中間切斷（fresh 不含 existing 最舊段）仍以 anchor 接舊', () {
      // fresh 只回到 sec=10 為止（更舊的 sec=5 被 API 截斷未回），
      // existing 仍保有 sec=5；合併後保留 existing 尾段
      final old3 = [r(20, sec: 20), r(10, sec: 10), r(5, sec: 5)];
      final fresh = [r(40, sec: 40), r(20, sec: 20), r(10, sec: 10)];
      final merged = mergeOrderedRecords(fresh, old3);
      expect(merged.map(id), [40, 20, 10, 5]);
    });

    test('超過 API 保留期未更新（fresh 與 existing 不重疊）→ 舊紀錄全數保留', () {
      // existing 最新一筆已超出官方 6 個月範圍，fresh 只含其後的新抽。
      final old3 = [r(30, sec: 30), r(20, sec: 20), r(10, sec: 10)];
      final fresh = [r(900, sec: 50), r(800, sec: 40)];
      final merged = mergeOrderedRecords(fresh, old3);
      expect(merged.map(id), [900, 800, 30, 20, 10]);
    });

    test('existing 僅一筆、anchor 帶內同批重複，新頂端正確接上且重複不重算', () {
      // existing 只有 anchor 那一筆（A@20），maxAnchor 退為 1。fresh 在 A 之上
      // 多了兩筆更新（time 較大），且 A 所在十連在 fresh 內出現兩份相同的 A@20。
      // 對齊應落在 fresh 內第一個 A@20（band 起點），把上方兩筆當新筆接上 existing，
      // band 內第二份 A@20 屬重疊區、不可被當新筆重複前插。
      final a = r(100, sec: 20);
      final existing = [a];
      final fresh = [r(200, sec: 32), r(150, sec: 31), a, a];
      final merged = mergeOrderedRecords(fresh, existing);
      expect(merged.map(id), [200, 150, 100]);
      expect(merged.length, 3);
    });

    test('同道具更新十連（指紋相同但 time 較新）不被誤認成舊 anchor band', () {
      // existing anchor band 為 t=30 的 [A,A,B]（同十連，A 重複兩筆）。fresh 頂端
      // 是 t=31 的新十連，內含同一支 A（名稱與 level 相同但 time=31），這些新 A
      // 與舊 anchor 的 A@30 因 time 不同而不相等，anchor3 必須跳過新 band、落在真正的
      // 舊 band，否則會把新十連誤併入舊資料而錯接。
      final a = r(100, sec: 30);
      final b = r(200, sec: 30);
      final existing = [a, a, b, r(10, sec: 10)];
      final newA = r(100, sec: 31);
      final fresh = [r(300, sec: 31), newA, newA, a, a, b, r(10, sec: 10)];
      final merged = mergeOrderedRecords(fresh, existing);
      expect(merged.map(id), [300, 100, 100, 100, 100, 200, 10]);
      expect(merged.length, 7);
    });

    test('fresh 比 existing 長且重疊落在 fresh 中段，重疊區不被重複計入', () {
      // existing 只保有頂端兩筆（其餘較舊段未存），fresh 較長：頂端三筆為新、之後
      // 接上 existing 兩筆、再往下還有更舊的兩筆（這兩筆 existing 沒存到）。對齊應落在
      // fresh 中段（index 3），只取上方三筆為新並接 existing 全部，fresh 中段以下不重算。
      final existing = [r(40, sec: 40), r(30, sec: 30)];
      final fresh = [
        r(80, sec: 80),
        r(70, sec: 70),
        r(60, sec: 60),
        r(40, sec: 40),
        r(30, sec: 30),
        r(20, sec: 20),
        r(10, sec: 10),
      ];
      final merged = mergeOrderedRecords(fresh, existing);
      expect(merged.map(id), [80, 70, 60, 40, 30]);
      expect(merged.length, 5);
    });

    test('換語言重抓：existing 語言保留、只前插新筆（新語言）', () {
      final existing = [
        r(30, name: '維里奈', sec: 30, lang: 'zh-Hant'),
        r(20, name: '安可', sec: 20, lang: 'zh-Hant'),
        r(10, name: '今汐', sec: 10, lang: 'zh-Hant'),
      ];
      final fresh = [
        r(40, name: 'Carlotta', sec: 40, lang: 'en'),
        r(30, name: 'Verina', sec: 30, lang: 'en'),
        r(20, name: 'Encore', sec: 20, lang: 'en'),
        r(10, name: 'Jinhsi', sec: 10, lang: 'en'),
      ];
      final merged = mergeOrderedRecords(fresh, existing);
      expect(merged.map((e) => e.name), ['Carlotta', '維里奈', '安可', '今汐']);
      expect(merged[0].languageCode, 'en');
      expect(merged[1].languageCode, 'zh-Hant');
      expect(merged[1].name, '維里奈');
      expect(merged[3].name, '今汐');
    });
  });

  group('mergeBackupRecords', () {
    /// 斷言 [sub] 為 [full] 的子序列（保序、可不連續）。
    bool isSubseq(List<GachaRecord> sub, List<GachaRecord> full) {
      var i = 0;
      for (final f in full) {
        if (i < sub.length && recordsEqual(sub[i], f)) i++;
      }
      return i == sub.length;
    }

    test('incoming 較新且完全重疊 → 接上新頭、保留本機', () {
      final local = [r(30, sec: 30), r(20, sec: 20), r(10, sec: 10)];
      final incoming = [
        r(50, sec: 50),
        r(40, sec: 40),
        r(30, sec: 30),
        r(20, sec: 20),
        r(10, sec: 10),
      ];
      final merged = mergeBackupRecords(local, incoming);
      expect(merged.map(id), [50, 40, 30, 20, 10]);
    });

    test('incoming 較舊（補回更舊尾段）→ 保留本機、接上舊尾', () {
      final local = [r(30, sec: 30), r(20, sec: 20)];
      final incoming = [r(20, sec: 20), r(10, sec: 10), r(5, sec: 5)];
      final merged = mergeBackupRecords(local, incoming);
      expect(merged.map(id), [30, 20, 10, 5]);
    });

    test('incoming 完全包住 local（兩端都更長）→ 縫成完整聯集', () {
      final local = [r(4, sec: 4), r(3, sec: 3)];
      final incoming = [
        r(6, sec: 6),
        r(5, sec: 5),
        r(4, sec: 4),
        r(3, sec: 3),
        r(2, sec: 2),
        r(1, sec: 1),
      ];
      final merged = mergeBackupRecords(local, incoming);
      expect(merged.map(id), [6, 5, 4, 3, 2, 1]);
    });

    test('local 完全包住 incoming → 回 local、不漏不重', () {
      final local = [
        r(5, sec: 5),
        r(4, sec: 4),
        r(3, sec: 3),
        r(2, sec: 2),
        r(1, sec: 1),
      ];
      final incoming = [r(4, sec: 4), r(3, sec: 3), r(2, sec: 2)];
      final merged = mergeBackupRecords(local, incoming);
      expect(merged.map(id), [5, 4, 3, 2, 1]);
    });

    test('完全不相交（incoming 較舊）→ 全部保留、較新在前', () {
      final local = [r(30, sec: 30), r(20, sec: 20)];
      final incoming = [r(10, sec: 10), r(5, sec: 5)];
      final merged = mergeBackupRecords(local, incoming);
      expect(merged.map(id), [30, 20, 10, 5]);
    });

    test('完全不相交（incoming 較新）→ 全部保留、incoming 在前', () {
      final local = [r(10, sec: 10), r(5, sec: 5)];
      final incoming = [r(30, sec: 30), r(20, sec: 20)];
      final merged = mergeBackupRecords(local, incoming);
      expect(merged.map(id), [30, 20, 10, 5]);
    });

    test('重疊落在同十連同 time 連續段 → 段內順序不被打亂', () {
      // t=30 的十連有兩筆（id 31/32、level 不同，sec 皆 30）
      final local = [
        r(40, sec: 40),
        r(31, sec: 30),
        r(32, sec: 30),
        r(20, sec: 20),
      ];
      final incoming = [
        r(50, sec: 50),
        r(40, sec: 40),
        r(31, sec: 30),
        r(32, sec: 30),
      ];
      final merged = mergeBackupRecords(local, incoming);
      expect(merged.map(id), [50, 40, 31, 32, 20]);
    });

    test('同十連同道具重複兩筆 → 多重數保留、不誤併', () {
      final local = [r(99, sec: 20), r(99, sec: 20)];
      final incoming = [r(99, sec: 20), r(99, sec: 20)];
      final merged = mergeBackupRecords(local, incoming);
      expect(merged.map(id), [99, 99]);
      expect(merged.length, 2);
    });

    test('空 local → 回 incoming；空 incoming → 回 local', () {
      final incoming = [r(2, sec: 2), r(1, sec: 1)];
      expect(mergeBackupRecords(const [], incoming).map(id), [2, 1]);
      final local = [r(3, sec: 3)];
      expect(mergeBackupRecords(local, const []).map(id), [3]);
    });

    test('不漏資料：local 與 incoming 皆為輸出子序列', () {
      final local = [r(30, sec: 30), r(20, sec: 20)];
      final incoming = [r(20, sec: 20), r(10, sec: 10), r(5, sec: 5)];
      final merged = mergeBackupRecords(local, incoming);
      expect(isSubseq(local, merged), isTrue);
      expect(isSubseq(incoming, merged), isTrue);
    });

    test('錨點對齊但整段驗證失敗 → 退回序列合併、去重不複製', () {
      // 前 3 筆對齊（錨點命中），第 4 筆不一致（模擬損毀／非同源備份），整段驗證失敗。
      // 退回 _mergeBySupersequence：共同骨幹 t10/t9/t8 只一份，t7 與 t99 各自獨有。
      final local = [r(10, sec: 10), r(9, sec: 9), r(8, sec: 8), r(7, sec: 7)];
      final incoming = [
        r(10, sec: 10),
        r(9, sec: 9),
        r(8, sec: 8),
        r(99, sec: 7),
      ];
      final merged = mergeBackupRecords(local, incoming);
      expect(merged.map(id), [10, 9, 8, 7, 99]);
      expect(isSubseq(local, merged), isTrue);
      expect(isSubseq(incoming, merged), isTrue);
    });

    test('重疊中段缺一筆（incoming 少 t8）→ 去重不複製', () {
      final local = [
        r(10, sec: 10),
        r(9, sec: 9),
        r(8, sec: 8),
        r(7, sec: 7),
        r(6, sec: 6),
      ];
      final incoming = [
        r(10, sec: 10),
        r(9, sec: 9),
        r(7, sec: 7),
        r(6, sec: 6),
      ];
      final merged = mergeBackupRecords(local, incoming);
      expect(merged.map(id), [10, 9, 8, 7, 6]);
      expect(isSubseq(local, merged), isTrue);
      expect(isSubseq(incoming, merged), isTrue);
    });

    test('同十連 incoming 多一筆（本機中段缺）→ 補齊不複製', () {
      final local = [
        r(30, sec: 30),
        r(91, sec: 20),
        r(92, sec: 20),
        r(10, sec: 10),
      ];
      final incoming = [
        r(30, sec: 30),
        r(91, sec: 20),
        r(92, sec: 20),
        r(93, sec: 20),
        r(10, sec: 10),
      ];
      final merged = mergeBackupRecords(local, incoming);
      expect(merged.map(id), [30, 91, 92, 93, 10]);
      expect(isSubseq(local, merged), isTrue);
      expect(isSubseq(incoming, merged), isTrue);
    });

    test('Case 1 同 time 順序不一 → 封頂後不重複', () {
      // 兩份對同一 time(sec8) 的兩筆順序相反；走 Case 1 對齊但會複製，封頂後去重。
      final local = [r(1, sec: 8), r(2, sec: 8)];
      final incoming = [r(2, sec: 8), r(1, sec: 8)];
      final merged = mergeBackupRecords(local, incoming);
      expect(merged.length, 2);
      expect(merged.where((e) => id(e) == 1 && e.time.second == 8).length, 1);
      expect(merged.where((e) => id(e) == 2 && e.time.second == 8).length, 1);
    });

    test('Case 3 重複指紋 + 兩份順序不一 → 多重數封頂、無條件不重複', () {
      // 同十連 t6 內 4@6 於兩份備份順序不一致，且整體非連續（落到序列合併）。
      // SCS 本會把 4@6 複製成兩筆；封頂後每個指紋只依 max 次數輸出。
      final local = [r(4, sec: 15), r(1, sec: 12), r(4, sec: 6), r(0, sec: 6)];
      final incoming = [
        r(4, sec: 15),
        r(1, sec: 12),
        r(2, sec: 9),
        r(0, sec: 6),
        r(4, sec: 6),
      ];
      final merged = mergeBackupRecords(local, incoming);
      int countFp(int fpId, int sec) =>
          merged.where((e) => id(e) == fpId && e.time.second == sec).length;
      expect(merged.map(id), [4, 1, 2, 4, 0]);
      expect(merged.length, 5); // 無複製
      expect(countFp(4, 6), 1); // 重複指紋只一份（非兩份）
      expect(countFp(0, 6), 1);
      expect(countFp(2, 9), 1); // incoming 獨有，補入
    });
  });

  group('Silver Palace alignment', () {
    test('records fetched in another language align with stored ones', () {
      final t1 = DateTime(2026, 12, 15, 11, 1, 12);
      final t0 = DateTime(2026, 12, 14, 13, 19, 51);
      final existing = [
        rec(t1, 2, '法索', 'zh-Hant'),
        rec(t0, 1, '阿芙', 'zh-Hant'),
      ];
      final fresh = [
        rec(DateTime(2026, 12, 16), 0, 'The Coin Mystery', 'en'),
        rec(t1, 2, 'Faso', 'en'),
        rec(t0, 1, 'Alf', 'en'),
      ];
      final merged = mergeOrderedRecords(fresh, existing);
      expect(merged.map((r) => r.name), ['The Coin Mystery', '法索', '阿芙']);
    });

    test(
      'ten-pull with repeated (time, level) merges without loss or duplicates',
      () {
        final a = DateTime(2026, 12, 15, 11, 1, 12);
        final b = DateTime(2026, 12, 16, 9);
        List<GachaRecord> tenPull(DateTime t) => [
          for (final l in [0, 2, 0, 1, 0, 3, 0, 2, 0, 0])
            rec(t, l, 'n$l', 'zh-Hant'),
        ];
        final existing = tenPull(a);
        final fresh = [...tenPull(b), ...tenPull(a)];
        expect(mergeOrderedRecords(fresh, existing), hasLength(20));
        expect(mergeBackupRecords(existing, fresh), hasLength(20));
        expect(mergeBackupRecords(fresh, existing), hasLength(20));
      },
    );

    test(
      'partial fresh page from an early stop aligns onto stored records',
      () {
        // 抓取在碰到本機已有的紀錄後就停止翻頁：fresh 只有 5 筆新的加上本機最新 3 筆。
        final existing = [
          for (var i = 0; i < 30; i++)
            rec(
              DateTime(2026, 12, 1).subtract(Duration(hours: i)),
              i % 4,
              'old$i',
              'zh-Hant',
            ),
        ];
        final fresh = [
          for (var i = 5; i > 0; i--)
            rec(DateTime(2026, 12, 2, i), 0, 'new$i', 'zh-Hant'),
          ...existing.take(3),
        ];
        final merged = mergeOrderedRecords(fresh, existing);
        expect(merged, hasLength(35));
        expect(merged.skip(5).map((r) => r.name), existing.map((r) => r.name));
      },
    );
  });

  group('hasRetentionGap', () {
    /// 測試輔助：以伺服器牆上時間的日期造一筆紀錄。
    GachaRecord at(int month, int day) =>
        rec(DateTime(2026, month, day, 12), 0, 'x', 'zh-Hant');
    final now = DateTime.utc(2026, 12, 14);

    test('上次更新超過保留期且新舊不重疊 → true', () {
      expect(
        hasRetentionGap(
          fresh: [at(11, 1), at(8, 1)],
          existing: [at(3, 1)],
          lastSynced: DateTime.utc(2026, 3, 2),
          now: now,
        ),
        isTrue,
      );
    });

    test('上次更新仍在保留期內（池子久未抽後再抽）→ false', () {
      expect(
        hasRetentionGap(
          fresh: [at(11, 1)],
          existing: [at(3, 1)],
          lastSynced: DateTime.utc(2026, 9, 1),
          now: now,
        ),
        isFalse,
      );
    });

    test('新舊有重疊 → false', () {
      expect(
        hasRetentionGap(
          fresh: [at(11, 1), at(6, 1)],
          existing: [at(6, 1), at(3, 1)],
          lastSynced: DateTime.utc(2026, 3, 2),
          now: now,
        ),
        isFalse,
      );
    });

    test('fresh 或 existing 為空 → false', () {
      final old = DateTime.utc(2026, 1, 1);
      expect(
        hasRetentionGap(
          fresh: [],
          existing: [at(3, 1)],
          lastSynced: old,
          now: now,
        ),
        isFalse,
      );
      expect(
        hasRetentionGap(
          fresh: [at(11, 1)],
          existing: [],
          lastSynced: old,
          now: now,
        ),
        isFalse,
      );
    });

    test('server UTC offset is applied to both sides of the gap check', () {
      // existing 最新一筆與 fresh 最舊一筆相差 1 小時；兩邊用同一個時區換算，結論不變。
      final now = DateTime.utc(2027, 9, 1);
      final existing = [rec(DateTime(2027, 1, 1, 10), 0, 'x', 'zh-Hant')];
      final fresh = [rec(DateTime(2027, 1, 1, 11), 0, 'x', 'zh-Hant')];
      final lastSynced = DateTime.utc(2027, 1, 1, 3);
      for (final offset in [
        Duration.zero,
        const Duration(hours: 8),
        const Duration(hours: -5),
      ]) {
        expect(
          hasRetentionGap(
            fresh: fresh,
            existing: existing,
            lastSynced: lastSynced,
            now: now,
            serverUtcOffset: offset,
          ),
          isTrue,
        );
      }
    });
  });
}
