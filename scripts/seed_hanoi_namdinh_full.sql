-- =============================================================================
-- Seed hàng loạt phòng trọ cho TOÀN BỘ phường/xã thuộc:
--   1. Thành phố Hà Nội (126 phường/xã)
--   2. Tỉnh Ninh Bình (129 phường/xã - bao gồm khu vực Nam Định cũ sau sáp nhập)
-- Mỗi phường/xã tạo: 3 cơ sở (3 tin PUBLISHED) x 6 phòng = 18 phòng AVAILABLE
-- Đa dạng mức giá từ 1.6 triệu -> 7.2 triệu, diện tích 16 - 42 m2.
-- Tổng cộng ~765 cơ sở, ~765 tin đăng, ~4.590 phòng.
--
-- Dùng MD5(...) làm ID (32 ký tự <= varchar(36)) + INSERT IGNORE nên chạy lại
-- nhiều lần không bị trùng dữ liệu.
--
-- Sau khi chạy xong SQL này trong DataGrip, nhớ chạy lại ở AIService:
--   .\.venv\Scripts\python.exe -m scripts.build_embeddings
-- =============================================================================

USE rental_db;
SET NAMES utf8mb4;

SET @now = NOW();
SET @expires = DATE_ADD(@now, INTERVAL 60 DAY);

-- Landlord mặc định
SET @landlord_id = COALESCE(
    (SELECT id FROM users WHERE email = 'landlord@gmail.com' LIMIT 1),
    (SELECT ur.user_id FROM user_roles ur JOIN roles r ON r.id = ur.role_id WHERE r.code = 'LANDLORD' LIMIT 1),
    (SELECT id FROM users LIMIT 1)
);

-- Loại cơ sở & loại phòng
SET @pt_nhatro = (SELECT id FROM property_types WHERE name = 'Nhà trọ' LIMIT 1);
SET @pt_canho  = (SELECT id FROM property_types WHERE name = 'Tòa căn hộ dịch vụ' LIMIT 1);

SET @rt_tieuchuan = (SELECT id FROM room_types WHERE name = 'Phòng khép kín tiêu chuẩn' LIMIT 1);
SET @rt_cogac     = (SELECT id FROM room_types WHERE name = 'Phòng khép kín có gác' LIMIT 1);
SET @rt_studio    = (SELECT id FROM room_types WHERE name = 'Căn hộ studio' LIMIT 1);
SET @rt_1pn       = (SELECT id FROM room_types WHERE name = 'Căn hộ một phòng ngủ' LIMIT 1);

-- Tỉnh Hà Nội & Ninh Bình (chứa các phường/xã Nam Định)
SET @prov_hn = (SELECT id FROM provinces WHERE name LIKE '%Hà Nội%' LIMIT 1);
SET @prov_nb = (SELECT id FROM provinces WHERE name LIKE '%Ninh Bình%' LIMIT 1);

-- Tiện ích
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
-- 1. PROPERTIES: 3 cơ sở / mỗi phường (1: Bình dân, 2: Trung cấp, 3: Studio/CCMN)
-- =============================================================================
INSERT IGNORE INTO properties (
    id, landlord_id, property_type_id, name, rental_mode, total_floors,
    province_id, ward_id, address_line, latitude, longitude
)
SELECT
    MD5(CONCAT('seed2-prop:', w.id, ':', tpl.idx)) AS id,
    @landlord_id,
    CASE WHEN tpl.idx = 3 THEN @pt_canho ELSE @pt_nhatro END,
    LEFT(CONCAT(tpl.prefix, ' ', w.name), 100),
    'BY_ROOM',
    CASE WHEN tpl.idx = 3 THEN 6 ELSE 4 END,
    w.province_id,
    w.id,
    LEFT(CONCAT(tpl.street_no, ' ', w.name, ', ', p.name), 255),
    CASE WHEN w.centroid_lat IS NOT NULL THEN w.centroid_lat + (tpl.idx - 2) * 0.0012 ELSE NULL END,
    CASE WHEN w.centroid_lng IS NOT NULL THEN w.centroid_lng + (tpl.idx - 2) * 0.0012 ELSE NULL END
FROM wards w
JOIN provinces p ON p.id = w.province_id
CROSS JOIN (
    SELECT 1 AS idx, 'Nhà trọ An Tâm' AS prefix, 'Ngõ 18' AS street_no
    UNION ALL
    SELECT 2 AS idx, 'Khu trọ Hiện Đại' AS prefix, 'Số 45' AS street_no
    UNION ALL
    SELECT 3 AS idx, 'Chung cư mini' AS prefix, 'Số 102' AS street_no
) tpl
WHERE w.province_id IN (@prov_hn, @prov_nb);

-- =============================================================================
-- 2. LISTINGS: Mỗi cơ sở có 1 tin PUBLISHED còn hạn 60 ngày
-- =============================================================================
INSERT IGNORE INTO listings (
    id, property_id, title, slug, description, status, priority_level,
    package_priority_level, published_at, expires_at
)
SELECT
    MD5(CONCAT('seed2-list:', w.id, ':', tpl.idx)) AS id,
    MD5(CONCAT('seed2-prop:', w.id, ':', tpl.idx)) AS property_id,
    LEFT(CONCAT(tpl.title_prefix, ' tại ', w.name, ', ', p.name), 255),
    CONCAT('seed2-', MD5(CONCAT(w.id, ':', tpl.idx))),
    CONCAT(
        tpl.desc_body, ' Khu vực ', w.name, ', ', p.name,
        '. Giờ giấc tự do, an ninh đảm bảo, đầy đủ tiện ích WiFi, chỗ để xe, camera an ninh.'
    ),
    'PUBLISHED',
    tpl.priority,
    0,
    @now,
    @expires
FROM wards w
JOIN provinces p ON p.id = w.province_id
CROSS JOIN (
    SELECT 1 AS idx,
           'Phòng trọ giá sinh viên thoáng mát' AS title_prefix,
           'Phòng sạch sẽ giá mềm, phù hợp sinh viên và người đi làm.' AS desc_body,
           0 AS priority
    UNION ALL
    SELECT 2 AS idx,
           'Phòng trọ khép kín có gác lửng full đồ' AS title_prefix,
           'Phòng có gác lửng rộng rãi, trang bị điều hòa, bình nóng lạnh, cửa sổ thoáng.' AS desc_body,
           1 AS priority
    UNION ALL
    SELECT 3 AS idx,
           'Căn hộ Studio & 1PN cao cấp thang máy' AS title_prefix,
           'Căn hộ dịch vụ mới đẹp, có thang máy, bếp riêng, tủ lạnh, ban công.' AS desc_body,
           2 AS priority
) tpl
WHERE w.province_id IN (@prov_hn, @prov_nb);

-- =============================================================================
-- 3. ROOMS: 6 phòng / mỗi cơ sở = 18 phòng / mỗi phường (đa dạng mức giá)
--    Hà Nội: giá từ 1.8tr - 6.8tr | Ninh Bình (Nam Định): giá từ 1.5tr - 5.5tr
-- =============================================================================
INSERT IGNORE INTO rooms (
    id, property_id, room_number, room_type_id, price, electricity_price,
    water_price, service_fee, default_deposit, area_m2, max_occupants,
    rental_status, floor_number
)
SELECT
    MD5(CONCAT('seed2-room:', w.id, ':', tpl.idx, ':', rm.ridx)) AS id,
    MD5(CONCAT('seed2-prop:', w.id, ':', tpl.idx)) AS property_id,
    rm.room_no,
    CASE
        WHEN tpl.idx = 1 AND rm.ridx <= 3 THEN @rt_tieuchuan
        WHEN tpl.idx = 1 THEN @rt_cogac
        WHEN tpl.idx = 2 AND rm.ridx <= 2 THEN @rt_tieuchuan
        WHEN tpl.idx = 2 THEN @rt_cogac
        WHEN tpl.idx = 3 AND rm.ridx <= 4 THEN @rt_studio
        ELSE @rt_1pn
    END AS room_type_id,
    CASE
        WHEN w.province_id = @prov_hn THEN rm.hn_base + (tpl.idx - 1) * 900000
        ELSE rm.nb_base + (tpl.idx - 1) * 700000
    END AS price,
    3800,
    25000,
    100000,
    CASE
        WHEN w.province_id = @prov_hn THEN rm.hn_base + (tpl.idx - 1) * 900000
        ELSE rm.nb_base + (tpl.idx - 1) * 700000
    END AS default_deposit,
    rm.area_m2 + (tpl.idx - 1) * 4,
    rm.max_occ,
    'AVAILABLE',
    rm.floor_no
FROM wards w
CROSS JOIN (SELECT 1 AS idx UNION ALL SELECT 2 UNION ALL SELECT 3) tpl
CROSS JOIN (
    SELECT 1 AS ridx, 'P101' AS room_no, 1800000 AS hn_base, 1500000 AS nb_base, 16.00 AS area_m2, 1 AS max_occ, 1 AS floor_no
    UNION ALL
    SELECT 2 AS ridx, 'P102' AS room_no, 2200000 AS hn_base, 1800000 AS nb_base, 18.00 AS area_m2, 2 AS max_occ, 1 AS floor_no
    UNION ALL
    SELECT 3 AS ridx, 'P201' AS room_no, 2600000 AS hn_base, 2100000 AS nb_base, 21.00 AS area_m2, 2 AS max_occ, 2 AS floor_no
    UNION ALL
    SELECT 4 AS ridx, 'P202' AS room_no, 3100000 AS hn_base, 2500000 AS nb_base, 24.00 AS area_m2, 2 AS max_occ, 2 AS floor_no
    UNION ALL
    SELECT 5 AS ridx, 'P301' AS room_no, 3800000 AS hn_base, 3100000 AS nb_base, 28.00 AS area_m2, 3 AS max_occ, 3 AS floor_no
    UNION ALL
    SELECT 6 AS ridx, 'P401' AS room_no, 4600000 AS hn_base, 3800000 AS nb_base, 34.00 AS area_m2, 3 AS max_occ, 4 AS floor_no
) rm
WHERE w.province_id IN (@prov_hn, @prov_nb);

-- =============================================================================
-- 4. PROPERTY_AMENITIES & ROOM_AMENITIES
-- =============================================================================
INSERT IGNORE INTO property_amenities (id, property_id, amenity_id)
SELECT MD5(CONCAT('seed2-pa:', p.id, ':', a.id)), p.id, a.id
FROM properties p
JOIN amenities a ON a.id IN (@am_wifi, @am_parking, @am_camera, @am_laundry)
WHERE p.province_id IN (@prov_hn, @prov_nb)
  AND p.id IN (
      SELECT MD5(CONCAT('seed2-prop:', w.id, ':', tpl.idx))
      FROM wards w
      CROSS JOIN (SELECT 1 AS idx UNION ALL SELECT 2 UNION ALL SELECT 3) tpl
      WHERE w.province_id IN (@prov_hn, @prov_nb)
  );

INSERT IGNORE INTO property_amenities (id, property_id, amenity_id)
SELECT MD5(CONCAT('seed2-pa-elev:', w.id)), MD5(CONCAT('seed2-prop:', w.id, ':3')), @am_elevator
FROM wards w
WHERE w.province_id IN (@prov_hn, @prov_nb)
  AND @am_elevator IS NOT NULL;

INSERT IGNORE INTO room_amenities (id, room_id, amenity_id)
SELECT MD5(CONCAT('seed2-ra:', r.id, ':', a.id)), r.id, a.id
FROM rooms r
JOIN properties p ON p.id = r.property_id
JOIN amenities a ON a.id IN (@am_ac, @am_hotwater, @am_wc, @am_window)
WHERE p.province_id IN (@prov_hn, @prov_nb)
  AND p.name IN (
      SELECT LEFT(CONCAT(tpl.prefix, ' ', w.name), 100)
      FROM wards w
      CROSS JOIN (
          SELECT 'Nhà trọ An Tâm' AS prefix
          UNION ALL SELECT 'Khu trọ Hiện Đại'
          UNION ALL SELECT 'Chung cư mini'
      ) tpl
      WHERE w.province_id IN (@prov_hn, @prov_nb)
  );

INSERT IGNORE INTO room_amenities (id, room_id, amenity_id)
SELECT MD5(CONCAT('seed2-ra-full:', r.id, ':', a.id)), r.id, a.id
FROM rooms r
JOIN properties p ON p.id = r.property_id
JOIN amenities a ON a.id IN (@am_fridge, @am_kitchen, @am_balcony, @am_bed, @am_wardrobe)
WHERE p.province_id IN (@prov_hn, @prov_nb)
  AND r.room_type_id IN (@rt_studio, @rt_1pn)
  AND p.name LIKE 'Chung cư mini%';

-- =============================================================================
-- 5. PROPERTY_IMAGES & ROOM_IMAGES
-- =============================================================================
INSERT IGNORE INTO property_images (id, property_id, url, public_id, sort_order)
SELECT MD5(CONCAT('seed2-pimg:', p.id)), p.id,
       'https://images.pexels.com/photos/1643383/pexels-photo-1643383.jpeg?cs=srgb&dl=pexels-fotoaibe-1643383.jpg&fm=jpg',
       NULL, 0
FROM properties p
WHERE p.province_id IN (@prov_hn, @prov_nb)
  AND (p.name LIKE 'Nhà trọ An Tâm%' OR p.name LIKE 'Khu trọ Hiện Đại%' OR p.name LIKE 'Chung cư mini%');

INSERT IGNORE INTO room_images (id, room_id, url, public_id, sort_order)
SELECT MD5(CONCAT('seed2-rimg:', r.id)), r.id,
       'https://cdn.pixabay.com/photo/2023/12/30/07/31/living-room-8477521_1280.jpg',
       NULL, 0
FROM rooms r
JOIN properties p ON p.id = r.property_id
WHERE p.province_id IN (@prov_hn, @prov_nb)
  AND (p.name LIKE 'Nhà trọ An Tâm%' OR p.name LIKE 'Khu trọ Hiện Đại%' OR p.name LIKE 'Chung cư mini%');
