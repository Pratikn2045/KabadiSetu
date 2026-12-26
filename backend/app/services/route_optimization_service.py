"""Extensible Haversine route optimization engine (Nearest-Neighbor + 2-opt).

Never invents road travel times, ETAs, or fuel savings. Designed with a clean
abstract optimizer boundary so future road-routing providers can plug in cleanly.
"""

from __future__ import annotations

from abc import ABC, abstractmethod
from dataclasses import dataclass
from typing import Dict, List, Optional, Tuple

from app.services.geo_service import haversine_km, is_valid_coordinate_pair

ESTIMATED_DISTANCE_LABEL = "Estimated straight-line distance"
MISSING_COORDS_LABEL = (
    "Coordinates unavailable for one or more stops; straight-line distance is partial or unavailable."
)


@dataclass(frozen=True)
class StopNode:
    """Internal stop representation consumed by route optimizers."""

    stop_id: str
    current_sequence: int
    locked: bool
    latitude: Optional[float]
    longitude: Optional[float]

    @property
    def has_coords(self) -> bool:
        return is_valid_coordinate_pair(self.latitude, self.longitude)


@dataclass(frozen=True)
class RouteOptimizationPlan:
    """Ordered stop IDs, per-stop leg distances, total distance, and mode/label."""

    ordered_stop_ids: List[str]
    leg_distances_km: Dict[str, Optional[float]]
    estimated_distance_km: Optional[float]
    distance_label: str
    optimization_mode: str
    missing_coordinates_count: int


def _path_distance(
    origin: Optional[Tuple[float, float]],
    nodes: List[StopNode],
) -> float:
    total = 0.0
    prev = origin
    for node in nodes:
        if not node.has_coords:
            continue
        if prev is not None:
            dist = haversine_km(prev[0], prev[1], node.latitude, node.longitude)
            if dist is not None:
                total += dist
        prev = (float(node.latitude), float(node.longitude))  # type: ignore[arg-type]
    return round(total, 2)


def _compute_sequence_legs(
    ordered_nodes: List[StopNode],
    origin: Optional[Tuple[float, float]],
) -> Tuple[Dict[str, Optional[float]], Optional[float], int, str]:
    legs: Dict[str, Optional[float]] = {}
    prev: Optional[Tuple[float, float]] = origin
    total_km = 0.0
    computed_segments = 0
    missing_count = 0

    for node in ordered_nodes:
        if not node.has_coords:
            legs[node.stop_id] = None
            missing_count += 1
            continue
        cur = (float(node.latitude), float(node.longitude))  # type: ignore[arg-type]
        if prev is not None:
            seg = haversine_km(prev[0], prev[1], cur[0], cur[1])
            legs[node.stop_id] = seg
            if seg is not None:
                total_km += seg
                computed_segments += 1
        else:
            legs[node.stop_id] = 0.0
        prev = cur

    if not ordered_nodes or (computed_segments == 0 and missing_count == len(ordered_nodes)):
        return legs, None, missing_count, MISSING_COORDS_LABEL

    if computed_segments == 0 and origin is None and len(ordered_nodes) == 1:
        # Single stop without explicit origin has 0 km straight-line inter-stop distance
        return legs, 0.0, missing_count, ESTIMATED_DISTANCE_LABEL

    label = (
        ESTIMATED_DISTANCE_LABEL
        if missing_count == 0
        else f"{ESTIMATED_DISTANCE_LABEL} ({missing_count} stop(s) missing coordinates)"
    )
    return legs, round(total_km, 2), missing_count, label


class BaseRouteOptimizer(ABC):
    """Abstract optimizer contract to keep routing extensible for future providers."""

    @abstractmethod
    def optimize(
        self,
        nodes: List[StopNode],
        *,
        origin: Optional[Tuple[float, float]] = None,
    ) -> RouteOptimizationPlan:
        """Returns optimized ordering while keeping completed/locked stops fixed."""


class HaversineRouteOptimizer(BaseRouteOptimizer):
    """Nearest-Neighbor + 2-opt optimizer using straight-line Haversine distance."""

    def optimize(
        self,
        nodes: List[StopNode],
        *,
        origin: Optional[Tuple[float, float]] = None,
    ) -> RouteOptimizationPlan:
        ordered_input = sorted(nodes, key=lambda n: n.current_sequence)
        locked_nodes = [n for n in ordered_input if n.locked]
        unlocked_nodes = [n for n in ordered_input if not n.locked]

        with_coords = [n for n in unlocked_nodes if n.has_coords]
        without_coords = [n for n in unlocked_nodes if not n.has_coords]

        # Starting reference for unlocked stops is last locked coordinate stop or route origin
        effective_origin = origin
        for ln in reversed(locked_nodes):
            if ln.has_coords:
                effective_origin = (float(ln.latitude), float(ln.longitude))  # type: ignore[arg-type]
                break

        optimized_coords = self._nearest_neighbor(with_coords, effective_origin)
        optimized_coords = self._two_opt(optimized_coords, effective_origin)

        final_nodes = [*locked_nodes, *optimized_coords, *without_coords]
        legs, total_km, missing_count, label = _compute_sequence_legs(final_nodes, origin)

        mode = (
            "incomplete_coordinates"
            if missing_count > 0 or len(with_coords) == 0
            else "nearest_neighbor_2opt"
        )
        return RouteOptimizationPlan(
            ordered_stop_ids=[n.stop_id for n in final_nodes],
            leg_distances_km=legs,
            estimated_distance_km=total_km,
            distance_label=label,
            optimization_mode=mode,
            missing_coordinates_count=missing_count,
        )

    def _nearest_neighbor(
        self,
        nodes: List[StopNode],
        origin: Optional[Tuple[float, float]],
    ) -> List[StopNode]:
        if len(nodes) <= 1:
            return list(nodes)

        remaining = list(nodes)
        result: List[StopNode] = []
        current_point = origin
        if current_point is None:
            first = remaining.pop(0)
            result.append(first)
            current_point = (float(first.latitude), float(first.longitude))  # type: ignore[arg-type]

        while remaining:
            best_idx = 0
            best_dist = float("inf")
            for idx, cand in enumerate(remaining):
                d = haversine_km(
                    current_point[0],
                    current_point[1],
                    cand.latitude,
                    cand.longitude,
                )
                dist_val = d if d is not None else float("inf")
                if dist_val < best_dist:
                    best_dist = dist_val
                    best_idx = idx
            chosen = remaining.pop(best_idx)
            result.append(chosen)
            current_point = (float(chosen.latitude), float(chosen.longitude))  # type: ignore[arg-type]

        return result

    def _two_opt(
        self,
        nodes: List[StopNode],
        origin: Optional[Tuple[float, float]],
    ) -> List[StopNode]:
        n = len(nodes)
        if n < 3:
            return nodes

        route = list(nodes)
        best_dist = _path_distance(origin, route)
        improved = True
        while improved:
            improved = False
            for i in range(0, n - 1):
                for j in range(i + 1, n):
                    # When origin is absent, keep index 0 fixed or allow swap cleanly
                    cand = route[:i] + list(reversed(route[i : j + 1])) + route[j + 1 :]
                    cand_dist = _path_distance(origin, cand)
                    if cand_dist + 1e-6 < best_dist:
                        route = cand
                        best_dist = cand_dist
                        improved = True
                        break
                if improved:
                    break
        return route


def recalculate_sequence(
    nodes: List[StopNode],
    *,
    origin: Optional[Tuple[float, float]] = None,
    mode: str = "manual",
) -> RouteOptimizationPlan:
    """Computes straight-line distances for a caller-specified stop order without reordering."""
    ordered = sorted(nodes, key=lambda n: n.current_sequence)
    legs, total_km, missing_count, label = _compute_sequence_legs(ordered, origin)
    effective_mode = mode if missing_count == 0 else "incomplete_coordinates"
    return RouteOptimizationPlan(
        ordered_stop_ids=[n.stop_id for n in ordered],
        leg_distances_km=legs,
        estimated_distance_km=total_km,
        distance_label=label,
        optimization_mode=effective_mode,
        missing_coordinates_count=missing_count,
    )
