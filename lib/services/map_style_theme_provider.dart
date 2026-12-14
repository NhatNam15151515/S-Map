import 'package:s_map/interfaces/interfaces.dart';
import 'package:s_map/models/models.dart';

/// Default S-Map map palette. Add another implementation or preset here when
/// the visual language changes; MapLibre widgets do not need to change.
class DefaultMapStyleThemeProvider implements IMapStyleThemeProvider {
  static const MapStylePalette light = MapStylePalette(
    // ─── Nền bản đồ (Google Maps warm neutral) ───
    mapBackground: '#F2EFE9', // Màu nền đất ấm chuẩn Google Maps
    // ─── Thảm thực vật & Tự nhiên (Landcover) ───
    landWood: '#C8DEBA', // Rừng cây, rừng rậm
    landGrass: '#D6E8CA', // Đồng cỏ, bãi cỏ
    landScrub: '#E3ECD7', // Thảm cây bụi, đất hoang sơ
    landWetland: '#D2E8EA', // Đất ngập nước, đầm lầy
    landDefault: '#F2EFE9', // Đất nền tự nhiên mặc định
    // ─── Quy hoạch sử dụng đất (Landuse) ───
    landResidential: '#EFECE6', // Khu dân cư, khu nhà ở
    landCommercial: '#F7EBD9', // Khu thương mại, dịch vụ
    landIndustrial: '#E8E6E1', // Khu công nghiệp, nhà máy
    landCemetery: '#D2E5C7', // Nghĩa trang, hoa viên
    landMilitary: '#E9E2E6', // Khu vực quân sự, an ninh
    landuseDefault: '#F0EDE7', // Đất quy hoạch mặc định
    // ─── Công viên & Cảnh quan xanh (Parks) ───
    parkFill: '#C8DEBA', // Lòng công viên, vườn hoa công cộng
    parkOutline: '#AED09D', // Đường viền bao quanh công viên
    // ─── Sông ngòi & Nguồn nước (Water) ───
    waterFill: '#A8D8EA', // Lòng sông, hồ, biển, kênh rạch lớn
    waterOutline: '#8BC5DC', // Viền bờ sông, mép nước
    waterwayLine: '#92CCE2', // Nét vẽ suối nhỏ, kênh dẫn nước
    // ─── Ranh giới & Hàng không ───
    boundaryLine: '#B5B0A4', // Ranh giới hành chính, biên giới
    aerowayFill: '#E6E4DF', // Bề mặt khu vực sân bay, bãi đáp
    aerowayLine: '#C4C1B8', // Đường kẻ tim đường băng sân bay
    // ─── Tòa nhà & Công trình (Buildings) ───
    buildingFill: '#E0DEDA', // Khối nóc tòa nhà, công trình
    buildingOutline: '#CCC9C2', // Viền mép tường, mái tòa nhà
    // ─── Đường sá & Giao thông (Roads) ───
    roadCasing: '#C7B99A', // Viền mép ngoài đường xe chạy chuẩn Google Maps
    roadSurface: '#FFFFFF', // Mặt đường xe chạy (lòng đường trắng sạch)
    roadCasingOpacity: 0.92, // Độ mờ viền đường (0.0 - 1.0)
    roadSurfaceOpacity: 1.0, // Độ mờ mặt đường (0.0 - 1.0)
    // ─── Điểm mốc & Chấm định danh ───
    placeDot: '#5F6368', // Chấm vị trí địa danh
    placeStroke: '#FFFFFF', // Viền chấm địa danh
    poiDot: '#1A73E8', // Chấm vị trí POI xanh Google Maps
    poiStroke: '#FFFFFF', // Viền chấm POI
    houseNumberDot: '#70757A', // Chấm vị trí số nhà
    // ─── Nhãn chữ & Typography (Labels) ───
    labelPrimary: '#3C4043', // Chữ chính chuẩn Google Maps
    labelSecondary: '#666666', // Chữ phụ (hẻm nhỏ, địa danh cấp thấp)
    labelWater: '#2C6E9B', // Tên sông, hồ, biển, vịnh
    labelPoi: '#5F6368', // Tên các điểm tiện ích POI
    labelHalo: '#FFFFFF', // Hào quang viền chữ trắng sắc nét
  );

  static const MapStylePalette dark = MapStylePalette(
    // ─── Nền bản đồ (Google Maps Night Mode) ───
    mapBackground: '#242F3E', // Xanh đêm chuẩn Google Maps Night
    // ─── Thảm thực vật & Tự nhiên (Landcover) ───
    landWood: '#263C3F', // Rừng cây, rừng rậm
    landGrass: '#2A4244', // Đồng cỏ, bãi cỏ
    landScrub: '#2C3D42', // Thảm cây bụi
    landWetland: '#203B4A', // Đất ngập nước
    landDefault: '#242F3E', // Đất nền tự nhiên mặc định
    // ─── Quy hoạch sử dụng đất (Landuse) ───
    landResidential: '#2A3646', // Khu dân cư
    landCommercial: '#3A3542', // Khu thương mại
    landIndustrial: '#303947', // Khu công nghiệp
    landCemetery: '#263C3F', // Nghĩa trang, hoa viên
    landMilitary: '#333648', // Khu vực quân sự
    landuseDefault: '#293545', // Đất quy hoạch mặc định
    // ─── Công viên & Cảnh quan xanh (Parks) ───
    parkFill: '#263C3F', // Lòng công viên ban đêm
    parkOutline: '#345458', // Viền công viên
    // ─── Sông ngòi & Nguồn nước (Water) ───
    waterFill: '#17263C', // Lòng sông, hồ, biển sâu dịu mắt
    waterOutline: '#223856', // Viền bờ sông
    waterwayLine: '#2B4A70', // Suối nhỏ, kênh rạch
    // ─── Ranh giới & Hàng không ───
    boundaryLine: '#6B7D92', // Ranh giới hành chính
    aerowayFill: '#323E4F', // Sân bay
    aerowayLine: '#5B6C82', // Đường băng
    // ─── Tòa nhà & Công trình (Buildings) ───
    buildingFill: '#2F3C4E', // Khối tòa nhà ban đêm
    buildingOutline: '#3E4E63', // Viền tòa nhà
    // ─── Đường sá & Giao thông (Roads) ───
    roadCasing: '#212A37', // Viền ngoài đường xe chạy
    roadSurface: '#38414E', // Mặt đường xám xanh chuẩn Google Maps Night
    roadCasingOpacity: 1.0,
    roadSurfaceOpacity: 1.0,
    // ─── Điểm mốc & Chấm định danh ───
    placeDot: '#9AA0A6',
    placeStroke: '#242F3E',
    poiDot: '#8AB4F8',
    poiStroke: '#242F3E',
    houseNumberDot: '#80868B',
    // ─── Nhãn chữ & Typography (Labels) ───
    labelPrimary: '#E8EAED', // Chữ chính trắng xám rõ nét
    labelSecondary: '#9AA0A6', // Chữ phụ
    labelWater: '#515C6D', // Tên sông, hồ
    labelPoi: '#D59563', // Tên POI màu hổ phách dịu mắt chuẩn Google Maps Night
    labelHalo: '#242F3E',
  );

  @override
  MapStylePalette paletteFor({required bool isDarkMode}) =>
      isDarkMode ? dark : light;
}
