from os import PathLike
from typing import Any, cast

import cv2
import numpy as np
import skimage.filters
from cv2.typing import MatLike
from numpy.typing import ArrayLike, NDArray
from PIL import Image
from rapidfuzz.distance import Levenshtein

type StrPath = str | PathLike[str]
type BBox = tuple[int, int, int, int]


def odd(x: float) -> int:
    n = round(x)
    return n if n % 2 == 1 else n + 1


# ---------- loading / writing ----------

def load_image(path: StrPath) -> MatLike:
    img = cv2.imread(str(path), cv2.IMREAD_UNCHANGED)
    if img is None:
        raise ValueError(f"cannot read {path}")
    if img.dtype == np.uint16:
        img = (img / 257).astype(np.uint8)
    if img.ndim == 3 and img.shape[2] == 4:
        img = cv2.cvtColor(img, cv2.COLOR_BGRA2BGR)
    return img


def is_colour(bgr: MatLike, sat_threshold: int = 25, min_fraction: float = 0.002) -> bool:
    if bgr.ndim == 2:
        return False
    s = cv2.cvtColor(bgr, cv2.COLOR_BGR2HSV)[:, :, 1]
    return float((s > sat_threshold).mean()) > min_fraction


def is_bilevel(img: MatLike) -> bool:
    return len(np.unique(img)) <= 2


def save_gray(path: StrPath, gray: MatLike, dpi: int) -> None:
    Image.fromarray(gray).save(path, compression="tiff_lzw", dpi=(dpi, dpi))


def save_bilevel(path: StrPath, bw: MatLike, dpi: int) -> None:
    Image.fromarray(bw).convert("1").save(path, compression="group4", dpi=(dpi, dpi))


# ---------- red ink ----------

def separate_red(
    bgr: MatLike, a_min: int = 150, b_min: int = 135, l_min: int = 60, inpaint_radius: int = 3
) -> tuple[MatLike, MatLike, float]:
    lab = cv2.cvtColor(bgr, cv2.COLOR_BGR2LAB)
    l, a, b = cv2.split(lab)
    # a* high = red/magenta; b* high separates red/vermilion from purple/violet inks
    red = (a >= a_min) & (b >= b_min) & (l >= l_min)
    mask = red.astype(np.uint8) * 255
    mask = cv2.morphologyEx(mask, cv2.MORPH_OPEN, np.ones((3, 3), np.uint8))
    mask = cv2.dilate(mask, np.ones((3, 3), np.uint8), iterations=1)

    green = bgr[:, :, 1]
    red_layer = np.where(mask > 0, green, 255).astype(np.uint8)

    cleaned = cv2.inpaint(bgr, mask, inpaint_radius, cv2.INPAINT_TELEA)

    dark = (l < l_min).astype(np.uint8) * 255
    near_red = cv2.dilate(mask, np.ones((5, 5), np.uint8))
    overlap = np.count_nonzero(cv2.bitwise_and(near_red, dark)) / max(1, np.count_nonzero(mask))
    return cleaned, red_layer, overlap


# ---------- grayscale ----------

def otsu_separability(channel: MatLike) -> float:
    t, _ = cv2.threshold(channel, 0, 255, cv2.THRESH_BINARY + cv2.THRESH_OTSU)
    fg, bg = channel[channel <= t], channel[channel > t]
    if fg.size == 0 or bg.size == 0:
        return 0.0
    w0, w1 = fg.size / channel.size, bg.size / channel.size
    return float(w0 * w1 * (fg.mean() - bg.mean()) ** 2 / (channel.var() + 1e-9))


def to_gray(bgr: MatLike, mode: str = "best") -> MatLike:
    if bgr.ndim == 2:
        return bgr
    if mode == "luminance":
        return cv2.cvtColor(bgr, cv2.COLOR_BGR2GRAY)
    candidates: dict[str, MatLike] = {
        "luminance": cv2.cvtColor(bgr, cv2.COLOR_BGR2GRAY),
        "red": bgr[:, :, 2],
        "green": bgr[:, :, 1],
    }
    if mode in candidates:
        return candidates[mode]
    return max(candidates.values(), key=otsu_separability)


# ---------- rough ink / measurements ----------

def rough_ink(gray: MatLike) -> MatLike:
    _, ink = cv2.threshold(gray, 0, 255, cv2.THRESH_BINARY_INV + cv2.THRESH_OTSU)
    return ink


def estimate_char_height(ink: MatLike) -> float | None:
    merged = cv2.dilate(ink, np.ones((3, 3), np.uint8), iterations=1)
    n, _, stats, _ = cv2.connectedComponentsWithStats(merged, connectivity=8)
    h_img = ink.shape[0]
    sizes: list[int] = []
    for i in range(1, n):
        w, h = int(stats[i, cv2.CC_STAT_WIDTH]), int(stats[i, cv2.CC_STAT_HEIGHT])
        if 8 <= h <= h_img / 5 and 0.5 <= w / h <= 2.0:
            sizes.append(max(w, h))
    if not sizes:
        return None
    arr = np.array(sizes)
    return float(np.median(arr[arr >= np.median(arr)]))


def profile_score(ink: MatLike, axis: int) -> float:
    """Normalized variance of the projection profile: high when text lines/columns
    are aligned with the axis. Scale-invariant, so the two axes can be compared."""
    prof = ink.astype(np.float64).sum(axis=axis)
    mean = prof.mean()
    return float((prof / mean).var()) if mean > 0 else 0.0


# ---------- geometry ----------

def estimate_skew(
    gray: MatLike,
    direction: str = "auto",
    max_angle: float = 3.0,
    step: float = 0.1,
    work_width: int = 1000,
) -> tuple[float, str]:
    """Return (angle, direction). With direction='auto', both axes are searched and the
    axis whose best-aligned profile is sharpest wins."""
    scale = min(1.0, work_width / gray.shape[1])
    small = cv2.resize(gray, None, fx=scale, fy=scale, interpolation=cv2.INTER_AREA)
    ink = rough_ink(small).astype(np.float32)
    h, w = ink.shape
    axes = {"vertical": 0, "horizontal": 1}
    if direction != "auto":
        axes = {direction: axes[direction]}
    best: dict[str, tuple[float, float]] = {name: (0.0, -1.0) for name in axes}
    for a in np.arange(-max_angle, max_angle + step / 2, step):
        m = cv2.getRotationMatrix2D((w / 2, h / 2), float(a), 1.0)
        r = cv2.warpAffine(ink, m, (w, h), flags=cv2.INTER_LINEAR, borderValue=0)
        for name, axis in axes.items():
            score = profile_score(r, axis)
            if score > best[name][1]:
                best[name] = (float(a), score)
    name = max(best, key=lambda k: best[k][1])
    return best[name][0], name


def rotate(img: MatLike, angle: float, border_value: int | None = None) -> MatLike:
    h, w = img.shape[:2]
    m = cv2.getRotationMatrix2D((w / 2, h / 2), angle, 1.0)
    if border_value is None:
        return cv2.warpAffine(img, m, (w, h), flags=cv2.INTER_CUBIC,
                              borderMode=cv2.BORDER_REPLICATE)
    return cv2.warpAffine(img, m, (w, h), flags=cv2.INTER_CUBIC,
                          borderMode=cv2.BORDER_CONSTANT, borderValue=border_value)


def line_positions(mask_1d: ArrayLike) -> list[int]:
    idx = np.flatnonzero(np.asarray(mask_1d, dtype=bool))
    if idx.size == 0:
        return []
    groups = np.split(idx, np.where(np.diff(idx) > 1)[0] + 1)
    return [int(g.mean()) for g in groups]


def find_lines(ink: MatLike, min_len_ratio: float = 0.5) -> tuple[list[int], list[int]]:
    h, w = ink.shape
    vk = cv2.getStructuringElement(cv2.MORPH_RECT, (1, max(3, int(h * min_len_ratio))))
    hk = cv2.getStructuringElement(cv2.MORPH_RECT, (max(3, int(w * min_len_ratio)), 1))
    v = cv2.morphologyEx(ink, cv2.MORPH_OPEN, vk)
    hz = cv2.morphologyEx(ink, cv2.MORPH_OPEN, hk)
    return line_positions(v.any(axis=0)), line_positions(hz.any(axis=1))


def is_spread(img: MatLike, min_ratio: float = 1.2) -> bool:
    """A page image wider than it is tall by this ratio is treated as a two-page spread.
    Never run find_split on a page that fails this test and is not declared a spread."""
    h, w = img.shape[:2]
    return w / h >= min_ratio


def find_split(
    gray: MatLike, band: float = 0.2, banxin_max_ratio: float = 0.12
) -> tuple[int, str, tuple[int, int] | None]:
    """Return (x, kind, bounds): kind is 'leaf' (版心 at centre), 'opening' (gutter), or
    'midline'; bounds is the (left, right) pair of 版心 lines for 'leaf', otherwise None."""
    _, w = gray.shape
    lo, hi = int(w * (0.5 - band / 2)), int(w * (0.5 + band / 2))
    ink = rough_ink(gray)
    vlines, _ = find_lines(ink, min_len_ratio=0.5)
    central = [x for x in vlines if lo <= x <= hi]
    if len(central) >= 2:
        centre = w / 2
        left = max([x for x in central if x <= centre], default=None)
        right = min([x for x in central if x > centre], default=None)
        if left is not None and right is not None and (right - left) < w * banxin_max_ratio:
            return (left + right) // 2, "leaf", (left, right)
    prof = gray[:, lo:hi].astype(np.float64).mean(axis=0)
    smooth = np.convolve(np.pad(prof, 7, mode="edge"), np.ones(15) / 15, mode="valid")
    x = int(np.argmin(smooth))
    if smooth[x] < np.median(smooth) - smooth.std() and 7 < x < smooth.size - 8:
        return lo + x, "opening", None
    return w // 2, "midline", None


def frame_bbox(ink: MatLike, min_len_ratio: float = 0.5, margin: int = 10) -> BBox | None:
    vlines, hlines = find_lines(ink, min_len_ratio)
    if len(vlines) < 2 or len(hlines) < 2:
        return None
    h, w = ink.shape
    x0, x1 = max(0, min(vlines) - margin), min(w, max(vlines) + margin)
    y0, y1 = max(0, min(hlines) - margin), min(h, max(hlines) + margin)
    return x0, y0, x1, y1


def content_bbox(ink: MatLike, margin: int = 20, min_area: int = 20) -> BBox | None:
    n, _, stats, _ = cv2.connectedComponentsWithStats(ink, connectivity=8)
    keep = [i for i in range(1, n) if stats[i, cv2.CC_STAT_AREA] >= min_area]
    if not keep:
        return None
    x0 = min(int(stats[i, cv2.CC_STAT_LEFT]) for i in keep)
    y0 = min(int(stats[i, cv2.CC_STAT_TOP]) for i in keep)
    x1 = max(int(stats[i, cv2.CC_STAT_LEFT] + stats[i, cv2.CC_STAT_WIDTH]) for i in keep)
    y1 = max(int(stats[i, cv2.CC_STAT_TOP] + stats[i, cv2.CC_STAT_HEIGHT]) for i in keep)
    h, w = ink.shape
    return max(0, x0 - margin), max(0, y0 - margin), min(w, x1 + margin), min(h, y1 + margin)


# ---------- master ----------

def normalize_background(gray: MatLike, kernel: float) -> MatLike:
    k = cv2.getStructuringElement(cv2.MORPH_ELLIPSE, (odd(kernel), odd(kernel)))
    bg = cv2.morphologyEx(gray, cv2.MORPH_CLOSE, k)
    bg = cv2.medianBlur(bg, 5)
    return cv2.divide(gray, bg, scale=255)


def stretch(gray: MatLike, low_pct: float = 0.5) -> MatLike:
    lo = float(np.percentile(gray, low_pct))
    out = (gray.astype(np.float32) - lo) * 255.0 / max(1.0, 255.0 - lo)
    return np.clip(out, 0, 255).astype(np.uint8)


def suppress_show_through(gray: MatLike, white_point: float) -> MatLike:
    out = gray.astype(np.float32) * 255.0 / white_point
    return np.clip(out, 0, 255).astype(np.uint8)


def denoise(gray: MatLike, strength: float) -> MatLike:
    if strength <= 0:
        return gray
    return cv2.fastNlMeansDenoising(gray, None, h=strength, templateWindowSize=7, searchWindowSize=21)


# ---------- bilevel ----------

def binarize(master: MatLike, char_h: float, window_factor: float = 1.5, k: float = 0.2) -> MatLike:
    window = odd(max(15, char_h * window_factor))
    # skimage ships no type stubs
    t = cast(
        "NDArray[Any]",
        skimage.filters.threshold_sauvola(master, window_size=window, k=k),  # pyright: ignore[reportUnknownMemberType]
    )
    return np.where(master > t, 255, 0).astype(np.uint8)


def remove_rules(bw: MatLike, char_h: float, length_factor: float = 3.0) -> tuple[MatLike, MatLike]:
    ink = 255 - np.asarray(bw)
    length = max(15, int(char_h * length_factor))
    vk = cv2.getStructuringElement(cv2.MORPH_RECT, (1, length))
    hk = cv2.getStructuringElement(cv2.MORPH_RECT, (length, 1))
    lines = cv2.bitwise_or(cv2.morphologyEx(ink, cv2.MORPH_OPEN, vk), cv2.morphologyEx(ink, cv2.MORPH_OPEN, hk))
    lines = cv2.dilate(lines, np.ones((3, 3), np.uint8))
    cleaned = cv2.bitwise_and(ink, cv2.bitwise_not(lines))
    return 255 - cleaned, lines


def despeckle(bw: MatLike, char_h: float, factor: float = 0.06) -> MatLike:
    ink: MatLike = 255 - np.asarray(bw)
    min_area = max(4, int((char_h * factor) ** 2))
    _, labels, stats, _ = cv2.connectedComponentsWithStats(ink, connectivity=8)
    small = np.isin(labels, np.where(stats[:, cv2.CC_STAT_AREA] < min_area)[0])
    small &= labels > 0
    ink[small] = 0
    return 255 - ink


# ---------- evaluation ----------

def cer(reference: str, hypothesis: str, strip: str = " \n\t\u3000") -> float:
    ref = "".join(c for c in reference if c not in strip)
    hyp = "".join(c for c in hypothesis if c not in strip)
    return Levenshtein.distance(ref, hyp) / max(1, len(ref))
