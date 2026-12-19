"""Unpack the Hugging Face leaf datasets (parquet) into class folders of 224x224 JPEGs.

Each photo is centre-cropped to a square and resized, the same way the app prepares a
farmer's photo (leaf_model.dart), so training and phone inputs look alike.

Usage: python -I prep_field_crops.py <downloads_dir> <out_dir>
"""
import io
import json
import os
import sys
from concurrent.futures import ProcessPoolExecutor

import pyarrow.parquet as pq
from PIL import Image, ImageOps

SIZE = 224
# file -> (crop, class names in label order). Folder names follow PlantVillage: "Crop___disease".
SOURCES = {
    # Project-AgML/rice_leaf_disease_classification_bd (CC BY 4.0), Bangladesh field photos
    "0000.parquet": ("Rice", ["Bacterial leaf blight", "Brown spot", "healthy", "Leaf blast", "Leaf scald", "Narrow brown spot"]),
    # Project-AgML/groundnut_leaf_disease_classification_2, Koppal (Karnataka) field photos
    "train-00000-of-00002.parquet": ("Groundnut", ["Early leaf spot", "healthy", "Late leaf spot", "Nutrition deficiency", "Rust"]),
    "train-00001-of-00002.parquet": ("Groundnut", ["Early leaf spot", "healthy", "Late leaf spot", "Nutrition deficiency", "Rust"]),
    # Project-AgML/COLD_chili_leaf_disease_classification (CC BY 4.0), raw photos only
    "train-00000-of-00001.parquet": ("Chilli", ["Cercospora leaf spot", "healthy", "Mites and thrips", "Nutrition deficiency", "Powdery mildew"]),
}


def square(data: bytes) -> Image.Image:
    im = Image.open(io.BytesIO(data))
    im.draft("RGB", (SIZE * 2, SIZE * 2))  # decode big JPEGs at reduced size: much faster
    im = ImageOps.exif_transpose(im).convert("RGB")
    return ImageOps.fit(im, (SIZE, SIZE), Image.BILINEAR, centering=(0.5, 0.5))


def work(job):
    data, path = job
    try:
        square(data).save(path, quality=92)
        return 1
    except Exception as e:  # a broken photo shouldn't stop the batch
        print("skip", path, e, flush=True)
        return 0


def main(src_dir: str, out_dir: str) -> None:
    counts = {}
    with ProcessPoolExecutor(2) as pool:
        for file, (crop, names) in SOURCES.items():
            table = pq.read_table(os.path.join(src_dir, file))
            labels = table.column("label").to_pylist()
            images = table.column("image").to_pylist()
            jobs = []
            for i, (lab, img) in enumerate(zip(labels, images)):
                folder = os.path.join(out_dir, f"{crop}___{names[lab]}")
                os.makedirs(folder, exist_ok=True)
                jobs.append((img["bytes"], os.path.join(folder, f"{os.path.splitext(file)[0]}_{i:05d}.jpg")))
            done = sum(pool.map(work, jobs, chunksize=16))
            counts[file] = done
            print(file, crop, done, "images", flush=True)
    per_class = {d: len(os.listdir(os.path.join(out_dir, d))) for d in sorted(os.listdir(out_dir))}
    print(json.dumps(per_class, indent=1))


if __name__ == "__main__":
    main(sys.argv[1], sys.argv[2])
