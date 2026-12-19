"""Write the Kaggle GPU notebook for training the full leaf-disease model (PlantVillage + rice + groundnut)."""
import json, sys

cells = []
md = lambda s: cells.append({"cell_type": "markdown", "metadata": {}, "source": s})
code = lambda s: cells.append({"cell_type": "code", "metadata": {}, "execution_count": None, "outputs": [], "source": s})

md("""# AgriSmart AI — leaf disease model (Kaggle GPU)

Trains MobileNetV2 on **PlantVillage + rice + groundnut** leaves and exports `leaf_model.tflite` + `labels.txt` for the Flutter app.

**Before running:** Settings → Accelerator → **GPU**. Then *Add Data* for each dataset and set the three paths below.
Each dataset must be one folder per class (e.g. `Brown spot/`, `Healthy/`). Datasets on Mendeley or Hugging Face can be uploaded to Kaggle as private datasets.
""")
code("""import os, random, json, numpy as np, tensorflow as tf
from tensorflow import keras

PLANTVILLAGE_DIR = "/kaggle/input/plantvillage/color"   # 38 class folders
RICE_DIR         = "/kaggle/input/rice-leaf/train"       # e.g. Bacterial blight, Blast, Brown spot, Tungro, Healthy
GROUNDNUT_DIR    = "/kaggle/input/groundnut-leaf"        # e.g. early_leaf_spot, late leaf spot, rust, healthy leaf
FIELD_PHOTOS_DIR = "/kaggle/input/agrismart-field-photos"  # optional: your own photos, same class names; final test only
SIZE, BATCH, SEED = 224, 64, 7
print(tf.__version__, tf.config.list_physical_devices("GPU"))""")
md("## 1. Collect images from all datasets into one class list")
code("""def collect(root, prefix):
    items = []
    if not os.path.isdir(root):
        print("skip (not found):", root); return items
    for c in sorted(os.listdir(root)):
        d = os.path.join(root, c)
        if os.path.isdir(d):
            name = c if prefix is None else f"{prefix}: {c.replace('_', ' ').strip().capitalize()}"
            items += [(os.path.join(d, f), name) for f in os.listdir(d) if f.lower().endswith((".jpg", ".jpeg", ".png"))]
    return items

def pretty_pv(c):
    crop, _, dis = c.partition("___")
    return f"{crop.replace('_', ' ').replace(',', '').strip()}: {dis.replace('_', ' ').strip()}"

items = [(p, pretty_pv(c)) for p, c in collect(PLANTVILLAGE_DIR, None)]
items += collect(RICE_DIR, "Rice") + collect(GROUNDNUT_DIR, "Groundnut")
classes = sorted({c for _, c in items}); idx = {c: i for i, c in enumerate(classes)}
print(len(items), "images,", len(classes), "classes")""")
md("## 2. Split 70 / 15 / 15 per class")
code("""rng = random.Random(SEED); by = {}
for p, c in items: by.setdefault(c, []).append(p)
split = {"train": [], "val": [], "test": []}
for c, ps in by.items():
    rng.shuffle(ps); n = len(ps); a, b = int(n * .7), int(n * .85)
    split["train"] += [(p, idx[c]) for p in ps[:a]]; split["val"] += [(p, idx[c]) for p in ps[a:b]]; split["test"] += [(p, idx[c]) for p in ps[b:]]

def load(path, label):
    img = tf.io.decode_image(tf.io.read_file(path), channels=3, expand_animations=False)
    return tf.image.resize(img, (SIZE, SIZE)), label

aug = keras.Sequential([keras.layers.RandomFlip("horizontal_and_vertical"), keras.layers.RandomRotation(0.15),
                        keras.layers.RandomZoom(0.15), keras.layers.RandomBrightness(0.2), keras.layers.RandomContrast(0.2)])

def ds(name, training):
    ps, ls = zip(*split[name])
    d = tf.data.Dataset.from_tensor_slices((list(ps), list(ls)))
    if training: d = d.shuffle(len(ps), seed=SEED)
    d = d.map(load, num_parallel_calls=tf.data.AUTOTUNE).batch(BATCH)
    if training: d = d.map(lambda x, y: (aug(x, training=True), y), num_parallel_calls=tf.data.AUTOTUNE)
    return d.prefetch(tf.data.AUTOTUNE)

train_ds, val_ds, test_ds = ds("train", True), ds("val", False), ds("test", False)""")
md("## 3. Model: MobileNetV2, head first, then fine-tune the top layers")
code("""inp = keras.Input((SIZE, SIZE, 3))                       # raw RGB 0-255 from the phone
x = keras.layers.Rescaling(1 / 127.5, offset=-1)(inp)
base = keras.applications.MobileNetV2(input_shape=(SIZE, SIZE, 3), include_top=False, weights="imagenet", pooling="avg")
base.trainable = False
x = base(x, training=False)
x = keras.layers.Dropout(0.3)(x)
out = keras.layers.Dense(len(classes), activation="softmax")(x)
model = keras.Model(inp, out)
model.compile(optimizer=keras.optimizers.Adam(1e-3), loss="sparse_categorical_crossentropy", metrics=["accuracy"])
model.fit(train_ds, validation_data=val_ds, epochs=6)

base.trainable = True
for layer in base.layers[:-40]: layer.trainable = False
model.compile(optimizer=keras.optimizers.Adam(1e-5), loss="sparse_categorical_crossentropy", metrics=["accuracy"])
model.fit(train_ds, validation_data=val_ds, epochs=12,
          callbacks=[keras.callbacks.EarlyStopping(patience=3, restore_best_weights=True)])""")
md("## 4. Evaluate: held-out test set, then your own field photos (the number to report)")
code("""loss, acc = model.evaluate(test_ds); print("test top-1:", round(acc, 4))
field = [(p, idx[c]) for p, c in collect(FIELD_PHOTOS_DIR, None) if c in idx]
if field:
    fps, fls = zip(*field)
    fd = tf.data.Dataset.from_tensor_slices((list(fps), list(fls))).map(load).batch(BATCH)
    print("FIELD PHOTOS top-1:", round(model.evaluate(fd)[1], 4), "on", len(field), "images")
else:
    print("No field photos yet: lab-image accuracy overstates real-world accuracy.")""")
md("## 5. Export for the Flutter app")
code("""model.export("saved_model")
conv = tf.lite.TFLiteConverter.from_saved_model("saved_model")
conv.optimizations = [tf.lite.Optimize.DEFAULT]; conv.target_spec.supported_types = [tf.float16]
open("leaf_model.tflite", "wb").write(conv.convert())
open("labels.txt", "w").write("\\n".join(classes) + "\\n")
print("saved leaf_model.tflite", os.path.getsize("leaf_model.tflite") / 1e6, "MB — download from the Output panel")""")

nb = {"cells": cells, "metadata": {"kernelspec": {"display_name": "Python 3", "language": "python", "name": "python3"}},
      "nbformat": 4, "nbformat_minor": 5}
json.dump(nb, open(sys.argv[1], "w"), indent=1)
print("wrote", sys.argv[1])
