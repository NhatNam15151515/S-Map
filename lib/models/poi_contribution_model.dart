import 'package:equatable/equatable.dart';
import 'poi_model.dart';

/// Loại thao tác đóng góp thông tin địa điểm (POI) của người dùng.
enum PoiContributionAction {
  create,
  update;

  static PoiContributionAction fromString(String? raw) {
    switch (raw?.trim().toLowerCase()) {
      case 'update':
        return PoiContributionAction.update;
      case 'create':
      default:
        return PoiContributionAction.create;
    }
  }

  String toJsonString() {
    switch (this) {
      case PoiContributionAction.create:
        return 'create';
      case PoiContributionAction.update:
        return 'update';
    }
  }
}

/// Dữ liệu thuần một bản ghi thêm mới hoặc chỉnh sửa thông tin địa điểm (POI)
/// lưu cục bộ (Offline-First Hive, Issue #147).
class PoiContributionModel extends Equatable {
  final String id;

  /// Key định danh của POI gốc (từ `PoiCategoryHelper.getPoiKey`) khi `actionType == update`.
  /// Bằng `null` khi người dùng thêm địa điểm mới (`actionType == create`).
  final String? targetPoiKey;
  final PoiContributionAction actionType;
  final String name;
  final String nameAscii;
  final String? category;
  final String? subCategory;
  final double lat;
  final double lon;
  final String? address;
  final String? street;
  final String? houseNumber;
  final String? phone;
  final String? openingHours;
  final String? note;
  final bool isSynced;
  final DateTime updatedAt;

  const PoiContributionModel({
    required this.id,
    this.targetPoiKey,
    required this.actionType,
    required this.name,
    required this.nameAscii,
    this.category,
    this.subCategory,
    required this.lat,
    required this.lon,
    this.address,
    this.street,
    this.houseNumber,
    this.phone,
    this.openingHours,
    this.note,
    this.isSynced = false,
    required this.updatedAt,
  });

  /// Tạo nhanh bản ghi với `nameAscii` tự động chuẩn hóa bỏ dấu tiếng Việt.
  factory PoiContributionModel.normalized({
    required String id,
    String? targetPoiKey,
    required PoiContributionAction actionType,
    required String name,
    String? category,
    String? subCategory,
    required double lat,
    required double lon,
    String? address,
    String? street,
    String? houseNumber,
    String? phone,
    String? openingHours,
    String? note,
    bool isSynced = false,
    DateTime? updatedAt,
  }) {
    final trimmedName = name.trim();
    return PoiContributionModel(
      id: id,
      targetPoiKey: targetPoiKey?.trim().isEmpty == true
          ? null
          : targetPoiKey?.trim(),
      actionType: actionType,
      name: trimmedName,
      nameAscii: stripVietnameseDiacritics(trimmedName),
      category: _cleanOptional(category),
      subCategory: _cleanOptional(subCategory),
      lat: lat,
      lon: lon,
      address: _cleanOptional(address),
      street: _cleanOptional(street),
      houseNumber: _cleanOptional(houseNumber),
      phone: _cleanOptional(phone),
      openingHours: _cleanOptional(openingHours),
      note: _cleanOptional(note),
      isSynced: isSynced,
      updatedAt: updatedAt ?? DateTime.now(),
    );
  }

  static String? _cleanOptional(String? value) {
    final trimmed = value?.trim();
    return (trimmed == null || trimmed.isEmpty) ? null : trimmed;
  }

  /// Chuẩn hóa chuỗi tiếng Việt về dạng ASCII chữ thường phục vụ tìm kiếm offline.
  static String stripVietnameseDiacritics(String input) {
    const vietnameseMap = <String, String>{
      'à': 'a', 'á': 'a', 'ạ': 'a', 'ả': 'a', 'ã': 'a',
      'â': 'a', 'ầ': 'a', 'ấ': 'a', 'ậ': 'a', 'ẩ': 'a', 'ẫ': 'a',
      'ă': 'a', 'ằ': 'a', 'ắ': 'a', 'ặ': 'a', 'ẳ': 'a', 'ẵ': 'a',
      'è': 'e', 'é': 'e', 'ẹ': 'e', 'ẻ': 'e', 'ẽ': 'e',
      'ê': 'e', 'ề': 'e', 'ế': 'e', 'ệ': 'e', 'ể': 'e', 'ễ': 'e',
      'ì': 'i', 'í': 'i', 'ị': 'i', 'ỉ': 'i', 'ĩ': 'i',
      'ò': 'o', 'ó': 'o', 'ọ': 'o', 'ỏ': 'o', 'õ': 'o',
      'ô': 'o', 'ồ': 'o', 'ố': 'o', 'ộ': 'o', 'ổ': 'o', 'ỗ': 'o',
      'ơ': 'o', 'ờ': 'o', 'ớ': 'o', 'ợ': 'o', 'ở': 'o', 'ỡ': 'o',
      'ù': 'u', 'ú': 'u', 'ụ': 'u', 'ủ': 'u', 'ũ': 'u',
      'ư': 'u', 'ừ': 'u', 'ứ': 'u', 'ự': 'u', 'ử': 'u', 'ữ': 'u',
      'ỳ': 'y', 'ý': 'y', 'ỵ': 'y', 'ỷ': 'y', 'ỹ': 'y',
      'đ': 'd',
    };

    final lower = input.toLowerCase();
    final buffer = StringBuffer();
    for (int i = 0; i < lower.length; i++) {
      final ch = lower[i];
      buffer.write(vietnameseMap[ch] ?? ch);
    }
    return buffer.toString().replaceAll(RegExp(r'\s+'), ' ').trim();
  }

  /// Chuyển đổi sang [PoiModel] để hiển thị ngay trên bản đồ, tìm kiếm và dẫn đường.
  PoiModel toPoiModel() {
    final fullAddress = _composeDisplayAddress();
    return PoiModel(
      osmId: targetPoiKey ?? 'local:$id',
      name: name,
      nameAscii: nameAscii.isNotEmpty
          ? nameAscii
          : stripVietnameseDiacritics(name),
      category: category,
      subCategory: subCategory,
      lat: lat,
      lon: lon,
      address: fullAddress,
      street: street,
      housenumber: houseNumber,
      prominence: 5,
      adminSource: 'user_local',
    );
  }

  /// Áp dụng các trường người dùng đã chỉnh sửa đè lên [base] POI gốc.
  PoiModel applyTo(PoiModel base) {
    final fullAddress = _composeDisplayAddress() ?? base.address;
    return PoiModel(
      id: base.id,
      osmId: base.osmId,
      name: name.isNotEmpty ? name : base.name,
      nameAscii: nameAscii.isNotEmpty
          ? nameAscii
          : (name.isNotEmpty ? stripVietnameseDiacritics(name) : base.nameAscii),
      category: category ?? base.category,
      subCategory: subCategory ?? base.subCategory,
      lat: lat,
      lon: lon,
      address: fullAddress,
      street: street ?? base.street,
      housenumber: houseNumber ?? base.housenumber,
      city: base.city,
      prominence: base.prominence,
      provinceCode: base.provinceCode,
      provinceLegacyCode: base.provinceLegacyCode,
      districtCode: base.districtCode,
      streetId: base.streetId,
      streetCore: base.streetCore,
      houseNo: houseNumber ?? base.houseNo,
      houseNoMain: base.houseNoMain,
      adminSource: 'user_local',
      scope: base.scope,
    );
  }

  String? _composeDisplayAddress() {
    if (address != null && address!.isNotEmpty) return address;
    final parts = <String>[
      if (houseNumber != null && houseNumber!.isNotEmpty) houseNumber!,
      if (street != null && street!.isNotEmpty) street!,
    ];
    return parts.isEmpty ? null : parts.join(' ');
  }

  PoiContributionModel copyWith({
    String? id,
    String? targetPoiKey,
    bool clearTargetPoiKey = false,
    PoiContributionAction? actionType,
    String? name,
    String? nameAscii,
    String? category,
    String? subCategory,
    double? lat,
    double? lon,
    String? address,
    String? street,
    String? houseNumber,
    String? phone,
    String? openingHours,
    String? note,
    bool? isSynced,
    DateTime? updatedAt,
  }) {
    final nextName = name ?? this.name;
    return PoiContributionModel(
      id: id ?? this.id,
      targetPoiKey: clearTargetPoiKey
          ? null
          : (targetPoiKey ?? this.targetPoiKey),
      actionType: actionType ?? this.actionType,
      name: nextName,
      nameAscii: nameAscii ??
          (name != null ? stripVietnameseDiacritics(nextName) : this.nameAscii),
      category: category ?? this.category,
      subCategory: subCategory ?? this.subCategory,
      lat: lat ?? this.lat,
      lon: lon ?? this.lon,
      address: address ?? this.address,
      street: street ?? this.street,
      houseNumber: houseNumber ?? this.houseNumber,
      phone: phone ?? this.phone,
      openingHours: openingHours ?? this.openingHours,
      note: note ?? this.note,
      isSynced: isSynced ?? this.isSynced,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, dynamic> toMap() {
    return {
      'id': id,
      if (targetPoiKey != null) 'targetPoiKey': targetPoiKey,
      'actionType': actionType.toJsonString(),
      'name': name,
      'nameAscii': nameAscii,
      if (category != null) 'category': category,
      if (subCategory != null) 'subCategory': subCategory,
      'lat': lat,
      'lon': lon,
      if (address != null) 'address': address,
      if (street != null) 'street': street,
      if (houseNumber != null) 'houseNumber': houseNumber,
      if (phone != null) 'phone': phone,
      if (openingHours != null) 'openingHours': openingHours,
      if (note != null) 'note': note,
      'isSynced': isSynced,
      'updatedAt': updatedAt.toIso8601String(),
    };
  }

  factory PoiContributionModel.fromMap(Map<dynamic, dynamic> map) {
    final name = map['name']?.toString() ?? '';
    final rawAscii = map['nameAscii']?.toString() ?? '';
    return PoiContributionModel(
      id: map['id']?.toString() ?? '',
      targetPoiKey: map['targetPoiKey']?.toString(),
      actionType: PoiContributionAction.fromString(
        map['actionType']?.toString(),
      ),
      name: name,
      nameAscii: rawAscii.isNotEmpty
          ? rawAscii
          : stripVietnameseDiacritics(name),
      category: map['category']?.toString(),
      subCategory: map['subCategory']?.toString(),
      lat: (map['lat'] as num?)?.toDouble() ?? 0.0,
      lon: (map['lon'] as num?)?.toDouble() ?? 0.0,
      address: map['address']?.toString(),
      street: map['street']?.toString(),
      houseNumber: map['houseNumber']?.toString(),
      phone: map['phone']?.toString(),
      openingHours: map['openingHours']?.toString(),
      note: map['note']?.toString(),
      isSynced: map['isSynced'] == true,
      updatedAt:
          DateTime.tryParse(map['updatedAt']?.toString() ?? '') ??
          DateTime.fromMillisecondsSinceEpoch(0),
    );
  }

  @override
  List<Object?> get props => [
        id,
        targetPoiKey,
        actionType,
        name,
        nameAscii,
        category,
        subCategory,
        lat,
        lon,
        address,
        street,
        houseNumber,
        phone,
        openingHours,
        note,
        isSynced,
        updatedAt,
      ];
}
