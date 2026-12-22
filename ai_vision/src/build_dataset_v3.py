"""Reproducible Phase 3F dataset builder for KabadiSetu (saves separately to ai_vision/dataset_v3).

Fixes the v2 training split collapse (which dropped all Garbage Classification 3 images and
left train with only 38 glass and 8 organic boxes) while strictly excluding every image
in `test` (180) and `holdout_real` (263) by SHA-256, perceptual dHash, and Roboflow base stem.
"""

from __future__ import annotations

import argparse
import hashlib
import json
import random
import shutil
from collections import Counter
from pathlib import Path
from typing import Any, Dict, List, Optional, Set, Tuple

from PIL import Image, UnidentifiedImageError

from ai_vision.src.prepare_dataset import (
    _collect_coco_records,
    _image_content_hash,
)
from ai_vision.src.train import EXPECTED_CLASS_NAMES, validate_yolo_dataset

IMAGE_EXTS = {".jpg", ".jpeg", ".png", ".webp"}


def _dhash_int(img_path: Path, size: int = 8) -> int:
    """Computes a 64-bit difference hash (dHash) to catch re-encoded/resized duplicates."""
    with Image.open(img_path) as im:
        im = im.convert("L").resize((size + 1, size), Image.Resampling.LANCZOS)
        px = list(im.getdata())
    val = 0
    for row in range(size):
        offset = row * (size + 1)
        for col in range(size):
            val = (val << 1) | (1 if px[offset + col] > px[offset + col + 1] else 0)
    return val


def _roboflow_base_stem(filename: str) -> str:
    """Extracts original base stem before Roboflow `.rf.<hash>` augmentation suffix."""
    return filename.split(".rf.")[0]


def _collect_bd_records(
    *,
    images_dir: Path,
    labels_dir: Path,
    source_tag: str,
    min_box_px: float = 4.0,
) -> Tuple[List[Dict[str, Any]], int]:
    """Converts Bangladesh Recyclable Waste YOLO polygon/bbox labels to canonical 0/1 classes."""
    # Canonical BD classes: 0: Paper -> 1 (paper), 1..3: Plastic* -> 0 (plastic)
    bd_map = {0: 1, 1: 0, 2: 0, 3: 0}
    records: List[Dict[str, Any]] = []
    skipped = 0

    for src_img in sorted(images_dir.iterdir()):
        if not src_img.is_file() or src_img.suffix.lower() not in IMAGE_EXTS:
            continue
        lbl_path = labels_dir / f"{src_img.stem}.txt"
        if not lbl_path.is_file():
            skipped += 1
            continue
        try:
            with Image.open(src_img) as pil_img:
                pil_img.verify()
            with Image.open(src_img) as pil_img:
                width, height = pil_img.size
        except (UnidentifiedImageError, OSError, ValueError):
            skipped += 1
            continue
        if width <= 0 or height <= 0:
            skipped += 1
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
            mapped = bd_map.get(ext_cls)
            if mapped is None:
                continue
            if len(coords) == 4:
                xc, yc, nw, nh = coords
            elif len(coords) >= 6 and len(coords) % 2 == 0:
                xs = coords[0::2]
                ys = coords[1::2]
                x1, x2 = max(0.0, min(xs)), min(1.0, max(xs))
                y1, y2 = max(0.0, min(ys)), min(1.0, max(ys))
                xc, yc, nw, nh = (x1 + x2) / 2.0, (y1 + y2) / 2.0, x2 - x1, y2 - y1
            else:
                continue
            if nw * width < min_box_px or nh * height < min_box_px:
                continue
            if not (0.0 <= xc <= 1.0 and 0.0 <= yc <= 1.0 and 0.0 < nw <= 1.0 and 0.0 < nh <= 1.0):
                continue
            yolo_lines.append(f"{mapped} {xc:.6f} {yc:.6f} {nw:.6f} {nh:.6f}")
            cls_ids.append(mapped)

        if not yolo_lines:
            skipped += 1
            continue

        records.append(
            {
                "source": source_tag,
                "src_img": src_img,
                "img_hash": _image_content_hash(src_img),
                "base_stem": _roboflow_base_stem(src_img.name),
                "yolo_lines": yolo_lines,
                "cls_ids": cls_ids,
            }
        )
    return records, skipped


def _collect_giz_records(
    *,
    giz_dir: Path,
    min_box_px: float = 4.0,
) -> Tuple[List[Dict[str, Any]], int]:
    """Collects GIZ E-Waste YOLO labels mapped to ewaste (4), filtering unsure (7) and tiny boxes."""
    images_dir = giz_dir / "images"
    labels_dir = giz_dir / "labels"
    giz_map = {0: 4, 1: 4, 2: 4, 3: 4, 4: 4, 5: 4, 6: 4}
    records: List[Dict[str, Any]] = []
    skipped = 0

    for src_img in sorted(images_dir.iterdir()):
        if not src_img.is_file() or src_img.suffix.lower() not in IMAGE_EXTS:
            continue
        lbl_path = labels_dir / f"{src_img.stem}.txt"
        if not lbl_path.is_file():
            skipped += 1
            continue
        try:
            with Image.open(src_img) as pil_img:
                pil_img.verify()
            with Image.open(src_img) as pil_img:
                width, height = pil_img.size
        except (UnidentifiedImageError, OSError, ValueError):
            skipped += 1
            continue
        if width <= 0 or height <= 0:
            skipped += 1
            continue

        yolo_lines: List[str] = []
        cls_ids: List[int] = []
        for raw_line in lbl_path.read_text(encoding="utf-8", errors="ignore").splitlines():
            parts = raw_line.strip().split()
            if len(parts) != 5:
                continue
            try:
                ext_cls = int(parts[0])
                xc, yc, nw, nh = (float(v) for v in parts[1:])
            except ValueError:
                continue
            mapped = giz_map.get(ext_cls)
            if mapped is None:
                continue
            if nw * width < min_box_px or nh * height < min_box_px:
                continue
            if not (0.0 <= xc <= 1.0 and 0.0 <= yc <= 1.0 and 0.0 < nw <= 1.0 and 0.0 < nh <= 1.0):
                continue
            yolo_lines.append(f"{mapped} {xc:.6f} {yc:.6f} {nw:.6f} {nh:.6f}")
            cls_ids.append(mapped)

        if not yolo_lines:
            skipped += 1
            continue

        records.append(
            {
                "source": "giz_ewaste_ccby4",
                "src_img": src_img,
                "img_hash": _image_content_hash(src_img),
                "base_stem": src_img.stem,
                "yolo_lines": yolo_lines,
                "cls_ids": cls_ids,
            }
        )
    return records, skipped


def build_proposed_v3_dataset(
    *,
    sources_dir: Path,
    baseline_dataset_dir: Path,
    output_dataset_dir: Path,
    seed: int = 42,
) -> Dict[str, Any]:
    """Builds balanced 6-class dataset_v3 while leaving baseline_dataset_dir untouched."""
    rng = random.Random(seed)

    # 1. Build strict exclusion sets from untouched test & holdout_real
    excl_sha: Set[str] = set()
    excl_dhash: Set[int] = set()
    for sp in ("test", "holdout_real"):
        sp_dir = baseline_dataset_dir / "images" / sp
        if sp_dir.is_dir():
            for p in sp_dir.iterdir():
                if p.is_file() and p.suffix.lower() in IMAGE_EXTS:
                    excl_sha.add(_image_content_hash(p))
                    excl_dhash.add(_dhash_int(p))

    bd_can = (
        sources_dir
        / "bd_recyclable_waste"
        / "extracted"
        / "bangladesh_recyclable_waste_dataset"
        / "data_canonical_75-15-10"
    )
    excl_bd_stems: Set[str] = set()
    for bsp in ("train", "valid", "test"):
        b_img_dir = bd_can / bsp / "images"
        if b_img_dir.is_dir():
            for p in b_img_dir.iterdir():
                if p.is_file() and _image_content_hash(p) in excl_sha:
                    excl_bd_stems.add(_roboflow_base_stem(p.name))

    gc3_dir = sources_dir / "garbage_classification_3"
    excl_gc3_stems: Set[str] = set()
    for gsp in ("train", "valid", "test"):
        g_img_dir = gc3_dir / gsp
        if g_img_dir.is_dir():
            for p in g_img_dir.iterdir():
                if p.is_file() and p.suffix.lower() in IMAGE_EXTS and _image_content_hash(p) in excl_sha:
                    excl_gc3_stems.add(_roboflow_base_stem(p.name))

    # Global dedup state for train + val candidates
    seen_sha: Set[str] = set(excl_sha)
    seen_dhash: Set[int] = set(excl_dhash)
    seen_bd_stems: Set[str] = set(excl_bd_stems)
    seen_gc3_stems: Set[str] = set(excl_gc3_stems)
    duplicates_removed = 0

    def _accept_record(rec: Dict[str, Any], source_kind: str) -> bool:
        nonlocal duplicates_removed
        h = rec["img_hash"]
        if h in seen_sha:
            duplicates_removed += 1
            return False
        stem = rec.get("base_stem", "")
        if source_kind == "bd" and stem in seen_bd_stems:
            duplicates_removed += 1
            return False
        if source_kind == "gc3" and stem in seen_gc3_stems:
            duplicates_removed += 1
            return False
        dh = _dhash_int(rec["src_img"])
        if dh in seen_dhash:
            duplicates_removed += 1
            return False
        seen_sha.add(h)
        seen_dhash.add(dh)
        if source_kind == "bd":
            seen_bd_stems.add(stem)
        elif source_kind == "gc3":
            seen_gc3_stems.add(stem)
        return True

    train_records: List[Dict[str, Any]] = []
    val_records: List[Dict[str, Any]] = []

    # 2. TACO (real cluttered multi-object scenes) -> 80% train / 20% val
    taco_root = sources_dir / "taco" / "extracted" / "TACO" / "data"
    taco_recs, _, _, _ = _collect_coco_records(
        coco_json_path=taco_root / "annotations.json",
        images_root=taco_root,
        source_tag="taco_ccby4",
    )
    taco_clean = [r for r in taco_recs if _accept_record(r, "taco")]
    rng.shuffle(taco_clean)
    n_taco_train = int(round(len(taco_clean) * 0.8))
    train_records.extend(taco_clean[:n_taco_train])
    val_records.extend(taco_clean[n_taco_train:])

    # 3. GIZ E-Waste -> 80% train / 20% val (cap 500 train / 125 val)
    giz_recs, _ = _collect_giz_records(giz_dir=sources_dir / "giz_ewaste")
    giz_clean = [r for r in giz_recs if _accept_record(r, "giz")]
    rng.shuffle(giz_clean)
    giz_selected = giz_clean[:625]
    n_giz_train = min(500, int(round(len(giz_selected) * 0.8)))
    train_records.extend(giz_selected[:n_giz_train])
    val_records.extend(giz_selected[n_giz_train:])

    # 4. Bangladesh Recyclable Waste (canonical train -> train, canonical valid -> val)
    bd_train_raw, _ = _collect_bd_records(
        images_dir=bd_can / "train" / "images",
        labels_dir=bd_can / "train" / "labels",
        source_tag="bd_rw_train_ccby4",
    )
    bd_valid_raw, _ = _collect_bd_records(
        images_dir=bd_can / "valid" / "images",
        labels_dir=bd_can / "valid" / "labels",
        source_tag="bd_rw_val_ccby4",
    )
    rng.shuffle(bd_train_raw)
    rng.shuffle(bd_valid_raw)
    bd_train_clean: List[Dict[str, Any]] = []
    for r in bd_train_raw:
        if len(bd_train_clean) >= 1000:
            break
        if _accept_record(r, "bd"):
            bd_train_clean.append(r)
    bd_val_clean: List[Dict[str, Any]] = []
    for r in bd_valid_raw:
        if len(bd_val_clean) >= 250:
            break
        if _accept_record(r, "bd"):
            bd_val_clean.append(r)
    train_records.extend(bd_train_clean)
    val_records.extend(bd_val_clean)

    # 5. Garbage Classification 3 (train -> train, valid/test -> val) balanced across 5 non-ewaste classes
    def _sample_gc3(coco_path: Path, img_root: Path, tag: str, targets: Dict[int, int]) -> List[Dict[str, Any]]:
        recs, _, _, _ = _collect_coco_records(
            coco_json_path=coco_path,
            images_root=img_root,
            source_tag=tag,
        )
        for r in recs:
            r["base_stem"] = _roboflow_base_stem(r["src_img"].name)

        # Prefer cleaner images for organic (5) to avoid single-image 50-box cluster skew
        by_cls: Dict[int, List[Dict[str, Any]]] = {c: [] for c in targets}
        for r in recs:
            cls_set = set(r["cls_ids"])
            # Assign image to rarest target class it contains
            candidates = [c for c in cls_set if c in targets]
            if not candidates:
                continue
            primary = min(candidates, key=lambda c: targets[c])
            by_cls[primary].append(r)

        picked: List[Dict[str, Any]] = []
        for cls_id, quota in targets.items():
            pool = by_cls[cls_id]
            if cls_id == 5:
                # Prefer organic images with <= 12 boxes first, then others
                moderate = [r for r in pool if len(r["cls_ids"]) <= 12]
                dense = [r for r in pool if len(r["cls_ids"]) > 12]
                rng.shuffle(moderate)
                rng.shuffle(dense)
                ordered = moderate + dense
            else:
                rng.shuffle(pool)
                ordered = pool
            count = 0
            for r in ordered:
                if count >= quota:
                    break
                if _accept_record(r, "gc3"):
                    picked.append(r)
                    count += 1
        return picked

    gc3_train_picked = _sample_gc3(
        gc3_dir / "train" / "_annotations.coco.json",
        gc3_dir / "train",
        "gc3_train_ccby4",
        # 0: plastic, 1: paper, 2: glass, 3: metal, 5: organic
        targets={2: 750, 3: 750, 5: 350, 1: 350, 0: 350},
    )
    gc3_val_picked = _sample_gc3(
        gc3_dir / "valid" / "_annotations.coco.json",
        gc3_dir / "valid",
        "gc3_valid_ccby4",
        targets={2: 180, 3: 180, 5: 90, 1: 90, 0: 75},
    )
    # Supplement any remaining val paper/plastic quota from clean GC3/test (excluding baseline test)
    val_cls_counts = Counter(c for r in gc3_val_picked for c in r["cls_ids"])
    extra_val_targets = {
        1: max(0, 90 - val_cls_counts.get(1, 0) // 3),
        0: max(0, 75 - val_cls_counts.get(0, 0) // 3),
    }
    if any(v > 0 for v in extra_val_targets.values()):
        gc3_val_extra = _sample_gc3(
            gc3_dir / "test" / "_annotations.coco.json",
            gc3_dir / "test",
            "gc3_test_ccby4",
            targets=extra_val_targets,
        )
        gc3_val_picked.extend(gc3_val_extra)

    train_records.extend(gc3_train_picked)
    val_records.extend(gc3_val_picked)

    # 6. Materialize output_dataset_dir cleanly (never touching baseline_dataset_dir)
    if output_dataset_dir.exists():
        shutil.rmtree(output_dataset_dir)
    for sp in ("train", "val", "test", "holdout_real"):
        (output_dataset_dir / "images" / sp).mkdir(parents=True, exist_ok=True)
        (output_dataset_dir / "labels" / sp).mkdir(parents=True, exist_ok=True)

    split_counts: Dict[str, int] = {"train": 0, "val": 0, "test": 0, "holdout_real": 0}
    split_class_counts: Dict[str, Dict[str, int]] = {
        sp: {n: 0 for n in EXPECTED_CLASS_NAMES} for sp in ("train", "val", "test", "holdout_real")
    }
    source_counts: Counter[str] = Counter()

    def _write_split(records: List[Dict[str, Any]], sp: str) -> None:
        for rec in records:
            stem = f"{rec['source']}_{rec['img_hash'][:12]}"
            ext = rec["src_img"].suffix.lower()
            shutil.copy2(rec["src_img"], output_dataset_dir / "images" / sp / f"{stem}{ext}")
            (output_dataset_dir / "labels" / sp / f"{stem}.txt").write_text(
                "\n".join(rec["yolo_lines"]) + "\n", encoding="utf-8"
            )
            split_counts[sp] += 1
            source_counts[rec["source"]] += 1
            for cid in rec["cls_ids"]:
                split_class_counts[sp][EXPECTED_CLASS_NAMES[cid]] += 1

    _write_split(train_records, "train")
    _write_split(val_records, "val")

    # Copy untouched test and holdout_real read-only into dataset_v3 for unified validation/eval
    for sp in ("test", "holdout_real"):
        src_img_dir = baseline_dataset_dir / "images" / sp
        src_lbl_dir = baseline_dataset_dir / "labels" / sp
        for img_p in sorted(src_img_dir.iterdir()):
            if not img_p.is_file() or img_p.suffix.lower() not in IMAGE_EXTS:
                continue
            lbl_p = src_lbl_dir / f"{img_p.stem}.txt"
            shutil.copy2(img_p, output_dataset_dir / "images" / sp / img_p.name)
            shutil.copy2(lbl_p, output_dataset_dir / "labels" / sp / lbl_p.name)
            split_counts[sp] += 1
            for raw in lbl_p.read_text(encoding="utf-8", errors="ignore").splitlines():
                parts = raw.strip().split()
                if len(parts) == 5 and parts[0].isdigit():
                    cid = int(parts[0])
                    if 0 <= cid < len(EXPECTED_CLASS_NAMES):
                        split_class_counts[sp][EXPECTED_CLASS_NAMES[cid]] += 1

    (output_dataset_dir / "data.yaml").write_text(
        "# KabadiSetu Phase 3F proposed balanced 6-class dataset\n"
        "path: .\n"
        "train: images/train\n"
        "val: images/val\n"
        "test: images/test\n\n"
        "nc: 6\n"
        "names:\n"
        + "\n".join(f"  {i}: {n}" for i, n in enumerate(EXPECTED_CLASS_NAMES))
        + "\n",
        encoding="utf-8",
    )
    (output_dataset_dir / "holdout_data.yaml").write_text(
        "path: .\n"
        "train: images/train\n"
        "val: images/val\n"
        "test: images/holdout_real\n\n"
        "nc: 6\n"
        "names:\n"
        + "\n".join(f"  {i}: {n}" for i, n in enumerate(EXPECTED_CLASS_NAMES))
        + "\n",
        encoding="utf-8",
    )

    manifest = {
        "version": "v3_proposed",
        "seed": seed,
        "licenses": {
            "taco_ccby4": "CC BY 4.0 (Zenodo 3354286)",
            "gc3_ccby4": "CC BY 4.0 (keremberke/garbage-object-detection)",
            "giz_ewaste_ccby4": "CC BY 4.0 (GIZ/e-waste-dataset-yolo-labels)",
            "bd_rw_ccby4": "CC BY 4.0 (Zenodo 22043339)",
        },
        "sources": dict(source_counts),
        "duplicates_removed": duplicates_removed,
        "split_counts": split_counts,
        "split_class_counts": split_class_counts,
    }
    (output_dataset_dir / "dataset_manifest.json").write_text(
        json.dumps(manifest, indent=2), encoding="utf-8"
    )
    return manifest


def main() -> None:
    ai_root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description="Build separate Phase 3F balanced 6-class dataset_v3.")
    parser.add_argument("--sources-dir", type=Path, default=ai_root / "sources")
    parser.add_argument("--baseline-dataset", type=Path, default=ai_root / "dataset")
    parser.add_argument("--output", type=Path, default=ai_root / "dataset_v3")
    parser.add_argument("--seed", type=int, default=42)
    args = parser.parse_args()

    manifest = build_proposed_v3_dataset(
        sources_dir=args.sources_dir,
        baseline_dataset_dir=args.baseline_dataset,
        output_dataset_dir=args.output,
        seed=args.seed,
    )
    report = validate_yolo_dataset(args.output)
    print(json.dumps({"manifest": manifest, "validation": report.to_dict()}, indent=2))
    if not report.valid:
        raise SystemExit(1)


if __name__ == "__main__":
    main()
