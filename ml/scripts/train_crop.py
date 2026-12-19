"""Train the AgriSmart crop recommendation model.

Data: Kaggle Crop Recommendation dataset (2,200 rows, 22 crops).
Outputs (in models/crop/):
  crop_model.js      - pure-JS scoring function for a Supabase Edge Function (m2cgen)
  crop_model.dart    - pure-Dart scoring function for offline use in the Flutter app
  labels.json        - class index -> crop name
  crop_rf.joblib     - the scikit-learn model
  metrics.json       - accuracy figures used in the report
"""
import json, os, sys
import numpy as np, pandas as pd, joblib, m2cgen as m2c
from sklearn.ensemble import RandomForestClassifier
from sklearn.model_selection import train_test_split, cross_val_score, StratifiedKFold
from sklearn.metrics import accuracy_score, classification_report, confusion_matrix

DATA = sys.argv[1] if len(sys.argv) > 1 else "data/crop_recommendation.csv"
OUT = "models/crop"
os.makedirs(OUT, exist_ok=True)

df = pd.read_csv(DATA)
FEATURES = ["N", "P", "K", "temperature", "humidity", "ph", "rainfall"]
labels = sorted(df["label"].unique())
y = df["label"].map({c: i for i, c in enumerate(labels)}).values
X = df[FEATURES].values

X_tr, X_te, y_tr, y_te = train_test_split(X, y, test_size=0.2, stratify=y, random_state=42)

# Small forest so the exported JS/Dart stays a reasonable size.
model = RandomForestClassifier(n_estimators=40, max_depth=10, min_samples_leaf=2, random_state=42, n_jobs=-1)
model.fit(X_tr, y_tr)
pred = model.predict(X_te)
acc = accuracy_score(y_te, pred)
cv = cross_val_score(model, X, y, cv=StratifiedKFold(5, shuffle=True, random_state=42))

# Without soil data (farmer has no Soil Health Card): weather + pH only.
NO_SOIL = ["temperature", "humidity", "ph", "rainfall"]
idx = [FEATURES.index(f) for f in NO_SOIL]
m2 = RandomForestClassifier(n_estimators=40, max_depth=10, min_samples_leaf=2, random_state=42, n_jobs=-1)
m2.fit(X_tr[:, idx], y_tr)
acc_no_soil = accuracy_score(y_te, m2.predict(X_te[:, idx]))

# Top-3 accuracy and average confidence of the top class on the test set.
proba = model.predict_proba(X_te)
top3 = np.mean([y_te[i] in np.argsort(proba[i])[-3:] for i in range(len(y_te))])
conf = float(np.mean(proba.max(axis=1)))

cm = confusion_matrix(y_te, pred)
confusions = [(labels[i], labels[j], int(cm[i, j])) for i in range(len(labels)) for j in range(len(labels)) if i != j and cm[i, j] > 0]

metrics = {
    "rows": int(len(df)), "classes": len(labels), "test_rows": int(len(y_te)),
    "test_accuracy": round(float(acc), 4),
    "cv5_mean": round(float(cv.mean()), 4), "cv5_std": round(float(cv.std()), 4),
    "top3_accuracy": round(float(top3), 4),
    "mean_top_class_probability": round(conf, 4),
    "test_accuracy_without_NPK": round(float(acc_no_soil), 4),
    "feature_importance": {f: round(float(v), 4) for f, v in sorted(zip(FEATURES, model.feature_importances_), key=lambda t: -t[1])},
    "confusions_in_test": confusions,
}
json.dump(metrics, open(f"{OUT}/metrics.json", "w"), indent=2)
json.dump(labels, open(f"{OUT}/labels.json", "w"), indent=2)
json.dump(FEATURES, open(f"{OUT}/features.json", "w"))
joblib.dump(model, f"{OUT}/crop_rf.joblib")

# Retrain on all rows for the shipped model, then export.
final = RandomForestClassifier(n_estimators=40, max_depth=10, min_samples_leaf=2, random_state=42, n_jobs=-1).fit(X, y)
open(f"{OUT}/crop_model.js", "w").write(m2c.export_to_javascript(final) + "\nexport { score };\n")
open(f"{OUT}/crop_model.dart", "w").write(m2c.export_to_dart(final))

print(json.dumps({k: v for k, v in metrics.items() if k != "confusions_in_test"}, indent=2))
print("confusions:", confusions)
print(classification_report(y_te, pred, target_names=labels, digits=3))
