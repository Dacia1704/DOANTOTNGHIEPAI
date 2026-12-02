-- =============================================================================
-- Seed thêm cơ sở, phòng trọ & tin đăng khu vực Hà Nội và TP. Hồ Chí Minh
-- Chạy trên database: rental_db (tài khoản root hoặc user có quyền ghi)
-- Lưu ý: Sau khi chạy xong SQL này, hãy chạy lại build_embeddings ở AIService:
--   .\.venv\Scripts\python.exe -m scripts.build_embeddings
-- =============================================================================

USE rental_db;
SET NAMES utf8mb4;

SET @now = NOW();
SET @expires = DATE_ADD(@now, INTERVAL 60 DAY);

-- Lấy landlord mặc định (ưu tiên landlord@gmail.com)
SET @landlord_id = COALESCE(
    (SELECT id FROM users WHERE email = 'landlord@gmail.com' LIMIT 1),
    (SELECT ur.user_id FROM user_roles ur JOIN roles r ON r.id = ur.role_id WHERE r.code = 'LANDLORD' LIMIT 1),
    (SELECT id FROM users LIMIT 1)
);

-- Lấy property_types & room_types
SET @pt_nhatro  = (SELECT id FROM property_types WHERE name = 'Nhà trọ' LIMIT 1);
SET @pt_canho   = (SELECT id FROM property_types WHERE name = 'Tòa căn hộ dịch vụ' LIMIT 1);

SET @rt_tieuchuan = (SELECT id FROM room_types WHERE name = 'Phòng khép kín tiêu chuẩn' LIMIT 1);
SET @rt_cogac     = (SELECT id FROM room_types WHERE name = 'Phòng khép kín có gác' LIMIT 1);
SET @rt_studio    = (SELECT id FROM room_types WHERE name = 'Căn hộ studio' LIMIT 1);
SET @rt_1pn       = (SELECT id FROM room_types WHERE name = 'Căn hộ một phòng ngủ' LIMIT 1);

-- Lấy province_id Hà Nội & TP. Hồ Chí Minh
SET @prov_hn  = (SELECT id FROM provinces WHERE name LIKE '%Hà Nội%' LIMIT 1);
SET @prov_hcm = (SELECT id FROM provinces WHERE name LIKE '%Hồ Chí Minh%' LIMIT 1);

-- Lấy ward_id Hà Nội
SET @w_hn_caugiay   = (SELECT id FROM wards WHERE province_id = @prov_hn AND name LIKE '%Cầu Giấy%' LIMIT 1);
SET @w_hn_dongda    = (SELECT id FROM wards WHERE province_id = @prov_hn AND name LIKE '%Đống Đa%' LIMIT 1);
SET @w_hn_haibatrung= (SELECT id FROM wards WHERE province_id = @prov_hn AND name LIKE '%Hai Bà Trưng%' LIMIT 1);
SET @w_hn_hadong    = (SELECT id FROM wards WHERE province_id = @prov_hn AND name LIKE '%Hà Đông%' LIMIT 1);
SET @w_hn_tayho     = (SELECT id FROM wards WHERE province_id = @prov_hn AND name LIKE '%Tây Hồ%' LIMIT 1);

-- Lấy ward_id TP. Hồ Chí Minh
SET @w_hcm_binhthanh = (SELECT id FROM wards WHERE province_id = @prov_hcm AND name LIKE '%Bình Thạnh%' LIMIT 1);
SET @w_hcm_govap     = (SELECT id FROM wards WHERE province_id = @prov_hcm AND name LIKE '%Gò Vấp%' LIMIT 1);
SET @w_hcm_tanbinh   = (SELECT id FROM wards WHERE province_id = @prov_hcm AND name LIKE '%Tân Bình%' LIMIT 1);
SET @w_hcm_phunhuan  = (SELECT id FROM wards WHERE province_id = @prov_hcm AND name LIKE '%Phú Nhuận%' LIMIT 1);
SET @w_hcm_benthanh  = (SELECT id FROM wards WHERE province_id = @prov_hcm AND name LIKE '%Bến Thành%' LIMIT 1);

-- Lấy amenity_id
SET @am_wifi      = (SELECT id FROM amenities WHERE name = 'WiFi' LIMIT 1);
SET @am_parking   = (SELECT id FROM amenities WHERE name = 'Chỗ để xe' LIMIT 1);
SET @am_camera    = (SELECT id FROM amenities WHERE name = 'Camera an ninh' LIMIT 1);
SET @am_elevator  = (SELECT id FROM amenities WHERE name = 'Thang máy' LIMIT 1);
SET @am_laundry   = (SELECT id FROM amenities WHERE name = 'Máy giặt dùng chung' LIMIT 1);
SET @am_ac        = (SELECT id FROM amenities WHERE name = 'Điều hòa' LIMIT 1);
SET @am_hotwater  = (SELECT id FROM amenities WHERE name = 'Bình nước nóng' LIMIT 1);
SET @am_kitchen   = (SELECT id FROM amenities WHERE name = 'Bếp riêng' LIMIT 1);
SET @am_balcony   = (SELECT id FROM amenities WHERE name = 'Ban công' LIMIT 1);
SET @am_fridge    = (SELECT id FROM amenities WHERE name = 'Tủ lạnh' LIMIT 1);
SET @am_bed       = (SELECT id FROM amenities WHERE name = 'Giường' LIMIT 1);
SET @am_wardrobe  = (SELECT id FROM amenities WHERE name = 'Tủ quần áo' LIMIT 1);
SET @am_window    = (SELECT id FROM amenities WHERE name = 'Cửa sổ' LIMIT 1);
SET @am_wc        = (SELECT id FROM amenities WHERE name = 'Nhà vệ sinh riêng' LIMIT 1);

-- =============================================================================
-- 1. PROPERTIES (5 cơ sở Hà Nội + 5 cơ sở TP.HCM)
-- =============================================================================
INSERT IGNORE INTO properties (
    id, landlord_id, property_type_id, name, rental_mode, total_floors,
    province_id, ward_id, address_line, latitude, longitude
) VALUES
-- HÀ NỘI
('prop-hn-0001', @landlord_id, @pt_nhatro, 'Nhà trọ An Bình Cầu Giấy', 'BY_ROOM', 5, @prov_hn, @w_hn_caugiay, 'Ngõ 165 Xuân Thủy, Phường Cầu Giấy, Hà Nội', 21.03680000, 105.78250000),
('prop-hn-0002', @landlord_id, @pt_canho,  'Chung cư mini Thành Công Đống Đa', 'BY_ROOM', 6, @prov_hn, @w_hn_dongda, 'Ngõ 97 Thái Hà, Phường Đống Đa, Hà Nội', 21.01260000, 105.82140000),
('prop-hn-0003', @landlord_id, @pt_nhatro, 'Khu trọ Bách Kinh Xây Hai Bà Trưng', 'BY_ROOM', 4, @prov_hn, @w_hn_haibatrung, 'Ngõ 17 Tạ Quang Bửu, Phường Hai Bà Trưng, Hà Nội', 21.00380000, 105.84720000),
('prop-hn-0004', @landlord_id, @pt_nhatro, 'Nhà trọ Xanh Hà Đông', 'BY_ROOM', 5, @prov_hn, @w_hn_hadong, 'Số 24 Trần Phú, Phường Hà Đông, Hà Nội', 20.97420000, 105.78340000),
('prop-hn-0005', @landlord_id, @pt_canho,  'Studio Ven Hồ Tây', 'BY_ROOM', 6, @prov_hn, @w_hn_tayho, 'Ngõ 52 Tô Ngọc Vân, Phường Tây Hồ, Hà Nội', 21.06650000, 105.82410000),

-- TP. HỒ CHÍ MINH
('prop-hcm-0001', @landlord_id, @pt_nhatro, 'Nhà trọ D2 Bình Thạnh', 'BY_ROOM', 4, @prov_hcm, @w_hcm_binhthanh, '120 Nguyễn Gia Trí, Phường Bình Thạnh, TP.HCM', 10.80350000, 106.71580000),
('prop-hcm-0002', @landlord_id, @pt_nhatro, 'Khu trọ Sinh Viên Gò Vấp', 'BY_ROOM', 4, @prov_hcm, @w_hcm_govap, '85 Nguyễn Văn Bảo, Phường Gò Vấp, TP.HCM', 10.82210000, 106.68740000),
('prop-hcm-0003', @landlord_id, @pt_canho,  'Căn hộ dịch vụ Cộng Hòa Tân Bình', 'BY_ROOM', 5, @prov_hcm, @w_hcm_tanbinh, '45 Hoàng Hoa Thám, Phường Tân Bình, TP.HCM', 10.80020000, 106.64790000),
('prop-hcm-0004', @landlord_id, @pt_canho,  'Maison Phú Nhuận', 'BY_ROOM', 5, @prov_hcm, @w_hcm_phunhuan, '32 Phan Xích Long, Phường Phú Nhuận, TP.HCM', 10.79850000, 106.68710000),
('prop-hcm-0005', @landlord_id, @pt_canho,  'Studio Trung Tâm Bến Thành', 'BY_ROOM', 6, @prov_hcm, @w_hcm_benthanh, '18 Thủ Khoa Huân, Phường Bến Thành, TP.HCM', 10.77450000, 106.69780000);

-- =============================================================================
-- 2. ROOMS (20 phòng AVAILABLE, đa dạng giá 1.9tr - 6.5tr, diện tích 16 - 42m2)
-- =============================================================================
INSERT IGNORE INTO rooms (
    id, property_id, room_number, room_type_id, price, electricity_price,
    water_price, service_fee, default_deposit, area_m2, max_occupants,
    rental_status, floor_number
) VALUES
-- HÀ NỘI
('room-hn-0101', 'prop-hn-0001', 'P201', @rt_tieuchuan, 2800000.00, 3800, 25000, 100000, 2800000, 20.00, 2, 'AVAILABLE', 2),
('room-hn-0102', 'prop-hn-0001', 'P302', @rt_cogac,     3200000.00, 3800, 25000, 100000, 3200000, 25.00, 2, 'AVAILABLE', 3),
('room-hn-0201', 'prop-hn-0002', 'P401', @rt_studio,    4500000.00, 4000, 30000, 150000, 4500000, 30.00, 2, 'AVAILABLE', 4),
('room-hn-0202', 'prop-hn-0002', 'P502', @rt_1pn,       5800000.00, 4000, 30000, 150000, 5800000, 40.00, 3, 'AVAILABLE', 5),
('room-hn-0301', 'prop-hn-0003', 'P102', @rt_tieuchuan, 2200000.00, 3500, 25000, 80000,  2200000, 18.00, 1, 'AVAILABLE', 1),
('room-hn-0302', 'prop-hn-0003', 'P203', @rt_cogac,     2700000.00, 3500, 25000, 80000,  2700000, 22.00, 2, 'AVAILABLE', 2),
('room-hn-0401', 'prop-hn-0004', 'P201', @rt_tieuchuan, 1900000.00, 3500, 25000, 70000,  1900000, 17.00, 2, 'AVAILABLE', 2),
('room-hn-0402', 'prop-hn-0004', 'P301', @rt_cogac,     2500000.00, 3500, 25000, 70000,  2500000, 24.00, 2, 'AVAILABLE', 3),
('room-hn-0501', 'prop-hn-0005', 'P402', @rt_studio,    5200000.00, 4000, 30000, 150000, 5200000, 34.00, 2, 'AVAILABLE', 4),
('room-hn-0502', 'prop-hn-0005', 'P501', @rt_1pn,       6500000.00, 4000, 30000, 200000, 6500000, 42.00, 3, 'AVAILABLE', 5),

-- TP. HỒ CHÍ MINH
('room-hcm-0101', 'prop-hcm-0001', 'P201', @rt_cogac,     3400000.00, 3800, 25000, 100000, 3400000, 24.00, 2, 'AVAILABLE', 2),
('room-hcm-0102', 'prop-hcm-0001', 'P302', @rt_tieuchuan, 2900000.00, 3800, 25000, 100000, 2900000, 20.00, 2, 'AVAILABLE', 3),
('room-hcm-0201', 'prop-hcm-0002', 'P101', @rt_tieuchuan, 2100000.00, 3500, 20000, 80000,  2100000, 16.00, 1, 'AVAILABLE', 1),
('room-hcm-0202', 'prop-hcm-0002', 'P204', @rt_cogac,     2600000.00, 3500, 20000, 80000,  2600000, 22.00, 2, 'AVAILABLE', 2),
('room-hcm-0301', 'prop-hcm-0003', 'P301', @rt_studio,    4600000.00, 4000, 30000, 150000, 4600000, 28.00, 2, 'AVAILABLE', 3),
('room-hcm-0302', 'prop-hcm-0003', 'P403', @rt_1pn,       5900000.00, 4000, 30000, 150000, 5900000, 38.00, 3, 'AVAILABLE', 4),
('room-hcm-0401', 'prop-hcm-0004', 'P202', @rt_studio,    4900000.00, 4000, 30000, 150000, 4900000, 30.00, 2, 'AVAILABLE', 2),
('room-hcm-0402', 'prop-hcm-0004', 'P401', @rt_1pn,       6200000.00, 4000, 30000, 150000, 6200000, 40.00, 3, 'AVAILABLE', 4),
('room-hcm-0501', 'prop-hcm-0005', 'P303', @rt_studio,    5500000.00, 4000, 30000, 200000, 5500000, 32.00, 2, 'AVAILABLE', 3),
('room-hcm-0502', 'prop-hcm-0005', 'P502', @rt_1pn,       6500000.00, 4000, 30000, 200000, 6500000, 42.00, 3, 'AVAILABLE', 5);

-- =============================================================================
-- 3. LISTINGS (10 tin PUBLISHED còn hạn)
-- =============================================================================
INSERT IGNORE INTO listings (
    id, property_id, title, slug, description, status, priority_level,
    package_priority_level, published_at, expires_at
) VALUES
('list-hn-0001', 'prop-hn-0001', 'Phòng trọ Xuân Thủy Cầu Giấy đầy đủ đồ, gần ĐH Quốc Gia', 'seed-hn-cau-giay-xuan-thuy', 'Phòng sạch sẽ, thoáng mát, có điều hòa, bình nóng lạnh, WiFi tốc độ cao, chỗ để xe tầng 1 có camera an ninh 24/7. Gần ĐH Quốc Gia và ĐH Sư Phạm.', 'PUBLISHED', 1, 0, @now, @expires),
('list-hn-0002', 'prop-hn-0002', 'Chung cư mini Thái Hà Đống Đa full nội thất, thang máy', 'seed-hn-dong-da-thai-ha', 'Căn hộ studio và 1PN mới tinh tại Thái Hà, Đống Đa. Trang bị sẵn điều hòa, tủ lạnh, giường tủ, bếp riêng, thang máy và máy giặt dùng chung.', 'PUBLISHED', 1, 0, @now, @expires),
('list-hn-0003', 'prop-hn-0003', 'Phòng trọ giá sinh viên Tạ Quang Bửu Hai Bà Trưng gần Bách Khoa', 'seed-hn-hai-ba-trung-ta-quang-buu', 'Phòng khép kín có gác lửng, đi bộ ra ĐH Bách Khoa, Kinh Tế Quốc Dân, Xây Dựng. Giờ giấc tự do, không chung chủ, có WiFi và chỗ để xe.', 'PUBLISHED', 0, 0, @now, @expires),
('list-hn-0004', 'prop-hn-0004', 'Phòng trọ giá rẻ Trần Phú Hà Đông gần ga tàu điện', 'seed-hn-ha-dong-tran-phu', 'Phòng thoáng có cửa sổ lớn, gần tuyến metro Cát Linh - Hà Đông và ĐH Kiến Trúc. Phù hợp sinh viên và người đi làm.', 'PUBLISHED', 0, 0, @now, @expires),
('list-hn-0005', 'prop-hn-0005', 'Căn hộ Studio & 1PN ban công thoáng mát Hồ Tây', 'seed-hn-tay-ho-to-ngoc-van', 'Không gian yên tĩnh nhiều ánh sáng tự nhiên, có ban công, bếp riêng, tủ lạnh, thang máy. Gần Hồ Tây, thuận tiện di chuyển.', 'PUBLISHED', 2, 0, @now, @expires),

('list-hcm-0001', 'prop-hcm-0001', 'Phòng trọ có gác đường Nguyễn Gia Trí Bình Thạnh gần Hutech', 'seed-hcm-binh-thanh-d2', 'Phòng mới sơn sửa sạch đẹp ngay trung tâm Bình Thạnh, gần ĐH Hutech, Ngoại Thương, Giao Thông Vận Tải. Có điều hòa, máy giặt, chỗ để xe.', 'PUBLISHED', 1, 0, @now, @expires),
('list-hcm-0002', 'prop-hcm-0002', 'Phòng trọ sinh viên Nguyễn Văn Bảo Gò Vấp sát ĐH Công Nghiệp', 'seed-hcm-go-vap-nguyen-van-bao', 'Khu trọ an ninh yên tĩnh, đi bộ 3 phút tới ĐH Công Nghiệp TP.HCM. Giá mềm, có WiFi mạnh, camera an ninh, giờ giấc tự do.', 'PUBLISHED', 0, 0, @now, @expires),
('list-hcm-0003', 'prop-hcm-0003', 'Căn hộ dịch vụ Hoàng Hoa Thám Tân Bình gần sân bay', 'seed-hcm-tan-binh-hoang-hoa-tham', 'Studio và căn hộ 1 phòng ngủ full nội thất cao cấp gần đường Cộng Hòa và sân bay Tân Sơn Nhất. Có thang máy, bếp riêng, ban công.', 'PUBLISHED', 1, 0, @now, @expires),
('list-hcm-0004', 'prop-hcm-0004', 'Căn hộ Studio Phan Xích Long Phú Nhuận trung tâm sầm uất', 'seed-hcm-phu-nhuan-phan-xich-long', 'Vị trí đắc địa khu ẩm thực Phan Xích Long, dễ dàng sang Quận 1, Quận 3. Full nội thất giường tủ, tủ lạnh, điều hòa, vệ sinh riêng.', 'PUBLISHED', 2, 0, @now, @expires),
('list-hcm-0005', 'prop-hcm-0005', 'Studio cao cấp phường Bến Thành trung tâm Sài Gòn', 'seed-hcm-ben-thanh-thu-khoa-huan', 'Căn hộ trung tâm cách chợ Bến Thành vài phút đi bộ, thang máy, khóa vân tay, camera an ninh, đầy đủ tiện nghi dọn vào ở ngay.', 'PUBLISHED', 2, 0, @now, @expires);

-- =============================================================================
-- 4. PROPERTY & ROOM AMENITIES
-- =============================================================================
INSERT IGNORE INTO property_amenities (id, property_id, amenity_id)
SELECT UUID(), p.id, a.id
FROM properties p
JOIN amenities a ON a.id IN (@am_wifi, @am_parking, @am_camera, @am_laundry)
WHERE p.id LIKE 'prop-hn-%' OR p.id LIKE 'prop-hcm-%';

INSERT IGNORE INTO property_amenities (id, property_id, amenity_id)
SELECT UUID(), p.id, @am_elevator
FROM properties p
WHERE p.id IN ('prop-hn-0002','prop-hn-0005','prop-hcm-0003','prop-hcm-0004','prop-hcm-0005')
  AND @am_elevator IS NOT NULL;

INSERT IGNORE INTO room_amenities (id, room_id, amenity_id)
SELECT UUID(), r.id, a.id
FROM rooms r
JOIN amenities a ON a.id IN (@am_ac, @am_hotwater, @am_wc, @am_window)
WHERE r.id LIKE 'room-hn-%' OR r.id LIKE 'room-hcm-%';

INSERT IGNORE INTO room_amenities (id, room_id, amenity_id)
SELECT UUID(), r.id, a.id
FROM rooms r
JOIN amenities a ON a.id IN (@am_fridge, @am_kitchen, @am_balcony, @am_bed, @am_wardrobe)
WHERE r.room_type_id IN (@rt_studio, @rt_1pn)
  AND (r.id LIKE 'room-hn-%' OR r.id LIKE 'room-hcm-%');

-- =============================================================================
-- 5. PROPERTY_IMAGES & ROOM_IMAGES (để hiển thị ảnh đại diện trên Frontend)
-- =============================================================================
INSERT IGNORE INTO property_images (id, property_id, url, public_id, sort_order)
SELECT CONCAT('pimg-', p.id, '-0'), p.id,
       'https://images.pexels.com/photos/1643383/pexels-photo-1643383.jpeg?cs=srgb&dl=pexels-fotoaibe-1643383.jpg&fm=jpg',
       NULL, 0
FROM properties p
WHERE p.id LIKE 'prop-hn-%' OR p.id LIKE 'prop-hcm-%';

INSERT IGNORE INTO room_images (id, room_id, url, public_id, sort_order)
SELECT CONCAT('rimg-', r.id, '-0'), r.id,
       'https://cdn.pixabay.com/photo/2023/12/30/07/31/living-room-8477521_1280.jpg',
       NULL, 0
FROM rooms r
WHERE r.id LIKE 'room-hn-%' OR r.id LIKE 'room-hcm-%';
