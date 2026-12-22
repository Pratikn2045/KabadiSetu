# AI Computer Vision Module (YOLOv8 & OpenCV)

Computer vision inference and training pipeline for recyclable waste identification.  
**Module Owner:** Neel Marathe ([@NeelMarathe35](https://github.com/NeelMarathe35))  
**Branch:** `feature/waste-detection`

---

## 🎯 Target Detection Classes

1. `plastic` — PET bottles, HDPE jugs, bags, poly packaging
2. `paper` — Newspapers, office paper, cardboard boxes
3. `glass` — Clear and colored bottles, glassware
4. `metal` — Tin cans, aluminum cans, scrap iron, copper
5. `ewaste` — Printed circuit boards, discarded smartphones, cables, batteries
6. `organic` — Food remnants, vegetable peels, garden waste

---

## 📁 Directory Layout

```text
ai_vision/
├── dataset/         # References to annotated dataset (YOLO format)
│   ├── images/
│   └── labels/
├── models/          # Trained weights (best.pt, best.onnx)
├── src/             # Preprocessing, inference, and benchmarking scripts
│   └── __init__.py
├── requirements.txt # Ultralytics, OpenCV, PyTorch
└── README.md
```

---

## ⚙️ Dependencies

```bash
cd ai_vision
pip install -r requirements.txt
```

Recommended libraries:
- `ultralytics>=8.1.0` (YOLOv8)
- `opencv-python-headless>=4.9.0`
- `torch>=2.0.0`
- `numpy>=1.24.0`

## Dataset Collection, Annotation & Validation

1. Collect balanced recyclable scrap photos across lighting angles and backgrounds for all 6 classes defined in `ai_vision/dataset/data.yaml`:
   - `0: plastic`, `1: paper`, `2: glass`, `3: metal`, `4: ewaste`, `5: organic`
2. Annotate bounding boxes in **YOLO normalized format** (`<class_id> <x_center> <y_center> <width> <height>`) using Label Studio, CVAT, or Roboflow.
3. Organize splits inside `ai_vision/dataset/`:
   ```text
   ai_vision/dataset/
   ├── data.yaml
   ├── holdout_data.yaml
   ├── images/
   │   ├── train/
   │   ├── val/
   │   ├── test/         # untouched 180-image legacy benchmark
   │   └── holdout_real/ # independent real-world plastic/paper holdout (Zenodo 22043339)
   └── labels/
       ├── train/
       ├── val/
       ├── test/
       └── holdout_real/
   ```
4. Check compute hardware before training:
   ```bash
   python -c "import torch; print('cuda:', torch.cuda.is_available(), 'devices:', torch.cuda.device_count())"
   ```
   - **GPU Recommended (`cuda: True`):** A balanced multi-source `train` set (~5,000+ images across `TACO`, `Garbage Classification 3`, `GIZ E-Waste`, and `Zenodo 22043339`) at `640×640` for `50` epochs is intended for NVIDIA CUDA GPUs (local RTX/GTX, Google Colab T4/L4/A100, or Kaggle GPU). Avoid running 50-epoch `640×640` training on CPU-only laptops.
5. Validate, train on GPU, and evaluate reproducibly against **both** independent holdouts:
   ```bash
   python -m ai_vision.src.train --validate-only

   # Reproducible 640x640 GPU training (50 epochs, early stopping, small-object copy-paste & mosaic close)
   python -m ai_vision.src.train --weights ai_vision/models/yolov8n_base.pt --output-weights ai_vision/models/best.gpu_v3.pt --epochs 50 --imgsz 640 --batch 16 --patience 10 --device 0 --close-mosaic 10 --copy-paste 0.15 --mixup 0.05 --scale 0.5 --run-name kabadisetu_waste_v3_640

   # Evaluate on BOTH untouched test sets (compare against ai_vision/models/best.v1_baseline.pt)
   python -m ai_vision.src.train --evaluate --split test --imgsz 640 --output-weights ai_vision/models/best.gpu_v3.pt --json
   python -m ai_vision.src.train --evaluate --split holdout_real --imgsz 640 --output-weights ai_vision/models/best.gpu_v3.pt --json
   ```
6. **Safe Deployment Rule:** Only promote `best.gpu_v3.pt` to `ai_vision/models/best.pt` (backing up `best.v1_baseline.pt`) if it demonstrates measurable `plastic` and overall gains on **both** `test` and `holdout_real` without regressing `paper`, `glass`, `metal`, `ewaste`, or `organic`.
7. See [sources/ATTRIBUTION.md](sources/ATTRIBUTION.md) and [WASTE_DATASET_GUIDE.md](../docs/WASTE_DATASET_GUIDE.md) for dataset provenance, `CC BY 4.0` licenses, and annotation details.
8. Trained weights at `ai_vision/models/best.pt` power `POST /api/v1/vision/detect`. Without trained `.pt` weights and `ai_vision/requirements.txt`, the endpoint refuses to fabricate detections and returns HTTP `503 model_not_configured`.