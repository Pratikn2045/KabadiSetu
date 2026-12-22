# KabadiSetu Waste Dataset Attribution & Provenance

Original source records and license verification for datasets inspected and acquired for KabadiSetu AI Vision.

## 1. TACO — Trash Annotations in Context (Zenodo Record 3354286) — ACQUIRED
- **Title:** TACO: Trash Annotations in Context Dataset
- **Authors:** Pedro F. Proença, Pedro Simões
- **DOI / URL:** https://zenodo.org/records/3354286 (`TACO.zip`, `md5:5c674548402b142d5a27a1f7b6a653f3`)
- **Verified License:** Creative Commons Attribution 4.0 International (**CC BY 4.0**)
- **Composition:** 715 real-world outdoor/indoor waste photographs, 2,152 COCO annotations. Mapped to `plastic`, `paper`, `glass`, `metal`, `organic`, `ewaste` (unmappable `Cigarette`, `Unlabeled litter`, `Shoe`, `Rope & strings`, `Squeezable tube` excluded).
- **Citation:**
  ```bibtex
  @article{taco2020,
    title={TACO: Trash Annotations in Context for Litter Detection},
    author={Pedro F Proença and Pedro Simões},
    journal={arXiv preprint arXiv:2003.06975},
    year={2020}
  }
  ```

## 2. Garbage Object Detection / Garbage Classification 3 (`keremberke/garbage-object-detection`) — ACQUIRED
- **Source:** Roboflow Universe / Hugging Face (`https://huggingface.co/datasets/keremberke/garbage-object-detection`)
- **Upstream URL:** https://universe.roboflow.com/material-identification/garbage-classification-3/dataset/2
- **Author:** Material Identification (Roboflow Universe, 2022)
- **Verified License:** Creative Commons Attribution 4.0 International (**CC BY 4.0**)
- **Classes Covered:** `biodegradable` -> `organic`, `cardboard` -> `paper`, `paper` -> `paper`, `glass` -> `glass`, `metal` -> `metal`, `plastic` -> `plastic`.

## 3. GIZ Data Lab E-Waste Dataset (`GIZ/e-waste-dataset-yolo-labels`) — ACQUIRED
- **Source:** GIZ Data Lab / Hugging Face (`https://huggingface.co/datasets/GIZ/e-waste-dataset-yolo-labels`)
- **Curated By:** GIZ Data Lab (Scrapyards in Ghana, October 2025, annotated via LabelStudio)
- **Verified License:** Creative Commons Attribution 4.0 International (**CC BY 4.0**)
- **Classes Covered:** `ACs`, `Compressors`, `Computers`, `Fridges`, `Laptops`, `Microwave`, `TV` -> `ewaste` (`unsure` excluded cleanly).

## 4. Curated In-Situ Recyclable Waste Dataset (Southeastern Bangladesh) — ACQUIRED
- **Title:** A Curated Recyclable Waste Object Detection Dataset from Public Spaces in Southeastern Bangladesh
- **Author(s):** Shazzad Hossain Mazumder, Kazi Nazmul Hasan, Iftekhar Bin Mohiuddin
- **DOI / URL:** `10.5281/zenodo.22043339` — https://zenodo.org/records/22043339 (`bangladesh_recyclable_waste_dataset.zip`, `sha256:889d8d8fcae34a78777b24ed5ae15cce3e10a0aa122daa5839b6cfe9c532b43e`)
- **Verified License:** Creative Commons Attribution 4.0 International (**CC BY 4.0**)
- **Composition:** 2,842 high-resolution (640×640) real-world public-space images, 6,076 manual polygon annotations converted to tight axis-aligned YOLO bounding boxes with zero offline augmentation leakage. Classes mapped: `Paper` -> `paper`, `Plastic Bottle` / `Plastic bag` / `Plastic waste` -> `plastic`. Canonical `test` partition (284 images) reserved strictly for independent `holdout_real` evaluation.

## 5. Mendeley Data — Synthetic Outdoor Waste Image Dataset (Version 2) — INSPECTED ONLY (DOWNLOAD GATED)
- **Title:** A synthetic outdoor waste image dataset with YOLO-format annotations for object detection
- **Authors:** Tanvinur Rahman Siam, Kaushik Deb (Chittagong University of Engineering & Technology, 2026)
- **DOI / URL:** `10.17632/2x69gjbcz6.2` — https://data.mendeley.com/datasets/2x69gjbcz6/2
- **Verified License:** Creative Commons Attribution 4.0 International (**CC BY 4.0**)
- **Status:** Metadata and file manifest inspected via Mendeley public API, but direct file downloads (`/public-files/.../file_downloaded`) are gated by a Cloudflare Managed Challenge (`https://challenges.cloudflare.com/...`), so automated acquisition was halted per anti-bot policy.
