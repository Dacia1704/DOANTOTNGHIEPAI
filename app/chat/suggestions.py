"""Exact matches first; progressively expand search until real DB results are found."""

from dataclasses import dataclass
import math

from sqlalchemy import select

from app.chat.search import (
    FilterResolutionError,
    fetch_listing_cards,
    resolve_amenity_ids,
    resolve_locations,
)
from app.chat.service import cards_to_payloads
from app.db.models_core import Amenity, Property, Ward
from app.recommend.scoring import haversine_km


def _nearby_properties(session, ward_ids, province_ids, radius_km):
    centers = session.execute(select(Ward.name, Ward.centroid_lat, Ward.centroid_lng)
                              .where(Ward.id.in_(ward_ids))).all()
    # Ambiguous provinces are rejected by resolve_locations. Multiple wards in
    # the resolved province can each supply a real reference center.
    centers = [center for center in centers if center.centroid_lat is not None and center.centroid_lng is not None]
    distances = {}
    for center in centers:
        lat, lng = float(center.centroid_lat), float(center.centroid_lng)
        lat_delta = radius_km / 110.574
        lng_delta = radius_km / (111.320 * max(math.cos(math.radians(lat)), 0.01))
        stmt = select(Property.id, Property.latitude, Property.longitude).where(
            Property.ward_id.not_in(ward_ids),
            Property.latitude.between(lat - lat_delta, lat + lat_delta),
            Property.longitude.between(lng - lng_delta, lng + lng_delta),
        )
        if province_ids:
            stmt = stmt.where(Property.province_id.in_(province_ids))
        for row in session.execute(stmt):
            distance = haversine_km(lat, lng, row.latitude, row.longitude)
            if distance <= radius_km:
                distances[row.id] = min(distances.get(row.id, math.inf), distance)
    reference = centers[0].name if len(centers) == 1 else "phường gần nhất trong khu vực yêu cầu"
    return distances, reference if centers else None


@dataclass(frozen=True)
class _RelaxStage:
    kind: str
    ward_ids: list[str] | None
    province_ids: list[str] | None
    nearby: dict[str, float] | None
    radius_km: float | None
    amenity_ids: tuple[str, ...]
    price_pct: float
    price_cap: int
    area_pct: float
    area_cap: float
    ignore_price: bool = False
    ignore_area: bool = False
    ignore_room_type: bool = False
    ignore_occupants: bool = False


def _build_expansion_stages(
    filters,
    wards: list[str],
    provinces: list[str],
    amenities: list[str],
    distances: dict[str, float],
    *,
    radius_km: float,
    price_tolerance_pct: int,
    price_tolerance_max_vnd: int,
    area_tolerance_pct: int,
    area_tolerance_max_m2: float,
) -> list[_RelaxStage]:
    has_price = filters.price_min is not None or filters.price_max is not None
    has_area = filters.area_min is not None or filters.area_max is not None
    price_pct = price_tolerance_pct if has_price else 0
    area_pct = area_tolerance_pct if has_area else 0
    full_amenities = tuple(amenities)

    stages: list[_RelaxStage] = []
    seen_keys: set[tuple] = set()

    def add_stage(
        kind: str,
        *,
        ward_ids=wards or None,
        province_ids=provinces or None,
        nearby=None,
        radius=None,
        amenity_ids=full_amenities,
        p_pct=0.0,
        p_cap=price_tolerance_max_vnd,
        a_pct=0.0,
        a_cap=area_tolerance_max_m2,
        ignore_price=False,
        ignore_area=False,
        ignore_room_type=False,
        ignore_occupants=False,
    ):
        eff_p_pct = 0.0 if (not has_price or ignore_price) else p_pct
        eff_a_pct = 0.0 if (not has_area or ignore_area) else a_pct
        eff_ignore_p = ignore_price if has_price else False
        eff_ignore_a = ignore_area if has_area else False
        eff_ignore_rt = ignore_room_type if filters.room_type else False
        eff_ignore_occ = ignore_occupants if filters.occupants is not None else False
        eff_amenities = tuple(amenity_ids) if amenities else ()

        key = (
            tuple(ward_ids) if ward_ids else None,
            tuple(province_ids) if province_ids else None,
            tuple(sorted(nearby)) if nearby is not None else None,
            eff_amenities,
            eff_p_pct,
            p_cap if eff_p_pct else 0,
            eff_a_pct,
            a_cap if eff_a_pct else 0,
            eff_ignore_p,
            eff_ignore_a,
            eff_ignore_rt,
            eff_ignore_occ,
        )
        if key in seen_keys:
            return
        seen_keys.add(key)
        stages.append(
            _RelaxStage(
                kind=kind,
                ward_ids=ward_ids,
                province_ids=province_ids,
                nearby=nearby,
                radius_km=radius,
                amenity_ids=eff_amenities,
                price_pct=eff_p_pct,
                price_cap=p_cap,
                area_pct=eff_a_pct,
                area_cap=a_cap,
                ignore_price=eff_ignore_p,
                ignore_area=eff_ignore_a,
                ignore_room_type=eff_ignore_rt,
                ignore_occupants=eff_ignore_occ,
            )
        )

    # Tier 1: Fine-grained tolerances (existing default window).
    for fraction in (0.5, 1):
        radius = radius_km * fraction
        nearby = {pid: d for pid, d in distances.items() if d <= radius}
        if nearby:
            add_stage("NEARBY", ward_ids=None, nearby=nearby, radius=radius)
        if price_pct:
            add_stage("PRICE", p_pct=price_pct * fraction)
        if area_pct:
            add_stage("AREA", a_pct=area_pct * fraction)
        if price_pct and area_pct:
            add_stage("PRICE_AREA", p_pct=price_pct * fraction, a_pct=area_pct * fraction)
        if nearby:
            if price_pct:
                add_stage("NEARBY_PRICE", ward_ids=None, nearby=nearby, radius=radius, p_pct=price_pct * fraction)
            if area_pct:
                add_stage("NEARBY_AREA", ward_ids=None, nearby=nearby, radius=radius, a_pct=area_pct * fraction)
            if price_pct and area_pct:
                add_stage("NEARBY_PRICE_AREA", ward_ids=None, nearby=nearby, radius=radius,
                          p_pct=price_pct * fraction, a_pct=area_pct * fraction)

    # Tier 2: Progressive wider price/area and wider nearby radius, keeping province/room_type/occupants/amenities.
    wide_price_steps = [(50, 2_000_000), (100, 5_000_000), (200, 20_000_000)] if has_price else []
    wide_area_steps = [(30, 15.0), (60, 30.0)] if has_area else []
    wider_radii = [r for r in (max(radius_km * 2, 10.0), max(radius_km * 4, 25.0), max(radius_km * 10, 50.0))
                   if distances]

    if wards:
        for p_pct, p_cap in wide_price_steps:
            add_stage("PRICE", p_pct=p_pct, p_cap=p_cap)
        for a_pct, a_cap in wide_area_steps:
            add_stage("AREA", a_pct=a_pct, a_cap=a_cap)
        if has_price or has_area:
            add_stage("EXPANDED_BOUNDS", ignore_price=True, ignore_area=True)

    for r in wider_radii:
        nearby = {pid: d for pid, d in distances.items() if d <= r}
        if nearby:
            add_stage("NEARBY", ward_ids=None, nearby=nearby, radius=r)
            for p_pct, p_cap in wide_price_steps:
                add_stage("NEARBY_PRICE", ward_ids=None, nearby=nearby, radius=r, p_pct=p_pct, p_cap=p_cap)
            if has_price or has_area:
                add_stage("NEARBY_EXPANDED", ward_ids=None, nearby=nearby, radius=r,
                          ignore_price=True, ignore_area=True)

    # Whole province (covers wards without centroid or further away in same province).
    if wards and provinces:
        add_stage("PROVINCE", ward_ids=None, province_ids=provinces)
        for p_pct, p_cap in wide_price_steps:
            add_stage("PROVINCE_PRICE", ward_ids=None, province_ids=provinces, p_pct=p_pct, p_cap=p_cap)
        if has_price or has_area:
            add_stage("PROVINCE_EXPANDED", ward_ids=None, province_ids=provinces,
                      ignore_price=True, ignore_area=True)

    # Tier 3: Relax room_type & occupants (still keeping amenities & province).
    if filters.room_type or filters.occupants is not None:
        if wards:
            add_stage("RELAX_TYPE_OCC", ignore_price=True, ignore_area=True,
                      ignore_room_type=True, ignore_occupants=True)
        if provinces:
            add_stage("PROVINCE_RELAX_TYPE_OCC", ward_ids=None, province_ids=provinces,
                      ignore_price=True, ignore_area=True,
                      ignore_room_type=True, ignore_occupants=True)

    # Tier 4: Relax amenities (keep province first, then relax everything in province).
    if amenities:
        if wards:
            add_stage("RELAX_AMENITIES", amenity_ids=(),
                      ignore_price=True, ignore_area=True)
            add_stage("RELAX_AMENITIES_ALL", amenity_ids=(),
                      ignore_price=True, ignore_area=True,
                      ignore_room_type=True, ignore_occupants=True)
        if provinces:
            add_stage("PROVINCE_RELAX_AMENITIES", ward_ids=None, province_ids=provinces,
                      amenity_ids=(), ignore_price=True, ignore_area=True,
                      ignore_room_type=True, ignore_occupants=True)

    # Tier 5: Nationwide fallback (drop province_ids too) — guaranteed to find any available room in DB.
    if provinces:
        add_stage("NATIONWIDE", ward_ids=None, province_ids=None)
        if has_price or has_area:
            add_stage("NATIONWIDE_EXPANDED", ward_ids=None, province_ids=None,
                      ignore_price=True, ignore_area=True)
        add_stage("NATIONWIDE_RELAX_TYPE_OCC", ward_ids=None, province_ids=None,
                  ignore_price=True, ignore_area=True,
                  ignore_room_type=True, ignore_occupants=True)
        add_stage("NATIONWIDE_ALL", ward_ids=None, province_ids=None, amenity_ids=(),
                  ignore_price=True, ignore_area=True,
                  ignore_room_type=True, ignore_occupants=True)
    elif not wards:
        # No location filter at all: ensure final catch-all drops every remaining constraint.
        add_stage("CATCH_ALL", ward_ids=None, province_ids=None, amenity_ids=(),
                  ignore_price=True, ignore_area=True,
                  ignore_room_type=True, ignore_occupants=True)

    return stages


def _describe_differences(
    card,
    item: dict,
    filters,
    *,
    requested_wards: list[str],
    requested_provinces: list[str],
    requested_amenity_names: list[str],
    nearby: dict[str, float] | None,
    reference: str | None,
    radius_km: float | None,
    stage_ward_ids: list[str] | None,
    stage_province_ids: list[str] | None,
) -> list[str]:
    differences: list[str] = []
    if nearby is not None:
        distance = nearby[card.property_id]
        item.update(distance_km=round(distance, 2), reference_area=reference,
                    nearby_radius_km=radius_km)
        differences.append(f"khác phường yêu cầu, cách tâm {reference} khoảng {distance:.1f} km đường thẳng")
    elif requested_wards and stage_ward_ids is None:
        if requested_provinces and stage_province_ids is None:
            loc = ", ".join(p for p in (card.ward_name, card.province_name) if p) or "khu vực khác"
            differences.append(f"khác tỉnh/khu vực yêu cầu ({loc})")
        else:
            differences.append(f"khác phường yêu cầu (khu vực {card.ward_name or 'lân cận'})")
    elif requested_provinces and stage_province_ids is None:
        loc = ", ".join(p for p in (card.ward_name, card.province_name) if p) or "tỉnh khác"
        differences.append(f"khác tỉnh yêu cầu ({loc})")

    if filters.price_max is not None and card.price > filters.price_max:
        differences.append(f"vượt ngân sách {float(card.price) - filters.price_max:,.0f} đồng/tháng")
    if filters.price_min is not None and card.price < filters.price_min:
        differences.append(f"thấp hơn khoảng giá yêu cầu {filters.price_min - float(card.price):,.0f} đồng/tháng")
    if filters.area_min is not None and card.area_m2 < filters.area_min:
        differences.append(f"diện tích nhỏ hơn yêu cầu {filters.area_min - float(card.area_m2):g} m²")
    if filters.area_max is not None and card.area_m2 > filters.area_max:
        differences.append(f"diện tích lớn hơn yêu cầu {float(card.area_m2) - filters.area_max:g} m²")
    if (
        filters.room_type
        and card.room_type_name
        and card.room_type_name.strip().lower() != filters.room_type.strip().lower()
    ):
        differences.append(f"loại phòng khác yêu cầu ({card.room_type_name})")
    if (
        filters.occupants is not None
        and card.max_occupants is not None
        and card.max_occupants < filters.occupants
    ):
        differences.append(f"sức chứa tối đa {card.max_occupants} người (ít hơn yêu cầu {filters.occupants} người)")
    if requested_amenity_names:
        present = set(card.amenities)
        missing = [name for name in requested_amenity_names if name not in present]
        if missing:
            differences.append(f"chưa có tiện ích: {', '.join(missing)}")
    return differences


def search_with_suggestions(session, filters, *, radius_km=5, price_tolerance_pct=20,
                            price_tolerance_max_vnd=500_000, area_tolerance_pct=15,
                            area_tolerance_max_m2=5, limit=8, exclude_ids=None,
                            preferred_province_id=None):
    wards, provinces = resolve_locations(
        session,
        filters.ward_or_area,
        filters.province,
        preferred_province_id=preferred_province_id,
    )
    amenities, unknown = resolve_amenity_ids(session, filters.amenities)
    if unknown:
        raise FilterResolutionError("Bạn vui lòng nói rõ tiện ích cần tìm: " + ", ".join(unknown))

    requested_amenity_names: list[str] = []
    if amenities:
        id_to_name = dict(
            session.execute(select(Amenity.id, Amenity.name).where(Amenity.id.in_(amenities))).all()
        )
        requested_amenity_names = [id_to_name[aid] for aid in amenities if aid in id_to_name]

    def fetch(
        *,
        ward_ids=wards or None,
        province_ids=provinces or None,
        nearby=None,
        amenity_ids=tuple(amenities),
        tolerance=0,
        price_cap=price_tolerance_max_vnd,
        area_tolerance=0,
        area_cap=area_tolerance_max_m2,
        ignore_price=False,
        ignore_area=False,
        ignore_room_type=False,
        ignore_occupants=False,
        excluded=exclude_ids,
    ):
        return fetch_listing_cards(
            session, filters, ward_ids=ward_ids if nearby is None else None,
            province_ids=province_ids, amenity_ids=amenity_ids, property_distances=nearby,
            price_tolerance_pct=tolerance, price_tolerance_max_vnd=price_cap,
            area_tolerance_pct=area_tolerance, area_tolerance_max_m2=area_cap,
            limit=limit, exclude_ids=excluded,
            ignore_price=ignore_price, ignore_area=ignore_area,
            ignore_room_type=ignore_room_type, ignore_occupants=ignore_occupants,
        )

    exact = fetch()
    if exact:
        return cards_to_payloads(exact, session)

    max_radius = max(float(radius_km), 50.0)
    distances, reference = _nearby_properties(session, wards, provinces, max_radius) if wards else ({}, None)
    stages = _build_expansion_stages(
        filters,
        wards,
        provinces,
        amenities,
        distances,
        radius_km=float(radius_km),
        price_tolerance_pct=price_tolerance_pct,
        price_tolerance_max_vnd=price_tolerance_max_vnd,
        area_tolerance_pct=area_tolerance_pct,
        area_tolerance_max_m2=area_tolerance_max_m2,
    )

    def run_stages(excluded):
        for stage in stages:
            cards = fetch(
                ward_ids=stage.ward_ids,
                province_ids=stage.province_ids,
                nearby=stage.nearby,
                amenity_ids=stage.amenity_ids,
                tolerance=stage.price_pct,
                price_cap=stage.price_cap,
                area_tolerance=stage.area_pct,
                area_cap=stage.area_cap,
                ignore_price=stage.ignore_price,
                ignore_area=stage.ignore_area,
                ignore_room_type=stage.ignore_room_type,
                ignore_occupants=stage.ignore_occupants,
                excluded=excluded,
            )
            if not cards:
                continue
            payloads = cards_to_payloads(cards, session)
            for card, item in zip(cards, payloads):
                differences = _describe_differences(
                    card,
                    item,
                    filters,
                    requested_wards=wards,
                    requested_provinces=provinces,
                    requested_amenity_names=requested_amenity_names,
                    nearby=stage.nearby,
                    reference=reference,
                    radius_km=stage.radius_km,
                    stage_ward_ids=stage.ward_ids,
                    stage_province_ids=stage.province_ids,
                )
                if not differences:
                    differences.append("mở rộng phạm vi tìm kiếm")
                item.update(match_type=stage.kind, differences=differences)
            return payloads
        return []

    found = run_stages(exclude_ids)
    if found:
        return found

    # If all matching listings were excluded by previous turns ("xem thêm"), fall back to showing
    # the best matches without exclude_ids so we never return empty when rooms exist in DB.
    if exclude_ids:
        exact_again = fetch(excluded=None)
        if exact_again:
            payloads = cards_to_payloads(exact_again, session)
            for item in payloads:
                item.update(match_type="REPEATED", differences=["đã hiển thị ở lượt trước"])
            return payloads
        found_again = run_stages(None)
        if found_again:
            return found_again

    return []


def compose_suggestions(listings, filters, *, price_tolerance_pct=20, price_tolerance_max_vnd=500_000,
                        exhausted_more=False):
    """Deterministic explanation prevents an LLM calling relaxed matches exact matches."""
    if not listings:
        return "Hiện hệ thống chưa có phòng nào đang mở cho thuê. Bạn thử quay lại sau nhé!"
    lines = ["Chưa có phòng khớp toàn bộ yêu cầu. Mình đã mở rộng tìm kiếm và chọn ra các phương án gần nhất để bạn cân nhắc:"]
    for index, item in enumerate(listings[:5], 1):
        amenities = ", ".join(item["amenities"])
        lines.append(f"{index}. {item['title']} — {item['price_text']}, {item['ward_text']}"
                     + (f", {amenities}" if amenities else "")
                     + ". Lưu ý: " + "; ".join(item["differences"]) + ".")
    amenities_relaxed = any(
        "chưa có tiện ích" in diff
        for item in listings
        for diff in item.get("differences", [])
    )
    if filters.amenities and not amenities_relaxed:
        lines.append(f"Bạn muốn vẫn giữ {', '.join(filters.amenities)} và ưu tiên đúng khu vực hay đúng ngân sách?")
    else:
        lines.append("Bạn muốn ưu tiên tiêu chí nào (khu vực, ngân sách hay tiện ích) để mình lọc lại sát hơn nhé?")
    return "\n".join(lines)
