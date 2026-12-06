import os
import glob
from collections import deque
import numpy as np
from PIL import Image

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
RAW_DIR = os.path.join(ROOT, "assets", "raw")
OUT_IMG_DIR = os.path.join(ROOT, "assets", "images")
OUT_RES_DIR = os.path.join(ROOT, "build_assets", "res")

os.makedirs(OUT_IMG_DIR, exist_ok=True)
os.makedirs(OUT_RES_DIR, exist_ok=True)


def find_raw_image(base_name):
    for ext in ("png", "jpg", "jpeg", "webp", "PNG", "JPG", "JPEG", "WEBP"):
        candidate = os.path.join(RAW_DIR, f"{base_name}.{ext}")
        if os.path.exists(candidate):
            return candidate
    if os.path.exists(RAW_DIR):
        for fname in os.listdir(RAW_DIR):
            stem, _ = os.path.splitext(fname)
            if stem.lower() == base_name.lower():
                return os.path.join(RAW_DIR, fname)
    matches = glob.glob(os.path.join(RAW_DIR, f"{base_name}.*"))
    if matches:
        return matches[0]
    raise FileNotFoundError(
        f"Missing {base_name} inside {RAW_DIR}."
    )


def prepare_outer_icon():
    src = find_raw_image("app_icon")
    img = Image.open(src).convert("RGBA")
    w, h = img.size
    side = min(w, h)
    left = (w - side) // 2
    top = (h - side) // 2
    img = img.crop((left, top, left + side, top + side))

    app_icon_512 = img.resize((512, 512), Image.Resampling.LANCZOS)
    app_icon_512.save(os.path.join(OUT_IMG_DIR, "app_icon.png"), "PNG", optimize=True)

    densities = {
        "mipmap-mdpi": 48,
        "mipmap-hdpi": 72,
        "mipmap-xhdpi": 96,
        "mipmap-xxhdpi": 144,
        "mipmap-xxxhdpi": 192,
    }
    for folder, size in densities.items():
        mdir = os.path.join(OUT_RES_DIR, folder)
        os.makedirs(mdir, exist_ok=True)
        resized = img.resize((size, size), Image.Resampling.LANCZOS)
        resized.save(os.path.join(mdir, "ic_launcher.png"), "PNG", optimize=True)
        resized.save(os.path.join(mdir, "ic_launcher_round.png"), "PNG", optimize=True)

    drawable_dir = os.path.join(OUT_RES_DIR, "drawable")
    os.makedirs(drawable_dir, exist_ok=True)
    app_icon_512.save(os.path.join(drawable_dir, "splash_logo.png"), "PNG", optimize=True)
    print("Outer icon assets generated.")


def remove_checkerboard_cleanly(img: Image.Image) -> Image.Image:
    max_dim = 1024
    if max(img.size) > max_dim:
        img.thumbnail((max_dim, max_dim), Image.Resampling.LANCZOS)

    arr = np.array(img.convert("RGBA"), dtype=np.uint8)
    h, w, _ = arr.shape

    alpha = arr[:, :, 3]
    border_alpha = np.concatenate([alpha[0, :], alpha[-1, :], alpha[:, 0], alpha[:, -1]])
    if np.mean(border_alpha < 30) > 0.15:
        print("Inner image already transparent.")
        return Image.fromarray(arr, "RGBA")

    r = arr[:, :, 0].astype(np.int16)
    g = arr[:, :, 1].astype(np.int16)
    b = arr[:, :, 2].astype(np.int16)

    maxc = np.maximum(np.maximum(r, g), b)
    minc = np.minimum(np.minimum(r, g), b)
    sat = maxc - minc
    lum = (0.299 * r + 0.587 * g + 0.114 * b)

    is_neutral_bg = (sat <= 22) & (lum >= 120)

    flat_grey = (sat <= 12) & (lum >= 135) & (lum <= 218)
    flat_patch = np.zeros((h, w), dtype=bool)
    flat_patch[2:-2, 2:-2] = (
        flat_grey[2:-2, 2:-2]
        & (np.abs(lum[2:-2, 2:-2] - lum[0:-4, 2:-2]) <= 6)
        & (np.abs(lum[2:-2, 2:-2] - lum[4:h, 2:-2]) <= 6)
        & (np.abs(lum[2:-2, 2:-2] - lum[2:-2, 0:-4]) <= 6)
        & (np.abs(lum[2:-2, 2:-2] - lum[2:-2, 4:w]) <= 6)
    )

    visited = np.zeros((h, w), dtype=bool)
    q = deque()

    for x in range(w):
        if is_neutral_bg[0, x]:
            visited[0, x] = True
            q.append((0, x))
        if is_neutral_bg[h - 1, x]:
            visited[h - 1, x] = True
            q.append((h - 1, x))
    for y in range(h):
        if is_neutral_bg[y, 0] and not visited[y, 0]:
            visited[y, 0] = True
            q.append((y, 0))
        if is_neutral_bg[y, w - 1] and not visited[y, w - 1]:
            visited[y, w - 1] = True
            q.append((y, w - 1))

    ys, xs = np.where(flat_patch)
    for y, x in zip(ys.tolist(), xs.tolist()):
        if not visited[y, x]:
            visited[y, x] = True
            q.append((y, x))

    neutral_list = is_neutral_bg.tolist()
    vis_list = visited.tolist()

    while q:
        cy, cx = q.popleft()
        if cy > 0 and not vis_list[cy - 1][cx] and neutral_list[cy - 1][cx]:
            vis_list[cy - 1][cx] = True
            q.append((cy - 1, cx))
        if cy + 1 < h and not vis_list[cy + 1][cx] and neutral_list[cy + 1][cx]:
            vis_list[cy + 1][cx] = True
            q.append((cy + 1, cx))
        if cx > 0 and not vis_list[cy][cx - 1] and neutral_list[cy][cx - 1]:
            vis_list[cy][cx - 1] = True
            q.append((cy, cx - 1))
        if cx + 1 < w and not vis_list[cy][cx + 1] and neutral_list[cy][cx + 1]:
            vis_list[cy][cx + 1] = True
            q.append((cy, cx + 1))

    bg_mask = np.array(vis_list, dtype=bool)

    edge_zone = bg_mask.copy()
    for _ in range(2):
        padded = np.pad(edge_zone, 1, mode="constant", constant_values=False)
        edge_zone = (
            padded[:-2, 1:-1]
            | padded[2:, 1:-1]
            | padded[1:-1, :-2]
            | padded[1:-1, 2:]
            | padded[1:-1, 1:-1]
        )
    fringe = edge_zone & (~bg_mask)

    arr[bg_mask, 3] = 0

    neutral_fringe = fringe & (sat <= 28) & (lum > 105)
    new_alpha = np.clip((185.0 - lum) * 2.2, 0, 255).astype(np.uint8)
    arr[neutral_fringe, 3] = new_alpha[neutral_fringe]
    for ch in range(3):
        arr[neutral_fringe, ch] = np.clip(arr[neutral_fringe, ch] * 0.35, 0, 255).astype(np.uint8)

    red_fringe = fringe & (r > g + 25) & (r > b + 25)
    arr[red_fringe, 3] = np.clip(np.maximum(arr[red_fringe, 3], 220), 0, 255).astype(np.uint8)

    return Image.fromarray(arr, "RGBA")


def prepare_inner_bg():
    src = find_raw_image("void_inner")
    img = Image.open(src).convert("RGBA")
    cleaned = remove_checkerboard_cleanly(img)
    out_path = os.path.join(OUT_IMG_DIR, "void_bg.png")
    cleaned.save(out_path, "PNG", optimize=True)
    print("Inner background generated.")


if __name__ == "__main__":
    prepare_outer_icon()
    prepare_inner_bg()
