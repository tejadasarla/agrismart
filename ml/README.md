# ML models

## Crop recommendation (`crop/`)
- Random Forest, Kaggle Crop Recommendation dataset (2,200 rows, 22 crops).
- Inputs: N, P, K, temperature, humidity, pH, rainfall.
- Test accuracy 99.1%, 5-fold CV 99.6% (see `crop/metrics.json`).
- `scripts/train_crop.py` trains it and exports `crop_model.js`, which the
  `advise` edge function uses (`supabase/functions/_shared/crop_model.js`).

## Leaf disease (`leaf/`)
- MobileNetV2 (ImageNet weights). Blocks 1-15 frozen; block 16, the final 1x1 conv and a new
  classifier were fine-tuned on CPU (`scripts/finetune_leaf.py`). Float16 TFLite, 4.7 MB.
- 54 classes, 6 crops the farmer can pick offline:
  - PlantVillage (lab photos, CC BY-SA 3.0): maize, tomato, potato (+ 11 other crops' classes).
  - Indian/South Asian field photos from Hugging Face:
    rice, 6 classes (Project-AgML/rice_leaf_disease_classification_bd, CC BY 4.0);
    groundnut, 5 classes (Project-AgML/groundnut_leaf_disease_classification_2, Koppal, Karnataka);
    chilli, 5 classes (Project-AgML/COLD_chili_leaf_disease_classification raw photos, CC BY 4.0).
- Input: 224x224 RGB, raw 0-255 floats (rescaling is inside the model). The app centre-crops the
  photo to a square first, and the field photos were prepared the same way (`scripts/prep_field_crops.py`).
- Scoring is "within crop", as in the app: the farmer picks the crop and only its classes compete.
- Test results (held-out 15% of every class, see `leaf/metrics.json`):
  - PlantVillage crops 97.4% (maize 96.1%, tomato 92.7%, potato 99.1%).
  - Field crops 80.7% (rice 73.1%, groundnut 81.6%, chilli 86.7%); TFLite file 80.5%.
  - On field crops the model is at least 80% sure for 74% of photos, and right 89.6% of the time then.
    Below 80% the app marks the result "needs expert" and relies on the Gemini check.
  - Most common mistake: groundnut early leaf spot vs healthy (small spots on a 224 px photo).
- Field photos are far harder than PlantVillage's: a frozen network alone got 76% on them
  (`train_leaf_v2.py`), fine-tuning the last block raised that to 80.7%. Fine-tuning more blocks
  on a GPU (e.g. the Kaggle notebook) should raise it further.
- The previous 38-class PlantVillage-only model's numbers are in `leaf/metrics_v1_plantvillage.json`.
- The app copy lives in `app/assets/models/`.

## Yield (`data/telangana_apy_2016_2022.csv`)
- District yields from the Directorate of Economics & Statistics (DES), Govt of India, Area,
  Production & Yield report: Telangana, 32 districts, 14 crops, Kharif and Rabi, 2016-17 to 2022-23.
- `scripts/make_yield_sql.py` converts it to quintals per acre (paddy, seed cotton) and writes the
  `district_yields` migration. The yield estimate starts from the district's last 5 years.

## Retraining
```
pip install scikit-learn pandas m2cgen joblib tensorflow pyarrow pillow
python scripts/train_crop.py data/crop_recommendation.csv
python scripts/download_pv.py            # PlantVillage subset
python scripts/train_leaf.py extract <img_root> <work_dir>      # PlantVillage features
python scripts/train_leaf.py train   <img_root> <work_dir>
# field crops: the 4 Hugging Face parquet files in one folder
python -I scripts/prep_field_crops.py <parquet_dir> data/fieldimg
python scripts/train_leaf_v2.py extract data/fieldimg work_leaf work_field   # splits + frozen baseline
python scripts/finetune_leaf.py extract work_leaf work_field work_ft         # ~13 min on 2 CPU cores
python scripts/finetune_leaf.py train   work_leaf work_field work_ft         # ~12 min, writes the TFLite
python scripts/make_yield_sql.py
```
`scripts/make_notebook.py` builds a Kaggle notebook version for training on a free GPU.
