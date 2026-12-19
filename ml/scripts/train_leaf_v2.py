"""Add Indian field crops (rice, groundnut, chilli) to the AgriSmart leaf model.

Reuses the cached MobileNetV2 features of the 38 PlantVillage classes (train_leaf.py) and
adds features for the new field photos, then trains one classifier head over all classes,
exports TensorFlow Lite (float16) and checks it the way the app uses it: the farmer picks
the crop, and only that crop's classes are compared.

Usage: python train_leaf_v2.py extract <field_img_root> <pv_work_dir> <work_dir>
       python train_leaf_v2.py augment <field_img_root> <pv_work_dir> <work_dir>   (optional, more train copies)
       python train_leaf_v2.py train   <field_img_root> <pv_work_dir> <work_dir>
"""
import json
import os
import random
import sys
import time

import numpy as np
import tensorflow as tf
from tensorflow import keras

STAGE, FIELD_ROOT, PV_WORK, WORK = sys.argv[1:5]
os.makedirs(WORK, exist_ok=True)
SIZE = 224
WEIGHTS = os.path.expanduser("~/.keras/models/mobilenet_v2_weights_tf_dim_ordering_tf_kernels_1.0_224_no_top.h5")
tf.config.threading.set_intra_op_parallelism_threads(2)


def pretty(c):
    crop, _, dis = c.partition("___")
    crop = crop.replace("_", " ").replace(",", "").replace("(including sour)", "").strip()
    return f"{crop}: {dis.replace('_', ' ').strip()}"


def crop_of(label):
    return label.split(":")[0]


def field_splits(offset):
    classes = sorted(d for d in os.listdir(FIELD_ROOT) if os.path.isdir(os.path.join(FIELD_ROOT, d)))
    rng = random.Random(7)
    split = {"train": [], "val": [], "test": []}
    for ci, c in enumerate(classes):
        files = sorted(os.listdir(os.path.join(FIELD_ROOT, c)))
        rng.shuffle(files)
        n = len(files)
        a, b = int(n * 0.70), int(n * 0.85)
        for name, part in (("train", files[:a]), ("val", files[a:b]), ("test", files[b:])):
            split[name] += [(os.path.join(FIELD_ROOT, c, f), offset + ci) for f in part]
    return classes, split


def load(path):
    img = tf.io.decode_jpeg(tf.io.read_file(path), channels=3)
    return tf.cast(tf.image.resize(img, (SIZE, SIZE)), tf.float32)


def backbone():
    inp = keras.Input((SIZE, SIZE, 3))
    x = keras.layers.Rescaling(1 / 127.5, offset=-1)(inp)
    base = keras.applications.MobileNetV2(input_shape=(SIZE, SIZE, 3), include_top=False, weights=WEIGHTS, pooling="avg")
    base.trainable = False
    return keras.Model(inp, base(x, training=False))


def extract():
    pv = json.load(open(f"{PV_WORK}/splits.json"))
    classes, split = field_splits(len(pv["classes"]))
    json.dump({"classes": classes, "split": split}, open(f"{WORK}/field_splits.json", "w"))
    feat_model = backbone()
    for name, items in split.items():
        paths = [p for p, _ in items]
        labels = np.array([c for _, c in items])
        ds = tf.data.Dataset.from_tensor_slices(paths).map(load, num_parallel_calls=2).batch(32).prefetch(2)
        feats, flips, t0 = [], [], time.time()
        for i, batch in enumerate(ds):
            feats.append(feat_model(batch, training=False).numpy())
            if name == "train":  # a mirrored leaf is still the same disease
                flips.append(feat_model(tf.image.flip_left_right(batch), training=False).numpy())
            if i % 20 == 0:
                print(f"{name}: {i * 32}/{len(paths)} images, {time.time() - t0:.0f}s", flush=True)
        X = np.concatenate(feats)
        if name == "train":
            X = np.concatenate([X, np.concatenate(flips)])
            labels = np.concatenate([labels, labels])
        np.savez_compressed(f"{WORK}/feat_{name}.npz", X=X, y=labels)
        print(f"{name} done: {X.shape}", flush=True)


def augment(passes=3):
    """Extra train copies of the field photos: zoomed in, turned, brighter or darker.
    Field photos vary far more than PlantVillage's lab shots, so the head needs to see that."""
    field = json.load(open(f"{WORK}/field_splits.json"))
    items = field["split"]["train"]
    paths = [p for p, _ in items]
    labels = np.array([c for _, c in items])
    feat_model = backbone()
    rng = tf.random.Generator.from_seed(11)

    def jitter(img):
        crop = rng.uniform([], 0.7, 1.0)
        size = tf.cast(SIZE * crop, tf.int32)
        img = tf.image.stateless_random_crop(img, [size, size, 3], seed=rng.make_seeds(2)[0])
        img = tf.image.resize(img, (SIZE, SIZE))
        img = tf.image.rot90(img, k=rng.uniform([], 0, 4, dtype=tf.int32))
        img = tf.image.stateless_random_flip_up_down(img, seed=rng.make_seeds(2)[0])
        img = tf.image.stateless_random_brightness(img, 30.0, seed=rng.make_seeds(2)[0])
        img = tf.image.stateless_random_contrast(img, 0.8, 1.2, seed=rng.make_seeds(2)[0])
        return tf.clip_by_value(img, 0, 255)

    out, ys = [], []
    for k in range(passes):
        t0 = time.time()
        ds = tf.data.Dataset.from_tensor_slices(paths).map(load).batch(32)
        for batch in ds:
            out.append(feat_model(tf.map_fn(jitter, batch), training=False).numpy())
        ys.append(labels)
        print(f"augment pass {k + 1}/{passes}: {time.time() - t0:.0f}s", flush=True)
    np.savez_compressed(f"{WORK}/feat_aug.npz", X=np.concatenate(out), y=np.concatenate(ys))


def within_crop(p, y, labels):
    """Accuracy when only the true crop's classes compete, as in the app."""
    crops = np.array([crop_of(l) for l in labels])
    ok = []
    for i in range(len(y)):
        mask = crops == crops[y[i]]
        ok.append(int(np.argmax(np.where(mask, p[i], -1)) == y[i]))
    return np.array(ok)


def train():
    pv = json.load(open(f"{PV_WORK}/splits.json"))
    field = json.load(open(f"{WORK}/field_splits.json"))
    classes = pv["classes"] + field["classes"]
    labels = [pretty(c) for c in classes]
    n = len(classes)
    data = {}
    for k in ("train", "val", "test"):
        a, b = np.load(f"{PV_WORK}/feat_{k}.npz"), np.load(f"{WORK}/feat_{k}.npz")
        data[k] = (np.concatenate([a["X"], b["X"]]), np.concatenate([a["y"], b["y"]]))
    if os.path.exists(f"{WORK}/feat_aug.npz"):
        g = np.load(f"{WORK}/feat_aug.npz")
        data["train"] = (np.concatenate([data["train"][0], g["X"]]), np.concatenate([data["train"][1], g["y"]]))

    # Small classes (chilli, rice) would otherwise be drowned by PlantVillage's thousands.
    counts = np.bincount(data["train"][1], minlength=n)
    weight = {c: float(min(4.0, counts.mean() / counts[c])) for c in range(n)}

    keras.utils.set_random_seed(7)
    head = keras.Sequential([
        keras.Input((1280,)), keras.layers.Dropout(0.3),
        keras.layers.Dense(512, activation="relu"), keras.layers.Dropout(0.4),
        keras.layers.Dense(n, activation="softmax"),
    ])
    head.compile(optimizer=keras.optimizers.Adam(1e-3), loss="sparse_categorical_crossentropy", metrics=["accuracy"])
    head.fit(*data["train"], validation_data=data["val"], epochs=80, batch_size=64, verbose=2, class_weight=weight,
             callbacks=[keras.callbacks.EarlyStopping(patience=8, restore_best_weights=True)])

    X, y = data["test"]
    p = head.predict(X, verbose=0)
    ok = within_crop(p, y, labels)
    crops = sorted({crop_of(l) for l in labels})
    per_crop = {}
    for c in crops:
        idx = np.array([crop_of(labels[t]) == c for t in y])
        per_crop[c] = {"test_images": int(idx.sum()), "accuracy": round(float(ok[idx].mean()), 4)}
    new_crops = sorted({crop_of(pretty(c)) for c in field["classes"]})
    new_idx = np.array([crop_of(labels[t]) in new_crops for t in y])
    recall = {}
    confusions = {}
    for t in sorted(set(y[new_idx])):
        rows = np.where(y == t)[0]
        crop_mask = np.array([crop_of(l) == crop_of(labels[t]) for l in labels])
        guess = np.argmax(np.where(crop_mask, p[rows], -1), axis=1)
        recall[labels[t]] = round(float((guess == t).mean()), 3)
        for g in guess[guess != t]:
            confusions[(labels[t], labels[g])] = confusions.get((labels[t], labels[g]), 0) + 1

    # Full model: raw RGB 0-255 in, class probabilities out.
    feat_model = backbone()
    full = keras.Model(feat_model.input, head(feat_model.output))
    full.export(f"{WORK}/saved_model")
    conv = tf.lite.TFLiteConverter.from_saved_model(f"{WORK}/saved_model")
    conv.optimizations = [tf.lite.Optimize.DEFAULT]
    conv.target_spec.supported_types = [tf.float16]
    tfl = conv.convert()
    open(f"{WORK}/leaf_model.tflite", "wb").write(tfl)

    # Check the TFLite file itself on every new-crop test photo and 400 PlantVillage ones.
    interp = tf.lite.Interpreter(model_content=tfl)
    interp.allocate_tensors()
    i_in, i_out = interp.get_input_details()[0]["index"], interp.get_output_details()[0]["index"]
    tests = field["split"]["test"] + random.Random(1).sample(pv["split"]["test"], 400)
    tfl_ok = {"new": [], "plantvillage": []}
    crop_names = np.array([crop_of(l) for l in labels])
    for path, c in tests:
        interp.set_tensor(i_in, load(path).numpy()[None])
        interp.invoke()
        out = interp.get_tensor(i_out)[0]
        guess = int(np.argmax(np.where(crop_names == crop_of(labels[c]), out, -1)))
        tfl_ok["new" if crop_of(labels[c]) in new_crops else "plantvillage"].append(int(guess == c))

    open(f"{WORK}/labels.txt", "w").write("\n".join(labels) + "\n")
    metrics = {
        "classes": n, "new_crops": new_crops,
        "train_images": {"plantvillage": int(np.load(f"{PV_WORK}/feat_train.npz")["y"].size // 2),
                         "new_crops": int(np.load(f"{WORK}/feat_train.npz")["y"].size // 2)},
        "test_images": int(len(y)),
        "test_accuracy_within_crop": round(float(ok.mean()), 4),
        "test_accuracy_new_crops": round(float(ok[new_idx].mean()), 4),
        "per_crop": per_crop,
        "tflite_accuracy_new_crops": round(float(np.mean(tfl_ok["new"])), 4),
        "tflite_accuracy_plantvillage_sample": round(float(np.mean(tfl_ok["plantvillage"])), 4),
        "tflite_size_mb": round(len(tfl) / 1e6, 2),
        "new_crop_recall": recall,
        "top_confusions": [[a, b, k] for (a, b), k in sorted(confusions.items(), key=lambda kv: -kv[1])[:8]],
        "sources": {
            "Rice": "Project-AgML/rice_leaf_disease_classification_bd (CC BY 4.0)",
            "Groundnut": "Project-AgML/groundnut_leaf_disease_classification_2 (Aishwarya & Reddy 2023, Koppal, Karnataka)",
            "Chilli": "Project-AgML/COLD_chili_leaf_disease_classification raw (CC BY 4.0)",
            "PlantVillage": "spMohanty/PlantVillage-Dataset subset (CC BY-SA 3.0)",
        },
    }
    json.dump(metrics, open(f"{WORK}/metrics.json", "w"), indent=2)
    print(json.dumps(metrics, indent=2))


{"extract": extract, "augment": augment, "train": train}[STAGE]()
