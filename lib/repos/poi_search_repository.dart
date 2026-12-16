part of 'poi_repository.dart';

mixin _PoiTextSearch on _PoiRepositoryCore {
  @override
  Future<List<PoiModel>> searchByNamePrefix(
    String query, {
    int limit = 80,
    String? provinceCode,
  }) async {
    if (!Validator.instance.isValidSearchQuery(query) || limit <= 0) {
      return const [];
    }
    final db = await _getDb();
    return _querySupport.searchNamePrefix(
      db,
      query,
      limit: limit,
      provinceCode: provinceCode,
    );
  }

  @override
  Future<List<PoiModel>> searchByName(String query, {int limit = 20}) async {
    if (!Validator.instance.isValidSearchQuery(query)) {
      return [];
    }

    final matchedSovereign = _querySupport.matchSovereignPois(query);
    final cleanQuery = _querySupport.sanitizeFtsQuery(query);
    if (cleanQuery.isEmpty) return matchedSovereign;

    final db = await _getDb();
    final words = cleanQuery
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final nameTerms = words.map((w) => '"$w"*').join(' AND ');
    final ftsPattern = words.length > 1
        ? '(name: "$cleanQuery"* OR name: ($nameTerms))'
        : 'name: "$cleanQuery"*';

    if (!await _querySupport.supportsFts5(db)) {
      final fallback = await _querySupport.searchNamePrefix(db, query, limit: limit);
      return [...matchedSovereign, ...fallback].take(limit).toList();
    }

    try {
      final List<Map<String, dynamic>> results = await db.rawQuery(
        '''
        SELECT p.*
        FROM poi_fts f
        JOIN poi p ON f.rowid = p.id
        WHERE poi_fts MATCH ?
        ORDER BY bm25(poi_fts) ASC
        LIMIT ?
        ''',
        [ftsPattern, limit],
      );

      final dbPois = results.map(PoiModel.fromMap).toList();
      return [...matchedSovereign, ...dbPois].take(limit).toList();
    } catch (error) {
      DLog.warning('[PoiSearch] FTS name query failed', error);
      final fallback = await _querySupport.searchNamePrefix(db, query, limit: limit);
      return [...matchedSovereign, ...fallback].take(limit).toList();
    }
  }

  @override
  Future<List<PoiModel>> searchByNameAscii(String query,
      {int limit = 20}) async {
    if (!Validator.instance.isValidSearchQuery(query)) {
      return [];
    }

    final matchedSovereign = _querySupport.matchSovereignPois(query);
    final asciiQuery = AppUtils.instance.toAscii(query);
    final cleanQuery = _querySupport.sanitizeFtsQuery(asciiQuery);
    if (cleanQuery.isEmpty) return matchedSovereign;

    final db = await _getDb();
    final words = cleanQuery
        .split(RegExp(r'\s+'))
        .where((w) => w.isNotEmpty)
        .toList();
    final tokenPattern = words.map((w) => '"$w"*').join(' AND ');
    final ftsPattern = words.length > 1
        ? '(name_ascii: "$cleanQuery"* OR name_ascii: ($tokenPattern))'
        : 'name_ascii: "$cleanQuery"*';

    if (!await _querySupport.supportsFts5(db)) {
      final fallback = await _querySupport.searchNamePrefix(db, query, limit: limit);
      return [...matchedSovereign, ...fallback].take(limit).toList();
    }

    try {
      final List<Map<String, dynamic>> results = await db.rawQuery(
        '''
        SELECT p.*
        FROM poi_fts f
        JOIN poi p ON f.rowid = p.id
        WHERE poi_fts MATCH ?
        ORDER BY bm25(poi_fts) ASC
        LIMIT ?
        ''',
        [ftsPattern, limit],
      );

      final dbPois = results.map(PoiModel.fromMap).toList();
      return [...matchedSovereign, ...dbPois].take(limit).toList();
    } catch (error) {
      DLog.warning('[PoiSearch] FTS ASCII query failed', error);
      final fallback = await _querySupport.searchNamePrefix(db, query, limit: limit);
      return [...matchedSovereign, ...fallback].take(limit).toList();
    }
  }

  @override
  Future<List<PoiModel>> search(String query, {int limit = 20}) async {
    if (!Validator.instance.isValidSearchQuery(query)) {
      return [];
    }

    final cleanQuery = query.trim();
    if (!_cacheEnabled) {
      final base = await _searchUncached(cleanQuery, limit: limit);
      return _mergeLocalContributions(
        basePois: base,
        query: cleanQuery,
        limit: limit,
      );
    }

    final key = _querySupport.searchCacheKey(cleanQuery, limit: limit);
    final cached = _searchCache.getPois(key, limit: limit);
    if (cached != null) {
      return _mergeLocalContributions(
        basePois: cached,
        query: cleanQuery,
        limit: limit,
      );
    }

    final pending = _PoiRepositoryCore._inFlightSearches[key];
    if (pending != null) {
      final base = List<PoiModel>.of(await pending);
      return _mergeLocalContributions(
        basePois: base,
        query: cleanQuery,
        limit: limit,
      );
    }

    final future = _searchUncached(cleanQuery, limit: limit);
    _PoiRepositoryCore._inFlightSearches[key] = future;
    try {
      final results = await future;
      _searchCache.putPois(key, results);
      return _mergeLocalContributions(
        basePois: results,
        query: cleanQuery,
        limit: limit,
      );
    } finally {
      if (identical(_PoiRepositoryCore._inFlightSearches[key], future)) {
        _PoiRepositoryCore._inFlightSearches.remove(key);
      }
    }
  }

  Future<List<PoiModel>> _searchUncached(
    String query, {
    required int limit,
  }) async {
    if (!Validator.instance.isValidSearchQuery(query)) {
      return [];
    }

    final nameResults = Validator.instance.hasDiacritics(query)
        ? await searchByName(query, limit: limit)
        : await searchByNameAscii(query, limit: limit);

    final parsed = AddressParser.instance.parse(query);
    final hasAddressParts = parsed.hasHouseNo ||
        parsed.hasStreet ||
        RegExp(r'\d').hasMatch(query);

    if (nameResults.isNotEmpty && !hasAddressParts) {
      return nameResults;
    }

    final addressResults = await _searchByAddressFallback(
      query,
      parsed,
      limit: limit,
    );
    if (addressResults.isEmpty) return nameResults;

    final merged = <PoiModel>[];
    final seen = <String>{};
    for (final poi in [...nameResults, ...addressResults]) {
      final key = '${poi.id ?? ''}|${poi.osmId}|${poi.name}';
      if (seen.add(key)) {
        merged.add(poi);
        if (merged.length >= limit) break;
      }
    }
    return merged;
  }

  Future<List<PoiModel>> _searchByAddressFallback(
    String rawQuery,
    ParsedAddress parsed, {
    required int limit,
  }) async {
    final db = await _getDb();
    String norm(String? value) =>
        AppUtils.instance.toAscii(value ?? '').toLowerCase().trim();

    var houseAscii = norm(parsed.houseNo);
    var streetOrCore = norm(
      (parsed.street != null && parsed.street!.trim().isNotEmpty)
          ? parsed.street
          : parsed.freeText,
    );

    // Loại bỏ tiền tố phổ biến ("so ", "duong ") và số nhà nếu còn dính ở đầu streetOrCore
    streetOrCore = streetOrCore
        .replaceFirst(RegExp(r'^(so\s+)'), '')
        .replaceFirst(RegExp(r'^(duong|pho)\s+'), '')
        .trim();
    if (houseAscii.isNotEmpty &&
        (streetOrCore == houseAscii ||
            streetOrCore.startsWith('$houseAscii '))) {
      streetOrCore = streetOrCore
          .substring(houseAscii.length)
          .trim()
          .replaceFirst(RegExp(r'^(duong|pho)\s+'), '')
          .trim();
    }

    // Nếu parser chưa tách được số nhà nhưng rawQuery có dạng "[số] 201B ..."
    if (houseAscii.isEmpty) {
      final rawNorm = norm(rawQuery).replaceFirst(RegExp(r'^so\s+'), '').trim();
      final match = RegExp(r'^(\d+[a-z0-9/-]*)\s+(.+)$').firstMatch(rawNorm);
      if (match != null) {
        houseAscii = match.group(1)!.trim();
        if (streetOrCore.isEmpty || streetOrCore.startsWith(houseAscii)) {
          streetOrCore = match
              .group(2)!
              .replaceFirst(RegExp(r'^(duong|pho)\s+'), '')
              .trim();
        }
      }
    }

    if (houseAscii.isEmpty && streetOrCore.isEmpty) {
      return const [];
    }

    final rows = <Map<String, dynamic>>[];

    // 1. Nếu có số nhà, truy vấn trực tiếp theo housenumber (không bị ảnh hưởng dấu ở street)
    if (houseAscii.isNotEmpty) {
      rows.addAll(await db.rawQuery(
        'SELECT * FROM poi WHERE LOWER(housenumber) = ? LIMIT 200',
        [houseAscii],
      ));
    }

    // 2. Bổ sung kết quả từ FTS5 nếu cần
    if (rows.isEmpty && await _querySupport.supportsFts5(db)) {
      final ftsTerms = <String>[
        if (houseAscii.isNotEmpty) _querySupport.sanitizeFtsQuery(houseAscii),
        if (streetOrCore.isNotEmpty)
          ..._querySupport
              .sanitizeFtsQuery(streetOrCore)
              .split(RegExp(r'\s+'))
              .where((w) => w.isNotEmpty),
      ];
      if (ftsTerms.isNotEmpty) {
        final pattern = ftsTerms.map((w) => '"$w"*').join(' AND ');
        try {
          rows.addAll(await db.rawQuery(
            '''
            SELECT p.*
            FROM poi_fts f
            JOIN poi p ON f.rowid = p.id
            WHERE poi_fts MATCH ?
            ORDER BY bm25(poi_fts) ASC
            LIMIT 100
            ''',
            [pattern],
          ));
        } catch (error) {
          DLog.warning('[PoiSearch] Address FTS query failed', error);
        }
      }
    }

    // 3. Bổ sung lọc SQL theo street/name_ascii nếu vẫn rỗng
    if (rows.isEmpty && streetOrCore.isNotEmpty) {
      rows.addAll(await db.rawQuery(
        '''
        SELECT * FROM poi
        WHERE LOWER(name_ascii) LIKE ?
           OR LOWER(street) LIKE ?
           OR LOWER(address) LIKE ?
        LIMIT 200
        ''',
        ['%$streetOrCore%', '%$streetOrCore%', '%$streetOrCore%'],
      ));
    }

    bool matchesProvince(Map<String, dynamic> row, PoiModel poi) {
      final targetProvince = norm(parsed.provinceName);
      if (targetProvince.isEmpty) return true;
      final aliases = row['admin_aliases']?.toString();
      final hay = '${norm(poi.city)} ${norm(poi.address)} ${norm(aliases)}';
      if (hay.contains(targetProvince)) return true;
      final code = parsed.provinceCode;
      if (code != null && poi.provinceCode == code) return true;
      return false;
    }

    final exactAddressMatches = <PoiModel>[];
    final coreAddressMatches = <PoiModel>[];
    final streetOnlyMatches = <PoiModel>[];

    final streetTokens = streetOrCore
        .split(RegExp(r'\s+'))
        .where((t) => t.isNotEmpty)
        .toList(growable: false);

    for (final row in rows) {
      final poi = PoiModel.fromMap(row);
      final poiHouse = norm(poi.housenumber);
      final poiStreet = norm(poi.street);
      final poiAddress = norm(poi.address);
      final poiName = norm(poi.nameAscii.isNotEmpty ? poi.nameAscii : poi.name);
      final poiAliases = norm(row['admin_aliases']?.toString());
      final fullHaystack =
          '$poiName $poiStreet $poiAddress ${norm(poi.city)} $poiAliases';

      final streetMatched = streetOrCore.isEmpty ||
          poiStreet.contains(streetOrCore) ||
          poiAddress.contains(streetOrCore) ||
          poiName.contains(streetOrCore) ||
          (streetTokens.isNotEmpty &&
              streetTokens.every(fullHaystack.contains));
      if (!streetMatched) continue;

      final houseMatched = houseAscii.isEmpty ||
          poiHouse == houseAscii ||
          poiAddress.contains(houseAscii) ||
          poiName.contains(houseAscii);

      if (houseMatched) {
        if (matchesProvince(row, poi)) {
          exactAddressMatches.add(poi);
        } else {
          coreAddressMatches.add(poi);
        }
      } else if (streetOrCore.isNotEmpty && poi.category == 'street') {
        streetOnlyMatches.add(poi);
      }
    }

    if (exactAddressMatches.isNotEmpty) {
      return exactAddressMatches.take(limit).toList(growable: false);
    }
    if (coreAddressMatches.isNotEmpty) {
      return coreAddressMatches.take(limit).toList(growable: false);
    }
    if (streetOnlyMatches.isNotEmpty) {
      return streetOnlyMatches.take(limit).toList(growable: false);
    }

    // Fallback cuối: nếu có tên đường mà thiếu số nhà trong DB, tìm theo tên đường
    if (streetOrCore.isNotEmpty) {
      return searchByNameAscii(streetOrCore, limit: limit);
    }
    return const [];
  }

}
