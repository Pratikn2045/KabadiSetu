# Kabadi AI & Generative AI Module

Context-aware conversational recycling advisor, scrap valuation algorithm, and multilingual guidance.  
**Module Owner:** Sangram Mane ([@sangramm229](https://github.com/sangramm229))  
**Branch:** `feature/kabadi-ai`

---

## 🎯 Core Capabilities

1. **Scrap Valuation Engine**:
   - Computes fair market value based on classified waste material, estimated weight, and regional scrap price index.
   - Equation:
     $$\text{Estimated Payout (₹)} = \text{Estimated Weight (kg)} \times \text{Regional Rate (₹/kg)}$$
2. **Generative Recycling Guidance**:
   - Provides plain-language handling recommendations (rinsing plastics, segregating cardboard, safely handling e-waste and glass).
3. **Multilingual Interaction**:
   - System prompt architecture supporting English, Hindi (हिंदी), and Marathi (मराठी).
4. **Structured JSON Output**:
   - Predictable schema designed for seamless parsing by the FastAPI backend and Flutter client.

---

## 📁 Directory Layout

```text
kabadi_ai/
├── prompts/         # System prompts, guardrails, and few-shot examples
├── src/             # LLM chain integration and pricing logic
│   └── __init__.py
├── requirements.txt # OpenAI SDK, Pydantic, python-dotenv
└── README.md
```

---

## ⚙️ Dependencies

```bash
cd kabadi_ai
pip install -r requirements.txt
```

Recommended libraries:
- `openai>=1.14.0`
- `pydantic>=2.6.0`
- `python-dotenv>=1.0.1`

## LLM Provider Setup
Set `KABADI_AI_PROVIDER=auto|openai|gemini` alongside server-side `OPENAI_API_KEY` or `GEMINI_API_KEY`. Without credentials, Kabadi AI serves grounded English, Hindi, and Marathi document retrieval (`mode: "retrieval_only"`).

