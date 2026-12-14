import 'dart:math' as math;

import 'radix_trie.dart';

class FuzzyMatcher {
  FuzzyMatcher._();

  static int maxEditDistance(String query) {
    final length = query.trim().length;
    if (length <= 3) return 0;
    if (length <= 5) return 1;
    return 2;
  }

  static List<int> fuzzyPrefixSearch(
    RadixTrie trie,
    String query, {
    int limit = 10,
  }) {
    final cleanQuery = RadixTrie.normalizeKey(query);
    final maxDistance = maxEditDistance(cleanQuery);
    if (cleanQuery.isEmpty || maxDistance == 0) return const [];

    final queryUnits = cleanQuery.codeUnits;
    final queryLen = queryUnits.length;
    final initialRow = List<int>.generate(queryLen + 1, (i) => i);

    final bestByPoiId = <int, (int distance, int prominence)>{};

    void dfs(TrieNode node, int prefixLen, List<int> prevRow) {
      var currentRow = prevRow;
      var currentLen = prefixLen;
      var matchedAtTargetLen = false;
      var bestDistanceAtTargetLen = maxDistance + 1;

      final edge = node.edge;
      for (var i = 0; i < edge.length; i++) {
        if (currentLen >= queryLen) {
          // Đã so sánh đủ độ dài prefix = queryLen, không cần tính thêm
          break;
        }
        final ch = edge.codeUnitAt(i);
        currentLen++;

        final nextRow = List<int>.filled(queryLen + 1, 0);
        nextRow[0] = currentLen;
        var rowMin = currentLen;

        for (var j = 1; j <= queryLen; j++) {
          final insertCost = nextRow[j - 1] + 1;
          final deleteCost = currentRow[j] + 1;
          final replaceCost =
              currentRow[j - 1] + (queryUnits[j - 1] == ch ? 0 : 1);
          final cell = math.min(insertCost, math.min(deleteCost, replaceCost));
          nextRow[j] = cell;
          if (cell < rowMin) rowMin = cell;
        }

        // Branch-and-bound pruning: mọi nhánh con đều có distance >= rowMin
        if (rowMin > maxDistance) {
          return;
        }
        currentRow = nextRow;

        if (currentLen == queryLen) {
          final dist = currentRow[queryLen];
          if (dist <= maxDistance) {
            matchedAtTargetLen = true;
            bestDistanceAtTargetLen = dist;
          }
          break;
        }
      }

      // Kiểm tra nếu chính node này khớp (độ dài ngắn hơn hoặc bằng queryLen)
      final nodeDistance = matchedAtTargetLen
          ? bestDistanceAtTargetLen
          : currentRow[queryLen];
      if (currentLen > 0 &&
          nodeDistance <= maxDistance &&
          node.topResults.isNotEmpty) {
        for (final result in node.topResults) {
          final existing = bestByPoiId[result.poiId];
          if (existing == null ||
              nodeDistance < existing.$1 ||
              (nodeDistance == existing.$1 && result.prominence > existing.$2)) {
            bestByPoiId[result.poiId] = (nodeDistance, result.prominence);
          }
        }
      }

      // Nếu đã đạt độ dài queryLen, topResults của node hiện tại đã chứa
      // top-K kết quả của toàn bộ subtree bên dưới nên không cần đi sâu thêm.
      if (currentLen >= queryLen) {
        return;
      }

      for (final child in node.children.values) {
        dfs(child, currentLen, currentRow);
      }
    }

    dfs(trie.root, 0, initialRow);

    if (bestByPoiId.isEmpty) return const [];

    final sorted = bestByPoiId.entries.toList()
      ..sort((a, b) {
        final distanceComparison = a.value.$1.compareTo(b.value.$1);
        return distanceComparison == 0
            ? b.value.$2.compareTo(a.value.$2)
            : distanceComparison;
      });
    return sorted.take(limit).map((e) => e.key).toList(growable: false);
  }
}
