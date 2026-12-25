"""Geographic coordinate validation, coarse area privacy, and Haversine utilities."""

from __future__ import annotations

import math
from typing import Optional, Tuple

from sqlalchemy.orm import Session

from app.models.location import SavedLocation

EARTH_RADIUS_KM = 6371.0088
COARSE_GRID_DEGREES = 0.015  # ~1.6 km grid cell for discovery without street precision


def is_valid_coordinate_pair(
    latitude: Optional[float],
    longitude: Optional[float],
) -> bool:
    """Returns True only when both coordinates are finite and in valid WGS84 bounds."""
    if latitude is None or longitude is None:
        return False
    try:
        lat = float(latitude)
        lng = float(longitude)
    except (TypeError, ValueError):
        return False
    if not (math.isfinite(lat) and math.isfinite(lng)):
        return False
    return -90.0 <= lat <= 90.0 and -180.0 <= lng <= 180.0


def normalize_coordinate_pair(
    latitude: Optional[float],
    longitude: Optional[float],
) -> Tuple[Optional[float], Optional[float]]:
    """Validates and normalizes an optional coordinate pair (all-or-nothing)."""
    if latitude is None and longitude is None:
        return None, None
    if latitude is None or longitude is None:
        raise ValueError("Both latitude and longitude must be provided together.")
    try:
        lat = float(latitude)
        lng = float(longitude)
    except (TypeError, ValueError) as exc:
        raise ValueError("Coordinates must be valid numeric values.") from exc
    if not (math.isfinite(lat) and math.isfinite(lng)):
        raise ValueError("Coordinates must be finite numbers.")
    if not (-90.0 <= lat <= 90.0):
        raise ValueError("Latitude must be between -90 and 90.")
    if not (-180.0 <= lng <= 180.0):
        raise ValueError("Longitude must be between -180 and 180.")
    return round(lat, 6), round(lng, 6)


def coarsen_coordinates(
    latitude: Optional[float],
    longitude: Optional[float],
) -> Tuple[Optional[float], Optional[float]]:
    """Returns deterministic grid-center coarse area coordinates for discovery privacy."""
    if not is_valid_coordinate_pair(latitude, longitude):
        return None, None
    lat = float(latitude)  # type: ignore[arg-type]
    lng = float(longitude)  # type: ignore[arg-type]
    coarse_lat = (math.floor(lat / COARSE_GRID_DEGREES) + 0.5) * COARSE_GRID_DEGREES
    coarse_lng = (math.floor(lng / COARSE_GRID_DEGREES) + 0.5) * COARSE_GRID_DEGREES
    coarse_lat = max(-90.0, min(90.0, round(coarse_lat, 4)))
    coarse_lng = max(-180.0, min(180.0, round(coarse_lng, 4)))
    return coarse_lat, coarse_lng


def haversine_km(
    lat1: Optional[float],
    lng1: Optional[float],
    lat2: Optional[float],
    lng2: Optional[float],
) -> Optional[float]:
    """Calculates real great-circle distance in km only when both points are valid."""
    if not (
        is_valid_coordinate_pair(lat1, lng1) and is_valid_coordinate_pair(lat2, lng2)
    ):
        return None
    phi1 = math.radians(float(lat1))  # type: ignore[arg-type]
    phi2 = math.radians(float(lat2))  # type: ignore[arg-type]
    d_phi = math.radians(float(lat2) - float(lat1))  # type: ignore[arg-type]
    d_lambda = math.radians(float(lng2) - float(lng1))  # type: ignore[arg-type]

    a = (
        math.sin(d_phi / 2.0) ** 2
        + math.cos(phi1) * math.cos(phi2) * (math.sin(d_lambda / 2.0) ** 2)
    )
    c = 2.0 * math.atan2(math.sqrt(a), math.sqrt(max(0.0, 1.0 - a)))
    return round(EARTH_RADIUS_KM * c, 2)


def get_user_default_coordinates(
    db: Session,
    user_id: str,
) -> Tuple[Optional[float], Optional[float]]:
    """Returns coordinates of the user's explicit default saved location, if any."""
    row = (
        db.query(SavedLocation)
        .filter(
            SavedLocation.user_id == user_id,
            SavedLocation.is_default.is_(True),
        )
        .order_by(SavedLocation.updated_at.desc())
        .first()
    )
    if row is None:
        return None, None
    if not is_valid_coordinate_pair(row.latitude, row.longitude):
        return None, None
    return float(row.latitude), float(row.longitude)
