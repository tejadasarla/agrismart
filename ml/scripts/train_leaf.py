"""Train the AgriSmart leaf-disease CNN (MobileNetV2 transfer learning) on CPU.

Stage "extract": split images 70/15/15 per class, run the frozen MobileNetV2 once,
                 cache 1280-d features (train set also horizontally flipped).
Stage "train":   train the classifier head on cached features, rebuild the full
                 model, export TensorFlow Lite (float16), and evaluate it.

Usage: python train_leaf.py extract <img_root> <work_dir>
       python train_leaf.py train   <img_root> <work_dir>
"""
import os, sys, json, time, random
import numpy as np
import tensorflow as tf
from tensorflow import keras

STAGE, IMG_ROOT, WORK = sys.argv[1], sys.argv[2], sys.argv[3]
os.makedirs(WORK, exist_ok=True)
SIZE = 224
WEIGHTS = os.path.expanduser("~/.keras/models/mobilenet_v2_weights_tf_dim_ordering_tf_kernels_1.0_224_no_top.h5")
tf.config.threading.set_intra_op_parallelism_threads(2)


def pretty(c):
    crop, _, dis = c.partition("___")
    crop = crop.replace("_", " ").replace(",", "").replace("(including sour)", "").strip()
    dis = dis.replace("_", " ").strip()
    return f"{crop}: {dis}"


def make_splits():
    classes = sorted(d for d in os.listdir(IMG_ROOT) if os.path.isdir(os.path.join(IMG_ROOT, d)))
    rng = random.Random(7)
    split = {"train": [], "val": [], "test": []}
    for ci, c in enumerate(classes):
        files = sorted(os.listdir(os.path.join(IMG_ROOT, c)))
        rng.shuffle(files)
        n = len(files); a, b = int(n * 0.70), int(n * 0.85)
        for name, part in (("train", files[:a]), ("val", files[a:b]), ("test", files[b:])):
            split[name] += [(os.path.join(IMG_ROOT, c, f), ci) for f in part]
    return classes, split


def load(path):
    img = tf.io.decode_jpeg(tf.io.read_file(path), channels=3)
    img = tf.image.resize(img, (SIZE, SIZE))
    return tf.cast(img, tf.float32)


def backbone():
    inp = keras.Input((SIZE, SIZE, 3))
    x = keras.layers.Rescaling(1 / 127.5, offset=-1)(inp)
    base = keras.applications.MobileNetV2(input_shape=(SIZE, SIZE, 3), include_top=False, weights=WEIGHTS, pooling="avg")
    base.trainable = False
    return keras.Model(inp, base(x, training=False)), base


def extract():
    classes, split = make_splits()
    json.dump({"classes": classes, "split": {k: [(p, int(c)) for p, c in v] for k, v in split.items()}}, open(f"{WORK}/splits.json", "w"))
    feat_model, _ = backbone()
    for name, items in split.items():
        paths = [p for p, _ in items]; labels = np.array([c for _, c in items])
        ds = tf.data.Dataset.from_tensor_slices(paths).map(load, num_parallel_calls=2).batch(32).prefetch(2)
        feats, flips, t0 = [], [], time.time()
        for i, batch in enumerate(ds):
            feats.append(feat_model(batch, training=False).numpy())
            if name == "train":
                flips.append(feat_model(tf.image.flip_left_right(batch), training=False).numpy())
            if i % 20 == 0:
                print(f"{name}: {i * 32}/{len(paths)} images, {time.time() - t0:.0f}s", flush=True)
        X = np.concatenate(feats)
        if name == "train":
            X = np.concatenate([X, np.concatenate(flips)]); labels = np.concatenate([labels, labels])
        np.savez_compressed(f"{WORK}/feat_{name}.npz", X=X, y=labels)
        print(f"{name} done: {X.shape}", flush=True)


def train():
    meta = json.load(open(f"{WORK}/splits.json")); classes = meta["classes"]; n = len(classes)
    d = {k: np.load(f"{WORK}/feat_{k}.npz") for k in ("train", "val", "test")}
    head = keras.Sequential([keras.Input((1280,)), keras.layers.Dropout(0.3), keras.layers.Dense(n, activation="softmax")])
    head.compile(optimizer=keras.optimizers.Adam(1e-3), loss="sparse_categorical_crossentropy", metrics=["accuracy"])
    head.fit(d["train"]["X"], d["train"]["y"], validation_data=(d["val"]["X"], d["val"]["y"]), epochs=60, batch_size=64, verbose=2,
             callbacks=[keras.callbacks.EarlyStopping(patience=6, restore_best_weights=True)])
    p = head.predict(d["test"]["X"], verbose=0); y = d["test"]["y"]
    top1 = float((p.argmax(1) == y).mean()); top3 = float(np.mean([y[i] in np.argsort(p[i])[-3:] for i in range(len(y))]))

    # Confidence check: how accurate are predictions above the app's 80% threshold?
    conf = p.max(1); hi = conf >= 0.80
    acc_hi = float((p.argmax(1)[hi] == y[hi]).mean()); share_hi = float(hi.mean())

    # Per-class recall and the most common confusions.
    recall = {pretty(classes[c]): round(float((p.argmax(1)[y == c] == c).mean()), 3) for c in range(n)}
    pairs = {}
    for t, q in zip(y, p.argmax(1)):
        if t != q:
            pairs[(classes[t], classes[q])] = pairs.get((classes[t], classes[q]), 0) + 1
    worst = sorted(pairs.items(), key=lambda kv: -kv[1])[:6]

    # Full model: raw RGB 0-255 in, class probabilities out.
    feat_model, _ = backbone()
    out = head(feat_model.output)
    full = keras.Model(feat_model.input, out)
    full.export(f"{WORK}/saved_model")
    conv = tf.lite.TFLiteConverter.from_saved_model(f"{WORK}/saved_model")
    conv.optimizations = [tf.lite.Optimize.DEFAULT]; conv.target_spec.supported_types = [tf.float16]
    tfl = conv.convert(); open(f"{WORK}/leaf_model.tflite", "wb").write(tfl)

    # Check the TFLite file itself on the test images.
    interp = tf.lite.Interpreter(model_content=tfl); interp.allocate_tensors()
    i_in, i_out = interp.get_input_details()[0]["index"], interp.get_output_details()[0]["index"]
    test = meta["split"]["test"]; correct = 0
    for path, c in test:
        interp.set_tensor(i_in, load(path).numpy()[None]); interp.invoke()
        correct += int(interp.get_tensor(i_out)[0].argmax() == c)
    tfl_acc = correct / len(test)

    labels = [pretty(c) for c in classes]
    open(f"{WORK}/labels.txt", "w").write("\n".join(labels) + "\n")
    metrics = {"classes": n, "train_images": int(len(d["train"]["y"]) // 2), "val_images": int(len(d["val"]["y"])),
               "test_images": int(len(y)), "test_top1": round(top1, 4), "test_top3": round(top3, 4),
               "tflite_test_top1": round(tfl_acc, 4), "tflite_size_mb": round(len(tfl) / 1e6, 2),
               "share_of_predictions_at_or_above_80pct": round(share_hi, 4), "accuracy_when_at_or_above_80pct": round(acc_hi, 4),
               "lowest_recall": sorted(recall.items(), key=lambda kv: kv[1])[:6],
               "top_confusions": [[pretty(a), pretty(b), k] for (a, b), k in worst]}
    json.dump(metrics, open(f"{WORK}/metrics.json", "w"), indent=2)
    print(json.dumps(metrics, indent=2))


extract() if STAGE == "extract" else train()
