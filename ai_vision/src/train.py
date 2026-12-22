"""YOLO dataset validation, class-balance audit, training, and evaluation CLI for KabadiSetu."""

from __future__ import annotations

import argparse
import importlib
import importlib.util
import json
import shutil
from dataclasses import asdict, dataclass, field
from pathlib import Path
from typing import Any, Dict, List, Optional, Tuple

from PIL import Image, UnidentifiedImageError

try:
    import yaml  # type: ignore
except ImportError:  # pragma: no cover - optional fallback if PyYAML missing
    yaml = None  # type: ignore

IMAGE_EXTENSIONS = {".jpg", ".jpeg", ".png", ".webp"}
EXPECTED_NUM_CLASSES = 6
EXPECTED_CLASS_NAMES: Tuple[str, ...] = (
    "plastic",
    "paper",
    "glass",
    "metal",
    "ewaste",
    "organic",
)


@dataclass
class DatasetValidationReport:
    """Detailed validation and class-balance report for a YOLO waste dataset."""

    valid: bool
    train_images: int = 0
    val_images: int = 0
    test_images: int = 0
    total_annotations: int = 0
    class_counts: Dict[str, int] = field(default_factory=dict)
    errors: List[str] = field(default_factory=list)
    warnings: List[str] = field(default_factory=list)

    def to_dict(self) -> Dict[str, Any]:
        return asdict(self)


@dataclass
class EvaluationMetrics:
    """Validation metrics returned by YOLOv8 model evaluation."""

    weights_path: str
    dataset_yaml: str
    split: str = "val"
    map50: Optional[float] = None
    map50_95: Optional[float] = None
    precision: Optional[float] = None
    recall: Optional[float] = None
    per_class: Dict[str, Dict[str, float]] = field(default_factory=dict)
    confusion_matrix: List[List[float]] = field(default_factory=list)


def _load_data_yaml(data_yaml: Path) -> Dict[str, Any]:
    if not data_yaml.is_file():
        return {}
    raw_text = data_yaml.read_text(encoding="utf-8", errors="ignore")
    if yaml is not None:
        parsed = yaml.safe_load(raw_text)
        return parsed if isinstance(parsed, dict) else {}
    result: Dict[str, Any] = {}
    for line in raw_text.splitlines():
        if ":" in line and not line.lstrip().startswith("#"):
            k, v = line.split(":", 1)
            v_clean = v.strip()
            if v_clean.isdigit():
                result[k.strip()] = int(v_clean)
            elif v_clean:
                result[k.strip()] = v_clean
    return result


def validate_yolo_dataset(
    dataset_dir: Path,
    num_classes: int = EXPECTED_NUM_CLASSES,
) -> DatasetValidationReport:
    """Validates YOLO split directories, image readability, label pairing, boxes, and class balance."""
    errors: List[str] = []
    warnings: List[str] = []
    counts = {"train": 0, "val": 0, "test": 0}
    total_annotations = 0
    class_counts: Dict[str, int] = {
        (EXPECTED_CLASS_NAMES[i] if i < len(EXPECTED_CLASS_NAMES) else f"class_{i}"): 0
        for i in range(num_classes)
    }

    data_yaml = dataset_dir / "data.yaml"
    if not data_yaml.is_file():
        errors.append(f"Missing dataset manifest: {data_yaml}")
    else:
        parsed_yaml = _load_data_yaml(data_yaml)
        declared_nc = parsed_yaml.get("nc")
        if declared_nc is not None and declared_nc != num_classes:
            errors.append(
                f"Dataset manifest nc={declared_nc} does not match expected {num_classes} waste classes."
            )
        declared_names = parsed_yaml.get("names")
        if isinstance(declared_names, dict) and len(declared_names) != num_classes:
            errors.append(
                f"Dataset manifest declares {len(declared_names)} class names; expected {num_classes}."
            )

    splits_to_check: List[Tuple[str, bool]] = [("train", True), ("val", True)]
    if (dataset_dir / "images" / "test").is_dir() or (dataset_dir / "labels" / "test").is_dir():
        splits_to_check.append(("test", False))

    for split, required in splits_to_check:
        img_dir = dataset_dir / "images" / split
        lbl_dir = dataset_dir / "labels" / split
        if not img_dir.is_dir():
            if required:
                errors.append(f"Missing split image directory: {img_dir}")
            continue
        if not lbl_dir.is_dir():
            if required:
                errors.append(f"Missing split label directory: {lbl_dir}")
            continue

        images = [
            p for p in img_dir.iterdir() if p.is_file() and p.suffix.lower() in IMAGE_EXTENSIONS
        ]
        counts[split] = len(images)
        if not images:
            if required:
                errors.append(f"Split '{split}' contains zero images.")
            continue

        for img_path in images:
            try:
                with Image.open(img_path) as im:
                    im.verify()
            except (UnidentifiedImageError, OSError, ValueError):
                errors.append(f"Corrupt or unreadable image file: {split}/{img_path.name}")
                continue

            lbl_path = lbl_dir / f"{img_path.stem}.txt"
            if not lbl_path.is_file():
                errors.append(f"Missing label file for {img_path.name}: {lbl_path.name}")
                continue
            lines = lbl_path.read_text(encoding="utf-8", errors="ignore").splitlines()
            for idx, raw in enumerate(lines, start=1):
                line = raw.strip()
                if not line:
                    continue
                parts = line.split()
                if len(parts) != 5:
                    errors.append(
                        f"{lbl_path.name}:{idx} expected 5 columns (class x y w h), got {len(parts)}."
                    )
                    continue
                try:
                    cls_id = int(parts[0])
                    coords: Tuple[float, ...] = tuple(float(v) for v in parts[1:])
                except ValueError:
                    errors.append(f"{lbl_path.name}:{idx} contains non-numeric values.")
                    continue
                if cls_id < 0 or cls_id >= num_classes:
                    errors.append(
                        f"{lbl_path.name}:{idx} class_id {cls_id} outside 0..{num_classes - 1}."
                    )
                else:
                    cls_key = (
                        EXPECTED_CLASS_NAMES[cls_id]
                        if cls_id < len(EXPECTED_CLASS_NAMES)
                        else f"class_{cls_id}"
                    )
                    class_counts[cls_key] = class_counts.get(cls_key, 0) + 1
                xc, yc, w, h = coords
                if not (0.0 <= xc <= 1.0 and 0.0 <= yc <= 1.0 and 0.0 < w <= 1.0 and 0.0 < h <= 1.0):
                    errors.append(
                        f"{lbl_path.name}:{idx} normalized bbox values out of bounds: {coords}."
                    )
                total_annotations += 1

    zero_classes = [name for name, count in class_counts.items() if count == 0]
    if zero_classes and total_annotations > 0:
        warnings.append(
            "Classes with zero annotations: " + ", ".join(zero_classes)
        )
    nonzero_counts = [count for count in class_counts.values() if count > 0]
    if len(nonzero_counts) >= 2 and min(nonzero_counts) > 0:
        ratio = max(nonzero_counts) / min(nonzero_counts)
        if ratio > 10.0:
            warnings.append(
                f"Class imbalance detected (max/min box ratio {ratio:.1f}:1); collect more samples for underrepresented classes."
            )

    return DatasetValidationReport(
        valid=len(errors) == 0 and counts["train"] > 0 and counts["val"] > 0,
        train_images=counts["train"],
        val_images=counts["val"],
        test_images=counts["test"],
        total_annotations=total_annotations,
        class_counts=class_counts,
        errors=errors,
        warnings=warnings,
    )


def _resolved_data_yaml(dataset_dir: Path, split: str = "val") -> Path:
    """Writes a resolved YOLO data manifest with an explicit dataset path for Ultralytics."""
    src_yaml = dataset_dir / "data.yaml"
    parsed = _load_data_yaml(src_yaml)
    names = parsed.get("names") or {i: n for i, n in enumerate(EXPECTED_CLASS_NAMES)}
    if isinstance(names, list):
        names_block = "\n".join(f"  {i}: {name}" for i, name in enumerate(names))
    elif isinstance(names, dict):
        names_block = "\n".join(f"  {k}: {v}" for k, v in names.items())
    else:
        names_block = "\n".join(f"  {i}: {n}" for i, n in enumerate(EXPECTED_CLASS_NAMES))

    resolved_dir = dataset_dir.parent / "runs"
    resolved_dir.mkdir(parents=True, exist_ok=True)
    test_rel = "images/holdout_real" if split == "holdout_real" else parsed.get("test", "images/test")
    out_name = "resolved_holdout_data.yaml" if split == "holdout_real" else "resolved_data.yaml"
    out_yaml = resolved_dir / out_name
    out_yaml.write_text(
        f"path: {dataset_dir.resolve().as_posix()}\n"
        f"train: {parsed.get('train', 'images/train')}\n"
        f"val: {parsed.get('val', 'images/val')}\n"
        f"test: {test_rel}\n"
        f"nc: {parsed.get('nc', EXPECTED_NUM_CLASSES)}\n"
        f"names:\n{names_block}\n",
        encoding="utf-8",
    )
    return out_yaml


def train_yolo_model(
    *,
    dataset_dir: Path,
    base_weights: str = "yolov8n.pt",
    epochs: int = 50,
    imgsz: int = 640,
    batch: int = 16,
    patience: int = 10,
    seed: int = 42,
    workers: int = 4,
    resume: bool = False,
    device: Optional[str] = None,
    output_weights: Optional[Path] = None,
    close_mosaic: int = 10,
    copy_paste: float = 0.15,
    mixup: float = 0.05,
    scale: float = 0.5,
    cos_lr: bool = True,
    run_name: str = "kabadisetu_waste",
) -> Path:
    """Validates dataset, trains YOLOv8 with early stopping, and backs up any existing weights."""
    report = validate_yolo_dataset(dataset_dir)
    if not report.valid:
        joined = "\n  - ".join(report.errors)
        raise ValueError(f"Dataset validation failed:\n  - {joined}")

    if importlib.util.find_spec("ultralytics") is None:
        raise RuntimeError(
            "ultralytics is not installed. Run `pip install -r ai_vision/requirements.txt` first."
        )

    ultralytics = importlib.import_module("ultralytics")
    model = ultralytics.YOLO(base_weights)
    resolved_yaml = _resolved_data_yaml(dataset_dir)
    train_kwargs: Dict[str, Any] = {
        "data": str(resolved_yaml),
        "epochs": epochs,
        "imgsz": imgsz,
        "batch": batch,
        "patience": patience,
        "seed": seed,
        "workers": workers,
        "resume": resume,
        "exist_ok": True,
        "cos_lr": cos_lr,
        "close_mosaic": close_mosaic,
        "copy_paste": copy_paste,
        "mixup": mixup,
        "scale": scale,
        "project": str(dataset_dir.parent / "runs"),
        "name": run_name,
    }
    if device:
        train_kwargs["device"] = device

    results = model.train(**train_kwargs)

    save_dir = Path(getattr(results, "save_dir", dataset_dir.parent / "runs" / run_name))
    best_src = save_dir / "weights" / "best.pt"
    if not best_src.is_file():
        raise FileNotFoundError(f"Training completed without producing weights at {best_src}.")

    target = output_weights or (dataset_dir.parent / "models" / "best.pt")
    target.parent.mkdir(parents=True, exist_ok=True)
    if target.is_file():
        backup = target.with_name(f"{target.stem}.bak{target.suffix}")
        shutil.copy2(target, backup)
    shutil.copy2(best_src, target)
    return target


def evaluate_yolo_model(
    *,
    weights_path: Path,
    dataset_dir: Path,
    imgsz: int = 640,
    split: str = "val",
) -> EvaluationMetrics:
    """Evaluates trained YOLOv8 weights against val/test split with per-class metrics & confusion matrix."""
    if not weights_path.is_file():
        raise FileNotFoundError(f"Trained weights not found at: {weights_path}")

    report = validate_yolo_dataset(dataset_dir)
    if not report.valid:
        joined = "\n  - ".join(report.errors)
        raise ValueError(f"Dataset validation failed before evaluation:\n  - {joined}")

    if importlib.util.find_spec("ultralytics") is None:
        raise RuntimeError(
            "ultralytics is not installed. Run `pip install -r ai_vision/requirements.txt` first."
        )

    ultralytics = importlib.import_module("ultralytics")
    model = ultralytics.YOLO(str(weights_path))
    data_yaml = _resolved_data_yaml(dataset_dir, split=split)
    ultra_split = "test" if split == "holdout_real" else split
    val_results = model.val(
        data=str(data_yaml),
        imgsz=imgsz,
        split=ultra_split,
        project=str(dataset_dir.parent / "runs"),
        name=f"eval_{split}",
        exist_ok=True,
    )

    box_metrics = getattr(val_results, "box", None)
    names_map = getattr(val_results, "names", None) or getattr(model, "names", {})
    per_class: Dict[str, Dict[str, float]] = {}

    def _safe_seq(attr: str) -> List[Any]:
        val = getattr(box_metrics, attr, None)
        return val.tolist() if hasattr(val, "tolist") else (list(val) if val is not None else [])

    ap_class_idx = _safe_seq("ap_class_index")
    p_arr = _safe_seq("p")
    r_arr = _safe_seq("r")
    ap50_arr = _safe_seq("ap50")
    ap_arr = _safe_seq("ap")
    for pos, cls_id in enumerate(ap_class_idx):
        cls_name = (
            str(names_map.get(int(cls_id), f"class_{cls_id}"))
            if isinstance(names_map, dict)
            else (
                str(names_map[int(cls_id)])
                if isinstance(names_map, (list, tuple)) and int(cls_id) < len(names_map)
                else f"class_{cls_id}"
            )
        )
        per_class[cls_name] = {
            "precision": round(float(p_arr[pos]), 4) if pos < len(p_arr) else 0.0,
            "recall": round(float(r_arr[pos]), 4) if pos < len(r_arr) else 0.0,
            "map50": round(float(ap50_arr[pos]), 4) if pos < len(ap50_arr) else 0.0,
            "map50_95": round(float(ap_arr[pos]), 4) if pos < len(ap_arr) else 0.0,
        }

    cm_obj = getattr(val_results, "confusion_matrix", None)
    cm_raw = getattr(cm_obj, "matrix", None)
    cm_list: List[List[float]] = cm_raw.tolist() if hasattr(cm_raw, "tolist") else []

    return EvaluationMetrics(
        weights_path=str(weights_path),
        dataset_yaml=str(data_yaml),
        split=split,
        map50=getattr(box_metrics, "map50", None),
        map50_95=getattr(box_metrics, "map", None),
        precision=getattr(box_metrics, "mp", None),
        recall=getattr(box_metrics, "mr", None),
        per_class=per_class,
        confusion_matrix=cm_list,
    )


def main() -> None:
    root = Path(__file__).resolve().parents[1]
    parser = argparse.ArgumentParser(description="Validate, train, and evaluate KabadiSetu YOLOv8 waste detector.")
    parser.add_argument("--dataset", type=Path, default=root / "dataset")
    parser.add_argument("--validate-only", action="store_true")
    parser.add_argument("--evaluate", action="store_true")
    parser.add_argument("--split", default="val", choices=["val", "test", "holdout_real"])
    parser.add_argument("--weights", default="yolov8n.pt")
    parser.add_argument("--output-weights", type=Path, default=root / "models" / "best.pt")
    parser.add_argument("--epochs", type=int, default=50)
    parser.add_argument("--imgsz", type=int, default=640)
    parser.add_argument("--batch", type=int, default=16)
    parser.add_argument("--patience", type=int, default=10)
    parser.add_argument("--seed", type=int, default=42)
    parser.add_argument("--workers", type=int, default=4)
    parser.add_argument("--close-mosaic", type=int, default=10)
    parser.add_argument("--copy-paste", type=float, default=0.15)
    parser.add_argument("--mixup", type=float, default=0.05)
    parser.add_argument("--scale", type=float, default=0.5)
    parser.add_argument("--run-name", default="kabadisetu_waste")
    parser.add_argument("--resume", action="store_true")
    parser.add_argument("--device", default=None)
    parser.add_argument("--json", action="store_true")
    args = parser.parse_args()

    report = validate_yolo_dataset(args.dataset)
    if args.json:
        print(json.dumps(report.to_dict(), indent=2))
    else:
        print(
            f"Dataset check: valid={report.valid}, train={report.train_images}, "
            f"val={report.val_images}, test={report.test_images}, boxes={report.total_annotations}"
        )
        print(f"Class counts: {report.class_counts}")
        for warn in report.warnings:
            print(f"  WARNING: {warn}")
        for err in report.errors[:20]:
            print(f"  ERROR: {err}")

    if args.validate_only or not report.valid:
        raise SystemExit(0 if report.valid else 1)

    if args.evaluate:
        metrics = evaluate_yolo_model(
            weights_path=args.output_weights,
            dataset_dir=args.dataset,
            imgsz=args.imgsz,
            split=args.split,
        )
        print(json.dumps(asdict(metrics), indent=2))
        return

    trained_path = train_yolo_model(
        dataset_dir=args.dataset,
        base_weights=args.weights,
        epochs=args.epochs,
        imgsz=args.imgsz,
        batch=args.batch,
        patience=args.patience,
        seed=args.seed,
        workers=args.workers,
        resume=args.resume,
        device=args.device,
        output_weights=args.output_weights,
        close_mosaic=args.close_mosaic,
        copy_paste=args.copy_paste,
        mixup=args.mixup,
        scale=args.scale,
        run_name=args.run_name,
    )
    print(f"Trained YOLOv8 weights saved to: {trained_path}")


if __name__ == "__main__":
    main()
