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