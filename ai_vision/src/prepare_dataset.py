"""Reproducible dataset conversion, class-mapping, and split pipeline for KabadiSetu YOLOv8."""

from __future__ import annotations

import argparse
import hashlib
import json
import random
import shutil
from collections import Counter
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Any, Dict, Iterable, List, Optional, Tuple

from PIL import Image, UnidentifiedImageError

from ai_vision.src.train import EXPECTED_CLASS_NAMES, validate_yolo_dataset

# Canonical 6-class KabadiSetu class IDs matching ai_vision/dataset/data.yaml
KABADISETU_CLASS_TO_ID: Dict[str, int] = {
    name: idx for idx, name in enumerate(EXPECTED_CLASS_NAMES)
}

# Exact label mapping from TACO / public waste taxonomies to KabadiSetu 6 classes.
# Any label not listed here (e.g., Cigarette, Shoe, Unlabeled litter) is excluded.
SOURCE_LABEL_MAP: Dict[str, str] = {
    # Plastic (0)
    "plastic": "plastic",
    "pet": "plastic",
    "hdpe": "plastic",
    "ldpe": "plastic",
    "pp": "plastic",
    "ps": "plastic",
    "clear plastic bottle": "plastic",
    "plastic drink bottle": "plastic",
    "other plastic bottle": "plastic",
    "plastic bottle cap": "plastic",
    "plastic cap": "plastic",
    "disposable plastic cup": "plastic",
    "other plastic cup": "plastic",
    "disposable food container": "plastic",
    "plastic lid": "plastic",
    "plastic bag & wrapper": "plastic",
    "single-use carrier bag": "plastic",
    "garbage bag": "plastic",
    "polypropylene bag": "plastic",
    "crisp packet": "plastic",
    "plastic film": "plastic",
    "other plastic wrapper": "plastic",
    "plastic straw": "plastic",
    "plastic utensils": "plastic",
    "plastic glooves": "plastic",
    "plastic gloves": "plastic",
    "plastic container": "plastic",
    "other plastic container": "plastic",
    "spread tub": "plastic",
    "tupperware": "plastic",
    "six pack rings": "plastic",
    "styrofoam piece": "plastic",
    "foam cup": "plastic",
    "foam food container": "plastic",
    "squeeze tube": "plastic",
    "other plastic": "plastic",
    "soft plastic": "plastic",
    "rigid plastic": "plastic",
    # Paper & Cardboard (1)
    "paper": "paper",
    "cardboard": "paper",
    "carton": "paper",
    "corrugated carton": "paper",
    "drink carton": "paper",
    "egg carton": "paper",
    "meal carton": "paper",
    "other carton": "paper",
    "pizza box": "paper",
    "paper cup": "paper",
    "paper bag": "paper",
    "paper straw": "paper",
    "magazine paper": "paper",
    "normal paper": "paper",
    "tissues": "paper",
    "wrapping paper": "paper",
    "toilet tube": "paper",
    "newspaper": "paper",
    # Glass (2)
    "glass": "glass",
    "glass bottle": "glass",
    "glass jar": "glass",
    "glass cup": "glass",
    "broken glass": "glass",
    # Metal (3)
    "metal": "metal",
    "aluminium foil": "metal",
    "aluminum foil": "metal",
    "aluminium blister pack": "metal",
    "drink can": "metal",
    "food can": "metal",
    "aerosol": "metal",
    "metal bottle cap": "metal",
    "metal lid": "metal",
    "pop tab": "metal",
    "scrap metal": "metal",
    "tin": "metal",
    "copper": "metal",
    "iron": "metal",
    # E-Waste (4)
    "ewaste": "ewaste",
    "e-waste": "ewaste",
    "battery": "ewaste",
    "batteries": "ewaste",
    "pcb": "ewaste",
    "circuit board": "ewaste",
    "printed circuit board": "ewaste",
    "mobile phone": "ewaste",
    "smartphone": "ewaste",
    "charger": "ewaste",
    "cable": "ewaste",
    "wires": "ewaste",
    "keyboard": "ewaste",
    "laptop": "ewaste",
    "electronic": "ewaste",
    # Organic (5)
    "organic": "organic",
    "food waste": "organic",
    "biodegradable": "organic",
    "compost": "organic",
    "vegetable": "organic",
    "fruit peel": "organic",
}


@dataclass
class DatasetPrepSummary:
    """Summary of dataset conversion, deduplication, and stratified split."""

    source_name: str
    license_name: str
    images_written: int = 0
    images_skipped: int = 0
    duplicates_removed: int = 0
    annotations_written: int = 0
    annotations_unmapped: int = 0
    split_counts: Dict[str, int] = field(default_factory=dict)
    class_counts: Dict[str, int] = field(default_factory=dict)
    split_class_counts: Dict[str, Dict[str, int]] = field(default_factory=dict)
    unmapped_labels: Dict[str, int] = field(default_factory=dict)

    def to_dict(self) -> Dict[str, Any]:
        return asdict(self)


def _image_content_hash(img_path: Path) -> str:
    """Computes SHA-256 hash of raw file bytes to prevent duplicate/leakage across splits."""
    h = hashlib.sha256()
    with img_path.open("rb") as f:
        for chunk in iter(lambda: f.read(65536), b""):
            h.update(chunk)
    return h.hexdigest()


def _stratified_split_assignments(
    items: List[Tuple[Any, ...]],
    primary_class_fn,
    ratios: Tuple[float, float, float],
    seed: int,
) -> Dict[str, List[Tuple[Any, ...]]]:
    """Allocates items across train/val/test preserving class stratification and zero leakage."""
    train_r, val_r, _test_r = ratios
    by_class: Dict[int, List[Tuple[Any, ...]]] = {}
    for item in items:
        by_class.setdefault(primary_class_fn(item), []).append(item)

    rng = random.Random(seed)
    splits: Dict[str, List[Tuple[Any, ...]]] = {"train": [], "val": [], "test": []}
    for _cls_id, group in sorted(by_class.items()):
        rng.shuffle(group)
        total = len(group)
        if total == 1:
            splits["train"].append(group[0])
            continue
        if total == 2:
            splits["train"].append(group[0])
            splits["val"].append(group[1])
            continue
        n_train = max(1, int(round(total * train_r)))
        n_val = max(1, int(round(total * val_r)))
        if n_train + n_val >= total:
            n_train = max(1, total - 2)
            n_val = 1
        splits["train"].extend(group[:n_train])
        splits["val"].extend(group[n_train : n_train + n_val])
        splits["test"].extend(group[n_train + n_val :])
    return splits


def map_source_label(label: str, custom_map: Optional[Dict[str, str]] = None) -> Optional[int]:
    """Maps an external category label onto 0..5, or returns None if out of scope."""
    normalized = " ".join((label or "").strip().lower().split())
    if not normalized:
        return None
    mapping = custom_map if custom_map is not None else SOURCE_LABEL_MAP
    target_name = mapping.get(normalized)
    if target_name is None:
        return None
    return KABADISETU_CLASS_TO_ID.get(target_name)


def prepare_coco_to_yolo(
    *,
    coco_json_path: Path,
    images_root: Path,
    output_dataset_dir: Path,
    source_name: str = "custom_coco",
    license_name: str = "CC BY 4.0",
    split_ratios: Tuple[float, float, float] = (0.7, 0.2, 0.1),
    seed: int = 42,
    min_box_px: float = 4.0,
) -> DatasetPrepSummary:
    """Converts verified COCO annotations into KabadiSetu 6-class YOLO splits."""
    if not coco_json_path.is_file():
        raise FileNotFoundError(f"COCO annotation file not found: {coco_json_path}")
    if not images_root.is_dir():
        raise NotADirectoryError(f"Images root directory not found: {images_root}")

    train_r, val_r, test_r = split_ratios
    if abs((train_r + val_r + test_r) - 1.0) > 1e-6:
        raise ValueError("split_ratios must sum to 1.0 (e.g., (0.7, 0.2, 0.1)).")

    payload = json.loads(coco_json_path.read_text(encoding="utf-8"))
    categories_by_id: Dict[int, str] = {
        int(c["id"]): str(c["name"]) for c in payload.get("categories", [])
    }
    images_by_id: Dict[int, Dict[str, Any]] = {
        int(im["id"]): im for im in payload.get("images", [])
    }
    anns_by_image: Dict[int, List[Dict[str, Any]]] = {}
    for ann in payload.get("annotations", []):
        img_id = int(ann["image_id"])
        anns_by_image.setdefault(img_id, []).append(ann)

    summary = DatasetPrepSummary(
        source_name=source_name,
        license_name=license_name,
        split_counts={"train": 0, "val": 0, "test": 0},
        class_counts={name: 0 for name in EXPECTED_CLASS_NAMES},
        split_class_counts={
            s: {name: 0 for name in EXPECTED_CLASS_NAMES} for s in ("train", "val", "test")
        },
    )
    unmapped_counter: Counter[str] = Counter()
    seen_hashes: set[str] = set()

    valid_items: List[Tuple[Path, int, int, List[str], List[int]]] = []
    for img_id, img_meta in sorted(images_by_id.items()):
        rel_file = str(img_meta.get("file_name", ""))
        src_img = (images_root / rel_file).resolve()
        if not src_img.is_file():
            summary.images_skipped += 1
            continue

        img_hash = _image_content_hash(src_img)
        if img_hash in seen_hashes:
            summary.duplicates_removed += 1
            continue

        try:
            with Image.open(src_img) as pil_img:
                pil_img.verify()
            with Image.open(src_img) as pil_img:
                width, height = pil_img.size
        except (UnidentifiedImageError, OSError, ValueError):
            summary.images_skipped += 1
            continue

        if width <= 0 or height <= 0:
            summary.images_skipped += 1
            continue

        yolo_lines: List[str] = []
        item_classes: List[int] = []
        for ann in anns_by_image.get(img_id, []):
            raw_cat = categories_by_id.get(int(ann.get("category_id", -1)), "")
            mapped_cls = map_source_label(raw_cat)
            if mapped_cls is None:
                summary.annotations_unmapped += 1
                if raw_cat:
                    unmapped_counter[raw_cat] += 1
                continue

            bbox = ann.get("bbox") or []
            if len(bbox) != 4:
                continue
            bx, by, bw, bh = (float(v) for v in bbox)
            if bw < min_box_px or bh < min_box_px:
                continue

            xc = max(0.0, min(1.0, (bx + bw / 2.0) / width))
            yc = max(0.0, min(1.0, (by + bh / 2.0) / height))
            nw = max(0.0001, min(1.0, bw / width))
            nh = max(0.0001, min(1.0, bh / height))
            yolo_lines.append(f"{mapped_cls} {xc:.6f} {yc:.6f} {nw:.6f} {nh:.6f}")
            item_classes.append(mapped_cls)
            summary.annotations_written += 1
            cls_name = EXPECTED_CLASS_NAMES[mapped_cls]
            summary.class_counts[cls_name] += 1

        if not yolo_lines:
            summary.images_skipped += 1
            continue

        seen_hashes.add(img_hash)
        valid_items.append((src_img, img_id, width, yolo_lines, item_classes))

    # Stratify by rarest class present in the image to preserve minority-class coverage across splits
    cls_freq = Counter(c for item in valid_items for c in item[4])
    split_groups = _stratified_split_assignments(
        valid_items,
        primary_class_fn=lambda item: min(item[4], key=lambda c: cls_freq[c]),
        ratios=split_ratios,
        seed=seed,
    )

    for split in ("train", "val", "test"):
        (output_dataset_dir / "images" / split).mkdir(parents=True, exist_ok=True)
        (output_dataset_dir / "labels" / split).mkdir(parents=True, exist_ok=True)

    for split, items_in_split in split_groups.items():
        for src_img, img_id, _w, yolo_lines, item_classes in items_in_split:
            digest = hashlib.sha1(f"{img_id}:{src_img.name}".encode("utf-8")).hexdigest()[:8]
            out_stem = f"{src_img.stem}_{digest}"
            shutil.copy2(
                src_img,
                output_dataset_dir / "images" / split / f"{out_stem}{src_img.suffix.lower()}",
            )
            (output_dataset_dir / "labels" / split / f"{out_stem}.txt").write_text(
                "\n".join(yolo_lines) + "\n", encoding="utf-8"
            )
            summary.images_written += 1
            summary.split_counts[split] += 1
            for c_id in item_classes:
                summary.split_class_counts[split][EXPECTED_CLASS_NAMES[c_id]] += 1

    data_yaml = output_dataset_dir / "data.yaml"
    if not data_yaml.is_file():
        data_yaml.write_text(
            "path: .\ntrain: images/train\nval: images/val\ntest: images/test\n\nnc: 6\nnames:\n"
            + "\n".join(f"  {i}: {name}" for i, name in enumerate(EXPECTED_CLASS_NAMES))
            + "\n",
            encoding="utf-8",
        )

    summary.unmapped_labels = dict(unmapped_counter.most_common(25))
    (output_dataset_dir / "dataset_manifest.json").write_text(
        json.dumps(summary.to_dict(), indent=2),
        encoding="utf-8",
    )
    return summary


def _collect_coco_records(
    *,
    coco_json_path: Path,
    images_root: Path,
    source_tag: str,
    min_box_px: float = 4.0,
) -> Tuple[List[Dict[str, Any]], Counter[str], int, int]:
    """Extracts validated YOLO box records from a COCO JSON annotation file."""
    payload = json.loads(coco_json_path.read_text(encoding="utf-8"))
    cats = {int(c["id"]): str(c["name"]) for c in payload.get("categories", [])}
    imgs = {int(im["id"]): im for im in payload.get("images", [])}
    anns_by_img: Dict[int, List[Dict[str, Any]]] = {}
    for ann in payload.get("annotations", []):
        anns_by_img.setdefault(int(ann["image_id"]), []).append(ann)

    records: List[Dict[str, Any]] = []
    unmapped_counter: Counter[str] = Counter()
    unmapped_boxes = 0
    skipped_imgs = 0

    for img_id, meta in sorted(imgs.items()):
        src_img = (images_root / str(meta.get("file_name", ""))).resolve()
        if not src_img.is_file():
            skipped_imgs += 1
            continue
        try:
            with Image.open(src_img) as pil_img:
                pil_img.verify()
            with Image.open(src_img) as pil_img:
                width, height = pil_img.size
        except (UnidentifiedImageError, OSError, ValueError):
            skipped_imgs += 1
            continue
        if width <= 0 or height <= 0:
            skipped_imgs += 1
            continue

        yolo_lines: List[str] = []
        cls_ids: List[int] = []
        for ann in anns_by_img.get(img_id, []):
            raw_cat = cats.get(int(ann.get("category_id", -1)), "")
            mapped = map_source_label(raw_cat)
            if mapped is None:
                unmapped_boxes += 1
                if raw_cat:
                    unmapped_counter[raw_cat] += 1
                continue
            bbox = ann.get("bbox") or []
            if len(bbox) != 4:
                continue
            bx, by, bw, bh = (float(v) for v in bbox)
            if bw < min_box_px or bh < min_box_px:
                continue
            xc = max(0.0, min(1.0, (bx + bw / 2.0) / width))
            yc = max(0.0, min(1.0, (by + bh / 2.0) / height))
            nw = max(0.0001, min(1.0, bw / width))
            nh = max(0.0001, min(1.0, bh / height))
            yolo_lines.append(f"{mapped} {xc:.6f} {yc:.6f} {nw:.6f} {nh:.6f}")
            cls_ids.append(mapped)

        if not yolo_lines:
            skipped_imgs += 1
            continue

        records.append(
            {
                "source": source_tag,
                "src_img": src_img,
                "img_hash": _image_content_hash(src_img),
                "yolo_lines": yolo_lines,
                "cls_ids": cls_ids,
            }
        )
    return records, unmapped_counter, unmapped_boxes, skipped_imgs


def _collect_yolo_records(
    *,
    images_dir: Path,
    labels_dir: Path,
    class_id_map: Dict[int, Optional[int]],
    class_names_by_id: Dict[int, str],
    source_tag: str,
) -> Tuple[List[Dict[str, Any]], Counter[str], int, int]:
    """Extracts and validates YOLO box records given an external class_id -> 0..5 mapping."""
    records: List[Dict[str, Any]] = []
    unmapped_counter: Counter[str] = Counter()
    unmapped_boxes = 0
    skipped_imgs = 0

    for src_img in sorted(images_dir.iterdir()):
        if not src_img.is_file() or src_img.suffix.lower() not in {".jpg", ".jpeg", ".png", ".webp"}:
            continue
        lbl_path = labels_dir / f"{src_img.stem}.txt"
        if not lbl_path.is_file():
            skipped_imgs += 1
            continue
        try:
            with Image.open(src_img) as pil_img:
                pil_img.verify()
            with Image.open(src_img) as pil_img:
                width, height = pil_img.size
        except (UnidentifiedImageError, OSError, ValueError):
            skipped_imgs += 1
            continue
        if width <= 0 or height <= 0:
            skipped_imgs += 1
            continue

        yolo_lines: List[str] = []
        cls_ids: List[int] = []
        for raw_line in lbl_path.read_text(encoding="utf-8", errors="ignore").splitlines():
            parts = raw_line.strip().split()
            if len(parts) < 5:
                continue
            try:
                ext_cls = int(parts[0])
                coords = [float(v) for v in parts[1:]]
            except ValueError:
                continue
            mapped = class_id_map.get(ext_cls)
            if mapped is None:
                unmapped_boxes += 1
                unmapped_counter[class_names_by_id.get(ext_cls, f"cls_{ext_cls}")] += 1
                continue
            if len(coords) == 4:
                xc, yc, nw, nh = coords
            elif len(coords) >= 6 and len(coords) % 2 == 0:
                # Convert YOLO segmentation polygon vertices into a tight axis-aligned bbox
                xs = coords[0::2]
                ys = coords[1::2]
                x1, x2 = max(0.0, min(xs)), min(1.0, max(xs))
                y1, y2 = max(0.0, min(ys)), min(1.0, max(ys))
                xc, yc, nw, nh = (x1 + x2) / 2.0, (y1 + y2) / 2.0, x2 - x1, y2 - y1
            else:
                continue
            if not (0.0 <= xc <= 1.0 and 0.0 <= yc <= 1.0 and 0.0 < nw <= 1.0 and 0.0 < nh <= 1.0):
                continue
            yolo_lines.append(f"{mapped} {xc:.6f} {yc:.6f} {nw:.6f} {nh:.6f}")
            cls_ids.append(mapped)

        if not yolo_lines:
            skipped_imgs += 1
            continue

        records.append(
            {
                "source": source_tag,
                "src_img": src_img,
                "img_hash": _image_content_hash(src_img),
                "yolo_lines": yolo_lines,
                "cls_ids": cls_ids,
            }
        )
    return records, unmapped_counter, unmapped_boxes, skipped_imgs


def prepare_multi_source_dataset(
    *,
    sources_dir: Path,
    output_dataset_dir: Path,
    max_per_class: int = 400,
    seed: int = 42,
) -> Dict[str, Any]:
    """Combines TACO + Garbage Classification 3 + GIZ E-Waste into a clean balanced 6-class dataset."""
    all_records: List[Dict[str, Any]] = []
    total_unmapped: Counter[str] = Counter()
    unmapped_count = 0
    skipped_count = 0

    # 1. TACO (Zenodo CC BY 4.0) — prioritized first for real cluttered waste scenes
    taco_root = sources_dir / "taco" / "extracted" / "TACO" / "data"
    if (taco_root / "annotations.json").is_file():
        recs, umap, ub, sk = _collect_coco_records(
            coco_json_path=taco_root / "annotations.json",
            images_root=taco_root,
            source_tag="taco_ccby4",
        )
        all_records.extend(recs)
        total_unmapped.update(umap)
        unmapped_count += ub
        skipped_count += sk

    # 2. GIZ E-Waste (HuggingFace CC BY 4.0) — ACs..TV -> ewaste (4); 'unsure' -> None
    giz_root = sources_dir / "giz_ewaste"
    if (giz_root / "images").is_dir() and (giz_root / "labels").is_dir():
        giz_map = {0: 4, 1: 4, 2: 4, 3: 4, 4: 4, 5: 4, 6: 4, 7: None}
        giz_names = {
            0: "ACs", 1: "Compressors", 2: "Computers", 3: "Fridges",
            4: "Laptops", 5: "Microwave", 6: "TV", 7: "unsure",
        }
        recs, umap, ub, sk = _collect_yolo_records(
            images_dir=giz_root / "images",
            labels_dir=giz_root / "labels",
            class_id_map=giz_map,
            class_names_by_id=giz_names,
            source_tag="giz_ewaste_ccby4",
        )
        all_records.extend(recs)
        total_unmapped.update(umap)
        unmapped_count += ub
        skipped_count += sk

    # 3. Garbage Classification 3 (Roboflow / HuggingFace CC BY 4.0)
    gc_root = sources_dir / "garbage_classification_3"
    for sp in ("train", "valid", "test"):
        ann_file = gc_root / sp / "_annotations.coco.json"
        if ann_file.is_file():
            recs, umap, ub, sk = _collect_coco_records(
                coco_json_path=ann_file,
                images_root=gc_root / sp,
                source_tag=f"gc3_{sp}_ccby4",
            )
            all_records.extend(recs)
            total_unmapped.update(umap)
            unmapped_count += ub
            skipped_count += sk

    # Global SHA-256 deduplication across all sources
    seen_hashes: set[str] = set()
    unique_records: List[Dict[str, Any]] = []
    duplicates_removed = 0
    for rec in all_records:
        h = rec["img_hash"]
        if h in seen_hashes:
            duplicates_removed += 1
            continue
        seen_hashes.add(h)
        unique_records.append(rec)

    # Balance up to max_per_class per rarest class in each image (preserving TACO & GIZ priority)
    cls_freq = Counter(c for rec in unique_records for c in rec["cls_ids"])
    rng = random.Random(seed)
    by_primary: Dict[int, List[Dict[str, Any]]] = {i: [] for i in range(6)}
    for rec in unique_records:
        primary = min(rec["cls_ids"], key=lambda c: cls_freq[c])
        by_primary[primary].append(rec)

    selected: List[Dict[str, Any]] = []
    for cls_id, group in by_primary.items():
        prioritized = [r for r in group if not r["source"].startswith("gc3_")]
        secondary = [r for r in group if r["source"].startswith("gc3_")]
        rng.shuffle(prioritized)
        rng.shuffle(secondary)
        combined = (prioritized + secondary)[:max_per_class]
        for r in combined:
            r["primary_cls"] = cls_id
        selected.extend(combined)

    split_groups = _stratified_split_assignments(
        [(r,) for r in selected],
        primary_class_fn=lambda item: int(item[0]["primary_cls"]),
        ratios=(0.7, 0.2, 0.1),
        seed=seed,
    )

    # Clean output images/labels dirs before populating verified dataset
    for sub in ("images", "labels"):
        target_sub = output_dataset_dir / sub
        if target_sub.exists():
            shutil.rmtree(target_sub)
    for sp in ("train", "val", "test"):
        (output_dataset_dir / "images" / sp).mkdir(parents=True, exist_ok=True)
        (output_dataset_dir / "labels" / sp).mkdir(parents=True, exist_ok=True)

    split_hashes: Dict[str, set[str]] = {s: set() for s in ("train", "val", "test")}
    split_counts = {"train": 0, "val": 0, "test": 0}
    split_class_counts = {s: {n: 0 for n in EXPECTED_CLASS_NAMES} for s in ("train", "val", "test")}
    source_counts: Counter[str] = Counter()
    total_boxes = 0

    for sp, items in split_groups.items():
        for (rec,) in items:
            out_stem = f"{rec['source']}_{rec['img_hash'][:12]}"
            shutil.copy2(
                rec["src_img"],
                output_dataset_dir / "images" / sp / f"{out_stem}{rec['src_img'].suffix.lower()}",
            )
            (output_dataset_dir / "labels" / sp / f"{out_stem}.txt").write_text(
                "\n".join(rec["yolo_lines"]) + "\n", encoding="utf-8"
            )
            split_hashes[sp].add(rec["img_hash"])
            split_counts[sp] += 1
            source_counts[rec["source"]] += 1
            for cid in rec["cls_ids"]:
                split_class_counts[sp][EXPECTED_CLASS_NAMES[cid]] += 1
                total_boxes += 1

    leakage = bool(
        (split_hashes["train"] & split_hashes["val"])
        or (split_hashes["train"] & split_hashes["test"])
        or (split_hashes["val"] & split_hashes["test"])
    )

    manifest = {
        "sources": dict(source_counts),
        "total_images": sum(split_counts.values()),
        "total_annotations": total_boxes,
        "duplicates_removed": duplicates_removed,
        "images_skipped": skipped_count,
        "unmapped_annotations_excluded": unmapped_count,
        "unmapped_top_labels": dict(total_unmapped.most_common(15)),
        "split_counts": split_counts,
        "split_class_counts": split_class_counts,
        "leakage_detected": leakage,
    }
    (output_dataset_dir / "dataset_manifest.json").write_text(
        json.dumps(manifest, indent=2), encoding="utf-8"
    )
    return manifest


def main() -> None:
    root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description="Convert and merge CC BY 4.0 waste datasets to KabadiSetu 6-class YOLO format.")
    parser.add_argument("--build-sources", action="store_true", help="Build combined dataset from ai_vision/sources")
    parser.add_argument("--sources-dir", type=Path, default=root / "sources")
    parser.add_argument("--max-per-class", type=int, default=400)
    parser.add_argument("--coco-json", type=Path, help="Path to local COCO annotations.json")
    parser.add_argument("--images-root", type=Path, help="Directory containing source images referenced by file_name")
    parser.add_argument("--output", type=Path, default=root / "dataset", help="Target YOLO dataset directory")
    parser.add_argument("--source-name", default="taco", help="Dataset source identifier recorded in manifest")
    parser.add_argument("--license", default="CC BY 4.0", help="Dataset license recorded in manifest")
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()

    if args.build_sources:
        manifest = prepare_multi_source_dataset(
            sources_dir=args.sources_dir,
            output_dataset_dir=args.output,
            max_per_class=args.max_per_class,
            seed=args.seed,
        )
        report = validate_yolo_dataset(args.output)
        print(json.dumps({"manifest": manifest, "validation": report.to_dict()}, indent=2))
        if not report.valid or manifest.get("leakage_detected"):
            raise SystemExit(1)
        return

    if not args.coco_json or not args.images_root:
        parser.error("--coco-json and --images-root are required unless --build-sources is specified.")

    summary = prepare_coco_to_yolo(
        coco_json_path=args.coco_json,
        images_root=args.images_root,
        output_dataset_dir=args.output,
        source_name=args.source_name,
        license_name=args.license,
        seed=args.seed,
    )
    report = validate_yolo_dataset(args.output)
    print(json.dumps({"conversion": summary.to_dict(), "validation": report.to_dict()}, indent=2))
    if not report.valid:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
