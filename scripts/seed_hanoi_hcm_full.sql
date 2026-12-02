-- =============================================================================
-- Seed 16 TIN ĐĂNG (16 cơ sở, mỗi cơ sở 2 phòng = 32 phòng) cho MỖI PHƯỜNG/XÃ
-- thuộc Thành phố Hà Nội (126 phường) và TP. Hồ Chí Minh (168 phường).
-- Tổng cộng: 294 phường x 16 tin = 4.704 tin đăng PUBLISHED, 9.408 phòng AVAILABLE.
--
-- Phủ đủ 4 khoảng giá trên bộ lọc: Dưới 2tr, 2-4tr, 4-6tr, Trên 6tr.
-- Dùng MD5('seed4-...') + INSERT IGNORE nên chạy lại không bị trùng.
--
-- Sau khi chạy xong SQL này trong DataGrip, nhớ chạy lại ở AIService:
--   .\.venv\Scripts\python.exe -m scripts.build_embeddings
-- =============================================================================

USE rental_db;
SET NAMES utf8mb4;

SET @now = NOW();
SET @expires = DATE_ADD(@now, INTERVAL 60 DAY);

SET @landlord_id = COALESCE(
    (SELECT id FROM users WHERE email = 'landlord@gmail.com' LIMIT 1),
    (SELECT ur.user_id FROM user_roles ur JOIN roles r ON r.id = ur.role_id WHERE r.code = 'LANDLORD' LIMIT 1),
    (SELECT id FROM users LIMIT 1)
);

SET @pt_nhatro = (SELECT id FROM property_types WHERE name = 'Nhà trọ' LIMIT 1);
SET @pt_canho  = (SELECT id FROM property_types WHERE name = 'Tòa căn hộ dịch vụ' LIMIT 1);
SET @pt_sv     = (SELECT id FROM property_types WHERE name = 'Khu lưu trú sinh viên' LIMIT 1);

SET @rt_tieuchuan = (SELECT id FROM room_types WHERE name = 'Phòng khép kín tiêu chuẩn' LIMIT 1);
SET @rt_cogac     = (SELECT id FROM room_types WHERE name = 'Phòng khép kín có gác' LIMIT 1);
SET @rt_studio    = (SELECT id FROM room_types WHERE name = 'Căn hộ studio' LIMIT 1);
SET @rt_1pn       = (SELECT id FROM room_types WHERE name = 'Căn hộ một phòng ngủ' LIMIT 1);

SET @prov_hn  = (SELECT id FROM provinces WHERE name LIKE '%Hà Nội%' LIMIT 1);
SET @prov_hcm = (SELECT id FROM provinces WHERE name LIKE '%Hồ Chí Minh%' LIMIT 1);

SET @am_wifi     = (SELECT id FROM amenities WHERE name = 'WiFi' LIMIT 1);
SET @am_parking  = (SELECT id FROM amenities WHERE name = 'Chỗ để xe' LIMIT 1);
SET @am_camera   = (SELECT id FROM amenities WHERE name = 'Camera an ninh' LIMIT 1);
SET @am_elevator = (SELECT id FROM amenities WHERE name = 'Thang máy' LIMIT 1);
SET @am_laundry  = (SELECT id FROM amenities WHERE name = 'Máy giặt dùng chung' LIMIT 1);
SET @am_ac       = (SELECT id FROM amenities WHERE name = 'Điều hòa' LIMIT 1);
SET @am_hotwater = (SELECT id FROM amenities WHERE name = 'Bình nước nóng' LIMIT 1);
SET @am_kitchen  = (SELECT id FROM amenities WHERE name = 'Bếp riêng' LIMIT 1);
SET @am_balcony  = (SELECT id FROM amenities WHERE name = 'Ban công' LIMIT 1);
SET @am_fridge   = (SELECT id FROM amenities WHERE name = 'Tủ lạnh' LIMIT 1);
SET @am_bed      = (SELECT id FROM amenities WHERE name = 'Giường' LIMIT 1);
SET @am_wardrobe = (SELECT id FROM amenities WHERE name = 'Tủ quần áo' LIMIT 1);
SET @am_window   = (SELECT id FROM amenities WHERE name = 'Cửa sổ' LIMIT 1);
SET @am_wc       = (SELECT id FROM amenities WHERE name = 'Nhà vệ sinh riêng' LIMIT 1);

-- =============================================================================
-- 1. PROPERTIES: 16 cơ sở / mỗi phường
-- =============================================================================
INSERT IGNORE INTO properties (
    id, landlord_id, property_type_id, name, rental_mode, total_floors,
    province_id, ward_id, address_line, latitude, longitude
)
SELECT
    MD5(CONCAT('seed4-prop:', w.id, ':', tpl.idx)) AS id,
    @landlord_id,
    CASE
        WHEN tpl.idx <= 3 THEN COALESCE(@pt_sv, @pt_nhatro)
        WHEN tpl.idx <= 9 THEN @pt_nhatro
        ELSE @pt_canho
    END,
    LEFT(CONCAT(tpl.prop_name, ' ', w.name), 100),
    'BY_ROOM',
    CASE WHEN tpl.idx >= 10 THEN 6 ELSE 4 END,
    w.province_id,
    w.id,
    LEFT(CONCAT('Số ', (tpl.idx * 7 + 5), ' ', w.name, ', ', p.name), 255),
    CASE WHEN w.centroid_lat IS NOT NULL THEN w.centroid_lat + ((tpl.idx % 5) - 2) * 0.0011 ELSE NULL END,
    CASE WHEN w.centroid_lng IS NOT NULL THEN w.centroid_lng + ((FLOOR(tpl.idx / 4)) - 2) * 0.0011 ELSE NULL END
FROM wards w
JOIN provinces p ON p.id = w.province_id
CROSS JOIN (
    SELECT  1 AS idx, 'Ký túc xá tư nhân Minh Anh' AS prop_name
    UNION ALL SELECT  2, 'Nhà trọ Sinh Viên Xanh'
    UNION ALL SELECT  3, 'Khu trọ Giá Rẻ Bình An'
    UNION ALL SELECT  4, 'Nhà trọ An Khang'
    UNION ALL SELECT  5, 'Khu trọ Khép Kín Hòa Bình'
    UNION ALL SELECT  6, 'Nhà trọ Gác Lửng Thành Đạt'
    UNION ALL SELECT  7, 'Nhà trọ Hiện Đại Hưng Thịnh'
    UNION ALL SELECT  8, 'Khu trọ Sạch Đẹp Phú Quý'
    UNION ALL SELECT  9, 'Nhà trọ Full Đồ Tân Tiến'
    UNION ALL SELECT 10, 'Chung cư mini Ánh Dương'
    UNION ALL SELECT 11, 'Tòa căn hộ Studio Mai Linh'
    UNION ALL SELECT 12, 'Căn hộ dịch vụ Hoàng Gia'
    UNION ALL SELECT 13, 'Chung cư mini Ban Công Xanh'
    UNION ALL SELECT 14, 'Căn hộ 1PN Cao Cấp Diamond'
    UNION ALL SELECT 15, 'Tòa Studio Thang Máy Ruby'
    UNION ALL SELECT 16, 'Căn hộ Dịch Vụ Luxury Home'
) tpl
WHERE w.province_id IN (@prov_hn, @prov_hcm);

-- =============================================================================
-- 2. LISTINGS: 16 tin đăng PUBLISHED / mỗi phường
-- =============================================================================
INSERT IGNORE INTO listings (
    id, property_id, title, slug, description, status, priority_level,
    package_priority_level, published_at, expires_at
)
SELECT
    MD5(CONCAT('seed4-list:', w.id, ':', tpl.idx)) AS id,
    MD5(CONCAT('seed4-prop:', w.id, ':', tpl.idx)) AS property_id,
    LEFT(CONCAT(tpl.title_prefix, ' tại ', w.name, ', ', p.name), 255),
    CONCAT('seed4-', MD5(CONCAT(w.id, ':', tpl.idx))),
    CONCAT(
        tpl.desc_body, ' Địa chỉ thuộc ', w.name, ', ', p.name,
        '. An ninh tốt, giờ giấc tự do, WiFi mạnh, chỗ để xe rộng rãi.'
    ),
    'PUBLISHED',
    tpl.priority,
    0,
    DATE_SUB(@now, INTERVAL tpl.idx HOUR),
    @expires
FROM wards w
JOIN provinces p ON p.id = w.province_id
CROSS JOIN (
    SELECT  1 AS idx, 0 AS priority, 'Phòng trọ giá rẻ sinh viên ở ghép hoặc 1 người' AS title_prefix, 'Phòng gọn gàng giá tiết kiệm cho sinh viên, gần bến xe buýt.' AS desc_body
    UNION ALL SELECT  2, 0, 'Phòng trọ bình dân thoáng mát không chung chủ', 'Phòng sạch sẽ, có cửa sổ, điện nước giá dân, an ninh 24/7.'
    UNION ALL SELECT  3, 0, 'Phòng trọ giá mềm dưới 2 triệu gần trường học', 'Khu trọ yên tĩnh, phù hợp sinh viên và người mới đi làm.'
    UNION ALL SELECT  4, 0, 'Phòng trọ khép kín có điều hòa, nóng lạnh', 'Trang bị sẵn điều hòa, bình nước nóng, vệ sinh khép kín sạch sẽ.'
    UNION ALL SELECT  5, 0, 'Phòng trọ có gác lửng rộng rãi, giờ giấc tự do', 'Thiết kế gác lửng tối ưu không gian, có chỗ để xe riêng.'
    UNION ALL SELECT  6, 1, 'Phòng trọ mới sơn sửa có cửa sổ lớn nhiều ánh sáng', 'Phòng mới đẹp, thoáng khí, máy giặt dùng chung tiện lợi.'
    UNION ALL SELECT  7, 1, 'Phòng trọ gác lửng full đồ cơ bản gần trục đường chính', 'Đầy đủ giường, tủ quần áo, điều hòa, bình nước nóng.'
    UNION ALL SELECT  8, 1, 'Phòng trọ khép kín diện tích rộng ở được 2-3 người', 'Không gian rộng rãi cho nhóm bạn hoặc vợ chồng trẻ.'
    UNION ALL SELECT  9, 1, 'Phòng trọ hiện đại có ban công phơi đồ riêng', 'Có ban công thoáng mát, khóa vân tay an toàn, camera giám sát.'
    UNION ALL SELECT 10, 1, 'Chung cư mini Studio mới tinh có thang máy', 'Căn hộ studio khép kín, bếp riêng, tủ lạnh, thang máy tốc độ cao.'
    UNION ALL SELECT 11, 1, 'Căn hộ Studio full nội thất chỉ việc xách vali vào ở', 'Nội thất mới 100%, giường tủ, điều hòa, bếp từ, tủ lạnh.'
    UNION ALL SELECT 12, 2, 'Căn hộ dịch vụ thoáng đẹp gần khu văn phòng', 'Thiết kế hiện đại, ánh sáng tự nhiên, bảo vệ trực 24/24.'
    UNION ALL SELECT 13, 2, 'Chung cư mini có ban công rộng, bếp riêng tách biệt', 'Không gian sống tiện nghi, yên tĩnh, phù hợp người đi làm.'
    UNION ALL SELECT 14, 2, 'Căn hộ 1 phòng ngủ cao cấp thang máy, hầm để xe', '1 phòng ngủ riêng + phòng khách bếp, ban công thoáng mát.'
    UNION ALL SELECT 15, 2, 'Căn hộ Studio cao cấp nội thất sang trọng trung tâm', 'Căn hộ cao cấp full tiện nghi, dọn vệ sinh hành lang hàng tuần.'
    UNION ALL SELECT 16, 2, 'Căn hộ 1PN Luxury full đồ cho gia đình nhỏ hoặc chuyên gia', 'Diện tích lớn, đầy đủ tiện nghi cao cấp, khu dân trí cao.'
) tpl
WHERE w.province_id IN (@prov_hn, @prov_hcm);

-- =============================================================================
-- 3. ROOMS: 2 phòng / mỗi cơ sở (32 phòng / phường), phủ đủ các mức giá
-- =============================================================================
INSERT IGNORE INTO rooms (
    id, property_id, room_number, room_type_id, price, electricity_price,
    water_price, service_fee, default_deposit, area_m2, max_occupants,
    rental_status, floor_number
)
SELECT
    MD5(CONCAT('seed4-room:', w.id, ':', tpl.idx, ':', rm.ridx)) AS id,
    MD5(CONCAT('seed4-prop:', w.id, ':', tpl.idx)) AS property_id,
    rm.room_no,
    tpl.rt_id,
    CASE
        WHEN w.province_id = @prov_hn THEN tpl.hn_price + (rm.ridx - 1) * 200000
        ELSE tpl.hcm_price + (rm.ridx - 1) * 200000
    END AS price,
    3800,
    25000,
    100000,
    CASE
        WHEN w.province_id = @prov_hn THEN tpl.hn_price + (rm.ridx - 1) * 200000
        ELSE tpl.hcm_price + (rm.ridx - 1) * 200000
    END AS default_deposit,
    tpl.area_m2 + (rm.ridx - 1) * 2,
    tpl.max_occ,
    'AVAILABLE',
    rm.floor_no
FROM wards w
CROSS JOIN (
    SELECT  1 AS idx, @rt_tieuchuan AS rt_id, 1600000 AS hn_price, 1700000 AS hcm_price, 15.00 AS area_m2, 1 AS max_occ
    UNION ALL SELECT  2, @rt_tieuchuan, 1800000, 1900000, 17.00, 2
    UNION ALL SELECT  3, @rt_tieuchuan, 1950000, 1950000, 18.00, 2
    UNION ALL SELECT  4, @rt_tieuchuan, 2200000, 2400000, 20.00, 2
    UNION ALL SELECT  5, @rt_cogac,     2500000, 2700000, 22.00, 2
    UNION ALL SELECT  6, @rt_cogac,     2800000, 3000000, 23.00, 2
    UNION ALL SELECT  7, @rt_cogac,     3200000, 3400000, 25.00, 2
    UNION ALL SELECT  8, @rt_cogac,     3500000, 3700000, 27.00, 3
    UNION ALL SELECT  9, @rt_cogac,     3900000, 3900000, 28.00, 3
    UNION ALL SELECT 10, @rt_studio,    4200000, 4400000, 28.00, 2
    UNION ALL SELECT 11, @rt_studio,    4600000, 4800000, 30.00, 2
    UNION ALL SELECT 12, @rt_studio,    5100000, 5300000, 32.00, 2
    UNION ALL SELECT 13, @rt_studio,    5600000, 5800000, 34.00, 3
    UNION ALL SELECT 14, @rt_1pn,       6200000, 6400000, 36.00, 3
    UNION ALL SELECT 15, @rt_studio,    6800000, 7000000, 38.00, 3
    UNION ALL SELECT 16, @rt_1pn,       7500000, 7800000, 42.00, 4
) tpl
CROSS JOIN (
    SELECT 1 AS ridx, 'P201' AS room_no, 2 AS floor_no
    UNION ALL
    SELECT 2 AS ridx, 'P301' AS room_no, 3 AS floor_no
) rm
WHERE w.province_id IN (@prov_hn, @prov_hcm);

-- =============================================================================
-- 4. PROPERTY_AMENITIES & ROOM_AMENITIES
-- =============================================================================
INSERT IGNORE INTO property_amenities (id, property_id, amenity_id)
SELECT MD5(CONCAT('seed4-pa:', p.id, ':', a.id)), p.id, a.id
FROM properties p
JOIN amenities a ON a.id IN (@am_wifi, @am_parking, @am_camera, @am_laundry)
WHERE p.province_id IN (@prov_hn, @prov_hcm)
  AND p.id IN (
      SELECT MD5(CONCAT('seed4-prop:', w.id, ':', tpl.idx))
      FROM wards w
      CROSS JOIN (
          SELECT 1 AS idx UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
          UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8
          UNION ALL SELECT 9 UNION ALL SELECT 10 UNION ALL SELECT 11 UNION ALL SELECT 12
          UNION ALL SELECT 13 UNION ALL SELECT 14 UNION ALL SELECT 15 UNION ALL SELECT 16
      ) tpl
      WHERE w.province_id IN (@prov_hn, @prov_hcm)
  );

INSERT IGNORE INTO property_amenities (id, property_id, amenity_id)
SELECT MD5(CONCAT('seed4-pa-elev:', w.id, ':', tpl.idx)),
       MD5(CONCAT('seed4-prop:', w.id, ':', tpl.idx)),
       @am_elevator
FROM wards w
CROSS JOIN (
    SELECT 10 AS idx UNION ALL SELECT 11 UNION ALL SELECT 12 UNION ALL SELECT 13
    UNION ALL SELECT 14 UNION ALL SELECT 15 UNION ALL SELECT 16
) tpl
WHERE w.province_id IN (@prov_hn, @prov_hcm)
  AND @am_elevator IS NOT NULL;

INSERT IGNORE INTO room_amenities (id, room_id, amenity_id)
SELECT MD5(CONCAT('seed4-ra:', r.id, ':', a.id)), r.id, a.id
FROM rooms r
JOIN properties p ON p.id = r.property_id
JOIN amenities a ON a.id IN (@am_ac, @am_hotwater, @am_wc, @am_window)
WHERE p.province_id IN (@prov_hn, @prov_hcm)
  AND p.id IN (
      SELECT MD5(CONCAT('seed4-prop:', w.id, ':', tpl.idx))
      FROM wards w
      CROSS JOIN (
          SELECT 4 AS idx UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7
          UNION ALL SELECT 8 UNION ALL SELECT 9 UNION ALL SELECT 10 UNION ALL SELECT 11
          UNION ALL SELECT 12 UNION ALL SELECT 13 UNION ALL SELECT 14 UNION ALL SELECT 15
          UNION ALL SELECT 16
      ) tpl
      WHERE w.province_id IN (@prov_hn, @prov_hcm)
  );

INSERT IGNORE INTO room_amenities (id, room_id, amenity_id)
SELECT MD5(CONCAT('seed4-ra-full:', r.id, ':', a.id)), r.id, a.id
FROM rooms r
JOIN properties p ON p.id = r.property_id
JOIN amenities a ON a.id IN (@am_fridge, @am_kitchen, @am_balcony, @am_bed, @am_wardrobe)
WHERE p.province_id IN (@prov_hn, @prov_hcm)
  AND r.room_type_id IN (@rt_studio, @rt_1pn)
  AND p.id IN (
      SELECT MD5(CONCAT('seed4-prop:', w.id, ':', tpl.idx))
      FROM wards w
      CROSS JOIN (
          SELECT 10 AS idx UNION ALL SELECT 11 UNION ALL SELECT 12 UNION ALL SELECT 13
          UNION ALL SELECT 14 UNION ALL SELECT 15 UNION ALL SELECT 16
      ) tpl
      WHERE w.province_id IN (@prov_hn, @prov_hcm)
  );

-- =============================================================================
-- 5. PROPERTY_IMAGES & ROOM_IMAGES (xoay vòng 3 ảnh khác nhau cho sinh động)
-- =============================================================================
INSERT IGNORE INTO property_images (id, property_id, url, public_id, sort_order)
SELECT MD5(CONCAT('seed4-pimg:', p.id)), p.id,
       CASE (ASCII(SUBSTRING(p.id, 1, 1)) % 3)
           WHEN 0 THEN 'https://images.pexels.com/photos/1643383/pexels-photo-1643383.jpeg?cs=srgb&dl=pexels-fotoaibe-1643383.jpg&fm=jpg'
           WHEN 1 THEN 'https://cdn.pixabay.com/photo/2023/12/30/07/31/living-room-8477521_1280.jpg'
           ELSE 'https://images.pexels.com/photos/271624/pexels-photo-271624.jpeg?auto=compress&cs=tinysrgb&w=1200'
       END,
       NULL, 0
FROM properties p
WHERE p.province_id IN (@prov_hn, @prov_hcm)
  AND p.id IN (
      SELECT MD5(CONCAT('seed4-prop:', w.id, ':', tpl.idx))
      FROM wards w
      CROSS JOIN (
          SELECT 1 AS idx UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
          UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8
          UNION ALL SELECT 9 UNION ALL SELECT 10 UNION ALL SELECT 11 UNION ALL SELECT 12
          UNION ALL SELECT 13 UNION ALL SELECT 14 UNION ALL SELECT 15 UNION ALL SELECT 16
      ) tpl
      WHERE w.province_id IN (@prov_hn, @prov_hcm)
  );

INSERT IGNORE INTO room_images (id, room_id, url, public_id, sort_order)
SELECT MD5(CONCAT('seed4-rimg:', r.id)), r.id,
       'https://cdn.pixabay.com/photo/2023/12/30/07/31/living-room-8477521_1280.jpg',
       NULL, 0
FROM rooms r
JOIN properties p ON p.id = r.property_id
WHERE p.province_id IN (@prov_hn, @prov_hcm)
  AND p.id IN (
      SELECT MD5(CONCAT('seed4-prop:', w.id, ':', tpl.idx))
      FROM wards w
      CROSS JOIN (
          SELECT 1 AS idx UNION ALL SELECT 2 UNION ALL SELECT 3 UNION ALL SELECT 4
          UNION ALL SELECT 5 UNION ALL SELECT 6 UNION ALL SELECT 7 UNION ALL SELECT 8
          UNION ALL SELECT 9 UNION ALL SELECT 10 UNION ALL SELECT 11 UNION ALL SELECT 12
          UNION ALL SELECT 13 UNION ALL SELECT 14 UNION ALL SELECT 15 UNION ALL SELECT 16
      ) tpl
      WHERE w.province_id IN (@prov_hn, @prov_hcm)
  );
