"""Fine-tune the last MobileNetV2 block for the AgriSmart leaf model (CPU friendly).

The first 15 blocks stay as ImageNet trained them. Their output (7x7x160) is computed once
per photo and cached; then block 16, the final 1x1 conv and the classifier are trained on
the cache. Field photos (rice, groundnut, chilli) need this: a frozen network alone got
about 76% on them, as against 95% on PlantVillage's lab photos.

Usage: python finetune_leaf.py extract <pv_work_dir> <field_work_dir> <work_dir>
       python finetune_leaf.py train   <pv_work_dir> <field_work_dir> <work_dir>
"""
import json
import os
import random
import sys
import time

import numpy as np
import tensorflow as tf
from tensorflow import keras

STAGE, PV_WORK, FIELD_WORK, WORK = sys.argv[1:5]
os.makedirs(WORK, exist_ok=True)
SIZE = 224
CUT = "block_15_add"
WEIGHTS = os.path.expanduser("~/.keras/models/mobilenet_v2_weights_tf_dim_ordering_tf_kernels_1.0_224_no_top.h5")
tf.config.threading.set_intra_op_parallelism_threads(2)


def pretty(c):
    crop, _, dis = c.partition("___")
    crop = crop.replace("_", " ").replace(",", "").replace("(including sour)", "").strip()
    return f"{crop}: {dis.replace('_', ' ').strip()}"


def crop_of(label):
    return label.split(":")[0]


def load(path):
    img = tf.io.decode_jpeg(tf.io.read_file(path), channels=3)
    return tf.cast(tf.image.resize(img, (SIZE, SIZE)), tf.float32)


def base_model():
    return keras.applications.MobileNetV2(input_shape=(SIZE, SIZE, 3), include_top=False, weights=WEIGHTS, pooling="avg")


def front(base):
    """Raw RGB 0-255 -> output of block 15 (frozen)."""
    inp = keras.Input((SIZE, SIZE, 3))
    x = keras.layers.Rescaling(1 / 127.5, offset=-1)(inp)
    stem = keras.Model(base.input, base.get_layer(CUT).output)
    return keras.Model(inp, stem(x, training=False))


def tail(base):
    """Block 16 + final conv + pooling, trainable; batch norm stays in inference mode."""
    layers = [l for l in base.layers[[l.name for l in base.layers].index(CUT) + 1:]]
    inp = keras.Input(base.get_layer(CUT).output.shape[1:])
    x = inp
    for l in layers:
        if isinstance(l, keras.layers.BatchNormalization):
            l.trainable = False
        x = l(x)
    return keras.Model(inp, x, name="tail")


def splits():
    pv = json.load(open(f"{PV_WORK}/splits.json"))
    field = json.load(open(f"{FIELD_WORK}/field_splits.json"))
    classes = pv["classes"] + field["classes"]
    new = {c for _, c in field["split"]["train"]}
    return classes, pv["split"], field["split"], new


def jitter_fn(seed):
    rng = tf.random.Generator.from_seed(seed)

    def jitter(img):
        size = tf.cast(SIZE * rng.uniform([], 0.7, 1.0), tf.int32)
        img = tf.image.stateless_random_crop(img, [size, size, 3], seed=rng.make_seeds(2)[0])
        img = tf.image.resize(img, (SIZE, SIZE))
        img = tf.image.rot90(img, k=rng.uniform([], 0, 4, dtype=tf.int32))
        img = tf.image.stateless_random_brightness(img, 30.0, seed=rng.make_seeds(2)[0])
        img = tf.image.stateless_random_contrast(img, 0.8, 1.2, seed=rng.make_seeds(2)[0])
        return tf.clip_by_value(img, 0, 255)
    return jitter


def run(model, paths, transform=None):
    ds = tf.data.Dataset.from_tensor_slices(paths).map(load, num_parallel_calls=2).batch(32).prefetch(2)
    out = []
    for batch in ds:
        if transform is not None:
            batch = transform(batch)
        out.append(model(batch, training=False).numpy().astype(np.float16))
    return np.concatenate(out)


def extract():
    classes, pv, field, _ = splits()
    f = front(base_model())
    plan = {
        # name: list of (items, transform)
        "train": [(pv["train"], None), (pv["train"], tf.image.flip_left_right),
                  (field["train"], None), (field["train"], tf.image.flip_left_right),
                  (field["train"], lambda b: tf.map_fn(jitter_fn(21), b)),
                  (field["train"], lambda b: tf.map_fn(jitter_fn(22), b))],
        "val": [(pv["val"], None), (field["val"], None)],
        "test": [(pv["test"], None), (field["test"], None)],
    }
    for name, parts in plan.items():
        Xs, ys = [], []
        for items, transform in parts:
            t0 = time.time()
            Xs.append(run(f, [p for p, _ in items], transform))
            ys.append(np.array([c for _, c in items]))
            print(f"{name}: {len(items)} photos in {time.time() - t0:.0f}s", flush=True)
        np.save(f"{WORK}/mid_{name}_X.npy", np.concatenate(Xs))
        np.save(f"{WORK}/mid_{name}_y.npy", np.concatenate(ys))
    json.dump({"classes": classes}, open(f"{WORK}/classes.json", "w"))
    print("extract done", flush=True)


def dataset(name, shuffle=False):
    X = np.load(f"{WORK}/mid_{name}_X.npy")
    y = np.load(f"{WORK}/mid_{name}_y.npy")
    ds = tf.data.Dataset.from_tensor_slices((X, y))
    if shuffle:
        ds = ds.shuffle(len(y), seed=7, reshuffle_each_iteration=True)
    return ds.map(lambda a, b: (tf.cast(a, tf.float32), b)).batch(64).prefetch(2), y


def within_crop_guess(p, labels, true):
    crops = np.array([crop_of(l) for l in labels])
    return np.array([int(np.argmax(np.where(crops == crops[t], p[i], -1))) for i, t in enumerate(true)])


def train():
    classes, pv, field, new = splits()
    labels = [pretty(c) for c in classes]
    n = len(classes)
    base = base_model()
    t = tail(base)
    model = keras.Sequential([t, keras.layers.Dropout(0.3), keras.layers.Dense(n, activation="softmax")])

    train_ds, ytr = dataset("train", shuffle=True)
    val_ds, _ = dataset("val")
    counts = np.bincount(ytr, minlength=n)
    weight = {c: float(min(4.0, counts.mean() / counts[c])) for c in range(n)}

    keras.utils.set_random_seed(7)
    model.compile(optimizer=keras.optimizers.Adam(3e-4), loss="sparse_categorical_crossentropy", metrics=["accuracy"])
    model.fit(train_ds, validation_data=val_ds, epochs=12, verbose=2, class_weight=weight,
              callbacks=[keras.callbacks.EarlyStopping(patience=3, restore_best_weights=True),
                         keras.callbacks.ReduceLROnPlateau(factor=0.3, patience=1)])

    test_ds, y = dataset("test")
    p = model.predict(test_ds, verbose=0)
    guess = within_crop_guess(p, labels, y)
    ok = guess == y
    new_crops = sorted({crop_of(labels[c]) for c in new})
    is_new = np.array([crop_of(labels[c]) in new_crops for c in y])
    per_crop = {}
    for c in sorted({crop_of(l) for l in labels}):
        idx = np.array([crop_of(labels[k]) == c for k in y])
        per_crop[c] = {"test_images": int(idx.sum()), "accuracy": round(float(ok[idx].mean()), 4)}
    recall = {labels[c]: round(float(ok[y == c].mean()), 3) for c in sorted(set(y[is_new]))}
    conf = {}
    for a, b in zip(y[~ok], guess[~ok]):
        conf[(labels[a], labels[b])] = conf.get((labels[a], labels[b]), 0) + 1
    # How often the phone is sure (top score of the crop's classes >= 0.8) and right then.
    crops = np.array([crop_of(l) for l in labels])
    top = np.array([p[i][crops == crops[c]].max() for i, c in enumerate(y)])
    sure = top >= 0.8

    # Full model for the phone: frozen front + trained tail and head; raw RGB 0-255 in.
    f = front(base)
    full = keras.Model(f.input, model(f.output))
    full.export(f"{WORK}/saved_model")
    conv = tf.lite.TFLiteConverter.from_saved_model(f"{WORK}/saved_model")
    conv.optimizations = [tf.lite.Optimize.DEFAULT]
    conv.target_spec.supported_types = [tf.float16]
    tfl = conv.convert()
    open(f"{WORK}/leaf_model.tflite", "wb").write(tfl)

    interp = tf.lite.Interpreter(model_content=tfl)
    interp.allocate_tensors()
    i_in, i_out = interp.get_input_details()[0]["index"], interp.get_output_details()[0]["index"]
    tfl_ok = {"new": [], "plantvillage": []}
    for path, c in field["test"] + random.Random(1).sample(pv["test"], 400):
        interp.set_tensor(i_in, load(path).numpy()[None])
        interp.invoke()
        out = interp.get_tensor(i_out)[0]
        g = int(np.argmax(np.where(crops == crops[c], out, -1)))
        tfl_ok["new" if crops[c] in new_crops else "plantvillage"].append(int(g == c))

    open(f"{WORK}/labels.txt", "w").write("\n".join(labels) + "\n")
    metrics = {
        "model": "MobileNetV2 (ImageNet), blocks 1-15 frozen, block 16 + final conv fine-tuned; float16 TFLite",
        "classes": n, "new_crops": new_crops,
        "train_photos": {"plantvillage": len(pv["train"]), "new_crops": len(field["train"])},
        "test_photos": int(len(y)),
        "test_accuracy_within_crop": round(float(ok.mean()), 4),
        "test_accuracy_new_crops": round(float(ok[is_new].mean()), 4),
        "test_accuracy_plantvillage": round(float(ok[~is_new].mean()), 4),
        "share_sure_new_crops": round(float(sure[is_new].mean()), 4),
        "accuracy_when_sure_new_crops": round(float(ok[is_new & sure].mean()), 4),
        "per_crop": per_crop,
        "tflite_accuracy_new_crops": round(float(np.mean(tfl_ok["new"])), 4),
        "tflite_accuracy_plantvillage_sample": round(float(np.mean(tfl_ok["plantvillage"])), 4),
        "tflite_size_mb": round(len(tfl) / 1e6, 2),
        "new_crop_recall": recall,
        "top_confusions": [[a, b, k] for (a, b), k in sorted(conf.items(), key=lambda kv: -kv[1])[:8]],
        "sources": {
            "Rice": "Project-AgML/rice_leaf_disease_classification_bd (CC BY 4.0)",
            "Groundnut": "Project-AgML/groundnut_leaf_disease_classification_2 (Aishwarya & Reddy 2023, Koppal, Karnataka)",
            "Chilli": "Project-AgML/COLD_chili_leaf_disease_classification, raw photos (CC BY 4.0)",
            "PlantVillage": "spMohanty/PlantVillage-Dataset subset (CC BY-SA 3.0)",
        },
    }
    json.dump(metrics, open(f"{WORK}/metrics.json", "w"), indent=2)
    print(json.dumps(metrics, indent=2))


{"extract": extract, "train": train}[STAGE]()
