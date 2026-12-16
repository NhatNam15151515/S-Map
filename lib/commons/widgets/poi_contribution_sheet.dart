import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:s_map/commons/cubits/cubits.dart';
import 'package:s_map/commons/styles/styles.dart';
import 'package:s_map/commons/utils/utils.dart';
import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';

/// Danh mục lựa chọn nhanh khi người dùng thêm / chỉnh sửa thông tin địa điểm.
class _PoiCategoryOption {
  final String key;
  final String label;
  final IconData icon;

  const _PoiCategoryOption({
    required this.key,
    required this.label,
    required this.icon,
  });
}

const List<_PoiCategoryOption> _kPoiCategoryOptions = [
  _PoiCategoryOption(
    key: 'food',
    label: 'Ăn uống',
    icon: Icons.restaurant_rounded,
  ),
  _PoiCategoryOption(
    key: 'cafe',
    label: 'Cà phê',
    icon: Icons.coffee_rounded,
  ),
  _PoiCategoryOption(
    key: 'gas',
    label: 'Cây xăng',
    icon: Icons.local_gas_station_rounded,
  ),
  _PoiCategoryOption(
    key: 'atm',
    label: 'ATM / Ngân hàng',
    icon: Icons.atm_rounded,
  ),
  _PoiCategoryOption(
    key: 'hospital',
    label: 'Y tế / Nhà thuốc',
    icon: Icons.local_hospital_rounded,
  ),
  _PoiCategoryOption(
    key: 'hotel',
    label: 'Khách sạn',
    icon: Icons.hotel_rounded,
  ),
  _PoiCategoryOption(
    key: 'school',
    label: 'Trường học',
    icon: Icons.school_rounded,
  ),
  _PoiCategoryOption(
    key: 'shop',
    label: 'Siêu thị / Mua sắm',
    icon: Icons.shopping_bag_rounded,
  ),
  _PoiCategoryOption(
    key: 'other',
    label: 'Khác',
    icon: Icons.place_rounded,
  ),
];

/// BottomSheet Material 3 cho phép người dùng tự thêm địa điểm mới hoặc
/// chỉnh sửa thông tin một địa điểm có sẵn 100% offline (Issue #150).
class PoiContributionSheet extends StatefulWidget {
  final PoiContributionAction actionType;
  final PoiModel? initialPoi;
  final double initialLat;
  final double initialLon;
  final String? initialAddress;
  final String? targetPoiKey;

  const PoiContributionSheet({
    super.key,
    required this.actionType,
    this.initialPoi,
    required this.initialLat,
    required this.initialLon,
    this.initialAddress,
    this.targetPoiKey,
  });

  /// Mở BottomSheet và trả về [PoiContributionModel] nếu người dùng lưu thành công.
  static Future<PoiContributionModel?> show(
    BuildContext context, {
    required PoiContributionAction actionType,
    PoiModel? initialPoi,
    required double lat,
    required double lon,
    String? initialAddress,
    String? targetPoiKey,
    IPoiContributionService? service,
  }) {
    return showModalBottomSheet<PoiContributionModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      builder: (_) => BlocProvider<PoiContributionCubit>(
        create: (_) => PoiContributionCubit(service: service)
          ..loadExistingForTarget(targetPoiKey),
        child: PoiContributionSheet(
          actionType: actionType,
          initialPoi: initialPoi,
          initialLat: lat,
          initialLon: lon,
          initialAddress: initialAddress,
          targetPoiKey: targetPoiKey,
        ),
      ),
    );
  }

  @override
  State<PoiContributionSheet> createState() => _PoiContributionSheetState();
}

class _PoiContributionSheetState extends State<PoiContributionSheet> {
  late final TextEditingController _nameController;
  late final TextEditingController _houseNumberController;
  late final TextEditingController _streetController;
  late final TextEditingController _addressController;
  late final TextEditingController _phoneController;
  late final TextEditingController _openingHoursController;
  late final TextEditingController _noteController;
  late final TextEditingController _latController;
  late final TextEditingController _lonController;

  late String _selectedCategory;
  bool _hydratedFromLocal = false;

  @override
  void initState() {
    super.initState();
    final poi = widget.initialPoi;
    final isCreate = widget.actionType == PoiContributionAction.create;
    final initialName = isCreate ? '' : (poi?.name ?? '');

    _nameController = TextEditingController(text: initialName);
    _houseNumberController = TextEditingController(
      text: poi?.housenumber ?? poi?.houseNo ?? '',
    );
    _streetController = TextEditingController(text: poi?.street ?? '');
    _addressController = TextEditingController(
      text: widget.initialAddress ??
          (poi != null ? PoiCategoryHelper.formatAddress(poi) : ''),
    );
    _phoneController = TextEditingController();
    _openingHoursController = TextEditingController();
    _noteController = TextEditingController();
    _latController = TextEditingController(
      text: widget.initialLat.toStringAsFixed(6),
    );
    _lonController = TextEditingController(
      text: widget.initialLon.toStringAsFixed(6),
    );
    _selectedCategory = _resolveInitialCategory(poi?.category);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _houseNumberController.dispose();
    _streetController.dispose();
    _addressController.dispose();
    _phoneController.dispose();
    _openingHoursController.dispose();
    _noteController.dispose();
    _latController.dispose();
    _lonController.dispose();
    super.dispose();
  }

  String _resolveInitialCategory(String? raw) {
    final normalized = (raw ?? '').toLowerCase().trim();
    for (final option in _kPoiCategoryOptions) {
      if (normalized == option.key || normalized.contains(option.key)) {
        return option.key;
      }
    }
    return 'other';
  }

  void _hydrateFromExisting(PoiContributionModel existing) {
    if (_hydratedFromLocal) return;
    _hydratedFromLocal = true;
    if (existing.name.isNotEmpty) _nameController.text = existing.name;
    if (existing.houseNumber != null) {
      _houseNumberController.text = existing.houseNumber!;
    }
    if (existing.street != null) _streetController.text = existing.street!;
    if (existing.address != null) _addressController.text = existing.address!;
    if (existing.phone != null) _phoneController.text = existing.phone!;
    if (existing.openingHours != null) {
      _openingHoursController.text = existing.openingHours!;
    }
    if (existing.note != null) _noteController.text = existing.note!;
    _latController.text = existing.lat.toStringAsFixed(6);
    _lonController.text = existing.lon.toStringAsFixed(6);
    if (existing.category != null) {
      setState(() {
        _selectedCategory = _resolveInitialCategory(existing.category);
      });
    }
  }

  void _onSubmit(BuildContext context) {
    final lat =
        double.tryParse(_latController.text.trim()) ?? widget.initialLat;
    final lon =
        double.tryParse(_lonController.text.trim()) ?? widget.initialLon;

    context.read<PoiContributionCubit>().submit(
      actionType: widget.actionType,
      targetPoiKey: widget.targetPoiKey,
      name: _nameController.text,
      category: _selectedCategory,
      subCategory: widget.initialPoi?.subCategory,
      lat: lat,
      lon: lon,
      address: _addressController.text,
      street: _streetController.text,
      houseNumber: _houseNumberController.text,
      phone: _phoneController.text,
      openingHours: _openingHoursController.text,
      note: _noteController.text,
    );
  }

  @override
  Widget build(BuildContext context) {
    final colorScheme = context.colorScheme;
    final isCreate = widget.actionType == PoiContributionAction.create;
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;

    return BlocConsumer<PoiContributionCubit, PoiContributionState>(
      listener: (context, state) {
        if (state.existingContribution != null && !state.isSuccess) {
          _hydrateFromExisting(state.existingContribution!);
        }
        if (state.isSuccess && state.savedContribution != null) {
          Navigator.of(context).pop(state.savedContribution);
        }
      },
      builder: (context, state) {
        return Container(
          decoration: BoxDecoration(
            color: colorScheme.surface,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottomInset),
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    decoration: BoxDecoration(
                      color: colorScheme.outline.withAlpha(90),
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Icon(
                      isCreate
                          ? Icons.add_location_alt_rounded
                          : Icons.edit_location_alt_rounded,
                      color: colorScheme.primary,
                      size: 22,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            isCreate
                                ? 'Thêm địa điểm bị thiếu'
                                : 'Chỉnh sửa thông tin địa điểm',
                            style: colorScheme.onSurface.textTheme.boldStyle
                                .copyWith(fontSize: 16),
                          ),
                          Text(
                            'Lưu cục bộ ngay, tự đồng bộ khi có mạng',
                            style: colorScheme
                                .onSurfaceVariant.textTheme.mediumStyle
                                .copyWith(fontSize: 11),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(
                        Icons.close_rounded,
                        color: colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                if (state.isError && state.errorMessage != null) ...[
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: AppColors.heroicRed.withAlpha(24),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(
                        color: AppColors.heroicRed.withAlpha(110),
                      ),
                    ),
                    child: Text(
                      state.errorMessage!,
                      style: AppColors.heroicRed.textTheme.mediumStyle.copyWith(
                        fontSize: 12,
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                _buildInput(
                  key: const ValueKey('poi_form_name'),
                  controller: _nameController,
                  label: 'Tên địa điểm *',
                  hint: 'VD: Quán Phở Độc Lập, Tiệm sửa xe Minh...',
                  icon: Icons.storefront_rounded,
                ),
                const SizedBox(height: 12),
                Text(
                  'Loại địa điểm',
                  style: colorScheme.onSurface.textTheme.semiBoldStyle.copyWith(
                    fontSize: 13,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: _kPoiCategoryOptions.map((opt) {
                    final selected = _selectedCategory == opt.key;
                    return ChoiceChip(
                      key: ValueKey('poi_form_cat_${opt.key}'),
                      avatar: Icon(
                        opt.icon,
                        size: 16,
                        color: selected
                            ? colorScheme.onPrimary
                            : colorScheme.onSurfaceVariant,
                      ),
                      label: Text(opt.label),
                      selected: selected,
                      selectedColor: colorScheme.primary,
                      labelStyle: TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                        color: selected
                            ? colorScheme.onPrimary
                            : colorScheme.onSurface,
                      ),
                      onSelected: (_) {
                        setState(() => _selectedCategory = opt.key);
                      },
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      flex: 4,
                      child: _buildInput(
                        key: const ValueKey('poi_form_house_number'),
                        controller: _houseNumberController,
                        label: 'Số nhà',
                        hint: 'VD: 123A',
                        icon: Icons.tag_rounded,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 6,
                      child: _buildInput(
                        key: const ValueKey('poi_form_street'),
                        controller: _streetController,
                        label: 'Tên đường',
                        hint: 'VD: Độc Lập',
                        icon: Icons.signpost_outlined,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _buildInput(
                  key: const ValueKey('poi_form_address'),
                  controller: _addressController,
                  label: 'Địa chỉ đầy đủ',
                  hint: 'VD: 123A Độc Lập, P. Tân Thành, Q. Tân Phú',
                  icon: Icons.location_on_outlined,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _buildInput(
                        key: const ValueKey('poi_form_phone'),
                        controller: _phoneController,
                        label: 'Số điện thoại',
                        hint: '090...',
                        icon: Icons.phone_outlined,
                        keyboardType: TextInputType.phone,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildInput(
                        key: const ValueKey('poi_form_hours'),
                        controller: _openingHoursController,
                        label: 'Giờ mở cửa',
                        hint: '07:00 - 22:00',
                        icon: Icons.schedule_rounded,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _buildInput(
                  key: const ValueKey('poi_form_note'),
                  controller: _noteController,
                  label: 'Ghi chú thêm',
                  hint: 'Chỗ gửi xe, hẻm rộng, mốc dễ nhận biết...',
                  icon: Icons.notes_rounded,
                  maxLines: 2,
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: _buildInput(
                        key: const ValueKey('poi_form_lat'),
                        controller: _latController,
                        label: 'Vĩ độ (Lat)',
                        hint: '10.776500',
                        icon: Icons.my_location_rounded,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _buildInput(
                        key: const ValueKey('poi_form_lon'),
                        controller: _lonController,
                        label: 'Kinh độ (Lon)',
                        hint: '106.701200',
                        icon: Icons.explore_outlined,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                          signed: true,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    key: const ValueKey('poi_form_submit_button'),
                    onPressed: state.isSaving ? null : () => _onSubmit(context),
                    icon: state.isSaving
                        ? SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: colorScheme.onPrimary,
                            ),
                          )
                        : Icon(
                            Icons.check_rounded,
                            color: colorScheme.onPrimary,
                          ),
                    label: Text(
                      isCreate ? 'Lưu địa điểm mới' : 'Lưu thông tin cập nhật',
                      style: colorScheme.onPrimary.textTheme.semiBoldStyle
                          .copyWith(fontSize: 14),
                    ),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: colorScheme.primary,
                      foregroundColor: colorScheme.onPrimary,
                      padding: const EdgeInsets.symmetric(vertical: 13),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      elevation: 0,
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildInput({
    Key? key,
    required TextEditingController controller,
    required String label,
    required String hint,
    required IconData icon,
    TextInputType keyboardType = TextInputType.text,
    int maxLines = 1,
  }) {
    final colorScheme = context.colorScheme;
    return TextField(
      key: key,
      controller: controller,
      keyboardType: keyboardType,
      maxLines: maxLines,
      style: colorScheme.onSurface.textTheme.regularStyle.copyWith(fontSize: 13),
      decoration: InputDecoration(
        labelText: label,
        hintText: hint,
        prefixIcon: Icon(icon, size: 18, color: colorScheme.onSurfaceVariant),
        isDense: true,
        filled: true,
        fillColor: colorScheme.surfaceContainerHighest.withAlpha(80),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.outline.withAlpha(70)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.outline.withAlpha(70)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: colorScheme.primary, width: 1.4),
        ),
      ),
    );
  }
}
