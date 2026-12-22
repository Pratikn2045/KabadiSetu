# KabadiSetu Waste Detection Dataset Guide

## 1. Six Target Classes (`ai_vision/dataset/data.yaml`)

| Class ID | Label | Scope Examples |
| :--- | :--- | :--- |
| `0` | `plastic` | PET bottles, HDPE containers, poly bags, wrappers, plastic lids |
| `1` | `paper` | Newspapers, corrugated cardboard, cartons, magazines, office paper |
| `2` | `glass` | Clear/colored glass bottles, jars, wrapped broken glass |
| `3` | `metal` | Aluminium drink cans, tin food cans, foil, scrap iron, copper |
| `4` | `ewaste` | Circuit boards (PCBs), batteries, mobile phones, chargers, cables |
| `5` | `organic` | Vegetable peels, fruit scraps, wet kitchen food waste |

---

## 2. Public Dataset Comparison & Licensing

| Dataset | Source | Annotations | Classes Covered | License | Commercial Suitability & Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **TACO** (Trash Annotations in Context) | `github.com/pedropro/TACO` | COCO JSON (bboxes + polygons, ~1,500 imgs / ~4,784 boxes) | `plastic`, `paper`, `glass`, `metal` (only tiny battery/food counts) | **CC BY 4.0** | Permitted with attribution: Pedro F. Proença & Pedro Simões (arXiv:2003.06975). Images must be fetched locally via TACO's official script (verify per-image Flickr availability). |
| **TrashNet** | `github.com/garythung/trashnet` | Image-level folder labels ONLY (~2,527 imgs, no bboxes) | `plastic`, `paper`/cardboard, `glass`, `metal` | **MIT License** | Commercial/modification permitted with copyright notice. **Gap:** Lacks bounding boxes (requires annotation before YOLO object detection) and uses white posterboard backgrounds; misses `ewaste` and `organic`. |
| **ZeroWaste** | `github.com/dbash/zerowaste` | COCO segmentation/detection (conveyor scenes) | Cardboard/paper, plastic, metal | **CC BY-NC 4.0** | **Non-Commercial only** — excluded from commercial KabadiSetu deployment without separate permission; misses `glass`, `ewaste`, `organic`. |
| **WaRP** | `github.com/Cognitive-AI-Systems/WaRP` | Conveyor detection labels (28 industrial sub-classes) | Industrial plastics, glass, cardboard | Research/custom | Primarily MRF conveyor belt imagery rather than Indian household scrap bundles; misses `ewaste` and `organic`. |
| **E-Waste & Organic Supplements** | Roboflow Universe / Mendeley / Kaggle (`CC BY 4.0` / `Apache 2.0`) | YOLO / COCO detection boxes | `ewaste` (PCBs, batteries, cables, phones), `organic` (food/kitchen waste) | Verify per-package (**CC BY 4.0** / **Apache 2.0** / **CC0**) | Required to fill the `ewaste` and `organic` gap left by TACO/TrashNet. |

---

## 3. Label Mapping & Exclusions (`ai_vision/src/prepare_dataset.py`)

`SOURCE_LABEL_MAP` maps 60+ public waste taxonomy names into KabadiSetu's canonical `0..5` IDs:
- Unmappable street litter (`Cigarette`, `Shoe`, `Unlabeled litter`, `Styrofoam`-free dirt/foliage debris) is **excluded** cleanly.
- Images with unreadable files, zero valid mapped boxes, or tiny boxes `< 4 px` are skipped and audited in `dataset_manifest.json`.

---

## 4. Reproducible Preparation, Training & Evaluation Commands

1. **Acquire permitted local source data & verify licenses** (e.g., download TACO images via `pedropro/TACO` + any `CC BY 4.0` e-waste/organic supplements into `C:/datasets/taco/`).
2. **Convert, map, and split deterministically (70% train / 20% val / 10% test):**
   ```bash
   python ai_vision/src/prepare_dataset.py \
     --coco-json C:/datasets/taco/data/annotations.json \
     --images-root C:/datasets/taco/data \
     --output ai_vision/dataset \
     --source-name taco \
     --license "CC BY 4.0"
   ```
3. **Validate dataset integrity & class balance:**
   ```bash
   python ai_vision/src/train.py --validate-only
   ```
4. **Install YOLO runtime and train 6-class model:**
   ```bash
   pip install -r ai_vision/requirements.txt
   python ai_vision/src/train.py --epochs 50 --imgsz 640 --weights yolov8n.pt --output-weights ai_vision/models/best.pt
   ```
5. **Evaluate Precision, Recall, mAP50, and mAP50-95:**
   ```bash
   python ai_vision/src/train.py --evaluate --output-weights ai_vision/models/best.pt
   ```
