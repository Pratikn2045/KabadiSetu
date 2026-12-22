# KabadiSetu Phase 3F — GPU Training & Evaluation Guide (`v3`)

## 1. Environment & CUDA Compatibility

This local Windows PC currently runs **CPU-only PyTorch** (`torch 2.15.0+cpu`, `cuda: False`). Do **not** run 50-epoch `640×640` training on CPU.

Run Phase 3F `v3` training on an NVIDIA CUDA GPU machine (local RTX/GTX, Google Colab T4/L4/A100, or Kaggle GPU):

- **Recommended Python:** `3.10` – `3.12` (or `3.14` where PyTorch CUDA wheels are published)
- **CUDA-enabled PyTorch (CUDA 12.4 example):**
  ```bash
  pip install --upgrade torch torchvision --index-url https://download.pytorch.org/whl/cu124
  pip install -r ai_vision/requirements.txt
  ```
- **Verify GPU before training:**
  ```bash
  python -c "import torch; print('torch:', torch.__version__, 'cuda:', torch.cuda.is_available(), 'devices:', torch.cuda.device_count(), torch.cuda.get_device_name(0) if torch.cuda.is_available() else 'none')"
  ```

---

## 2. Dataset & Config

- **Dataset:** `ai_vision/dataset_v3/` (built reproducibly via `python -m ai_vision.src.build_dataset_v3`)
- **Base Pretrained Checkpoint:** `ai_vision/models/yolov8n_base.pt` (`6,549,796` bytes)
- **Training Config:** `ai_vision/configs/train_v3_gpu.yaml`

Validate the dataset before launching training:
```bash
python -m ai_vision.src.train --dataset ai_vision/dataset_v3 --validate-only
```

---

## 3. Reproducible `v3` GPU Training Command (`640×640`)

```bash
python -m ai_vision.src.train \
  --dataset ai_vision/dataset_v3 \
  --weights ai_vision/models/yolov8n_base.pt \
  --output-weights ai_vision/models/best.gpu_v3.pt \
  --epochs 50 \
  --imgsz 640 \
  --batch 16 \
  --patience 10 \
  --device 0 \
  --workers 4 \
  --close-mosaic 10 \
  --copy-paste 0.15 \
  --mixup 0.05 \
  --scale 0.5 \
  --run-name kabadisetu_waste_v3_640
```

> **Note:** For GPUs with <= 8 GB VRAM, reduce `--batch 8` if CUDA OOM occurs.

---

## 4. Independent Evaluation & Promotion Gate

Keep `ai_vision/models/best.pt` (`best.v1_baseline.pt`) active until `best.gpu_v3.pt` passes **both** holdout benchmarks at `imgsz=640`:

```bash
# 1. Six-class untouched test benchmark (180 images)
python -m ai_vision.src.train --dataset ai_vision/dataset_v3 --evaluate --split test --imgsz 640 --output-weights ai_vision/models/best.gpu_v3.pt --json

# 2. Real-world plastic/paper holdout benchmark (263 images)
python -m ai_vision.src.train --dataset ai_vision/dataset_v3 --evaluate --split holdout_real --imgsz 640 --output-weights ai_vision/models/best.gpu_v3.pt --json
```

**Promotion Criteria (vs `best.v1_baseline.pt`):**
- `test` (`180` images): Higher overall `mAP50` (must beat `0.2841`) and `mAP50-95` (must beat `0.1495`), higher `plastic` and `paper` `mAP50`, and no severe regression on `glass`, `metal`, `ewaste`, or `organic`.
- `holdout_real` (`263` images): Higher `plastic` `mAP50` (must beat `0.0258`) and `paper` `mAP50` (must beat `0.2112`), plus reduced `plastic -> ewaste` confusion.
- Only after both gates pass, copy `ai_vision/models/best.gpu_v3.pt` to `ai_vision/models/best.pt` (preserving `best.v1_baseline.pt`).
