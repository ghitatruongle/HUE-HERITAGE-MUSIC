import math
from array import array

try:
    import numpy as np
except Exception:
    np = None

BAND_RATIO = 0.25
MIN_BAND = 16
GAP_COST = 0.5
_BIG = 1e18


def to_semi(freq):
    if freq <= 0:
        return 0.0
    return 69 + 12 * math.log2(freq / 440.0)


def frame_cost(a, b):
    if a > 0 and b > 0:
        return abs(to_semi(a) - to_semi(b))
    if a <= 0 and b <= 0:
        return 0.0
    return GAP_COST


def _dtw_numpy_once(semi_a, semi_b, band_ratio):
    n = semi_a.shape[0]
    m = semi_b.shape[0]
    w = max(MIN_BAND, int(band_ratio * max(n, m)), abs(n - m) + 1)
    width = 2 * w + 1
    bt_band = np.zeros((n, width), dtype=np.uint8)
    prev = np.full(m, _BIG, dtype=np.float64)
    eps = 1e-9
    for i in range(n):
        lo = max(0, i - w)
        hi = min(m, i + w + 1)
        span = hi - lo
        sa = semi_a[i]
        sb = semi_b[lo:hi]
        c = np.where(
            (sa > 0.0) & (sb > 0.0),
            np.abs(sa - sb),
            np.where((sa <= 0.0) & (sb <= 0.0), 0.0, GAP_COST),
        )
        S = np.cumsum(c)
        P = np.empty(span, dtype=np.float64)
        P[0] = 0.0
        if span > 1:
            P[1:] = S[:-1]
        if i == 0:
            e = np.full(span, _BIG, dtype=np.float64)
            if lo == 0:
                e[0] = 0.0
            prev_slice = np.full(span, _BIG, dtype=np.float64)
            diag_slice = np.full(span, _BIG, dtype=np.float64)
        else:
            prev_slice = prev[lo:hi]
            diag_slice = np.empty(span, dtype=np.float64)
            if lo == 0:
                diag_slice[0] = _BIG
                if span > 1:
                    diag_slice[1:] = prev[0 : hi - 1]
            else:
                diag_slice[:] = prev[lo - 1 : hi - 1]
            e = np.minimum(prev_slice, diag_slice)
        cur_slice = S + np.minimum.accumulate(e - P)
        left_slice = np.empty(span, dtype=np.float64)
        left_slice[0] = _BIG
        if span > 1:
            left_slice[1:] = cur_slice[:-1]
        row = np.where(
            (diag_slice <= prev_slice + eps) & (diag_slice <= left_slice + eps),
            0,
            np.where(prev_slice <= left_slice + eps, 1, 2),
        ).astype(np.uint8)
        bt_band[i, :span] = row
        next_prev = np.full(m, _BIG, dtype=np.float64)
        next_prev[lo:hi] = cur_slice
        prev = next_prev
    if prev[m - 1] >= _BIG * 0.5:
        return [], 0.0, True
    path = []
    i = n - 1
    j = m - 1
    guard = n + m + 1
    boundary_hits = 0
    while guard > 0:
        guard -= 1
        path.append([i, j])
        if i == 0 and j == 0:
            break
        if i == 0:
            j -= 1
            continue
        if j == 0:
            i -= 1
            continue
        if abs(i - j) >= w - 1:
            boundary_hits += 1
        off = j - max(0, i - w)
        mv = 0 if (off < 0 or off >= width) else bt_band[i, off]
        if mv == 0:
            i -= 1
            j -= 1
        elif mv == 1:
            i -= 1
        else:
            j -= 1
    path.reverse()
    if not path:
        return [], 0.0, True
    dist = prev[m - 1] / len(path)
    hugged = boundary_hits > max(3, int(len(path) * 0.15))
    return path, round(float(dist), 4), hugged


def dtw(a, b, band_ratio=BAND_RATIO):
    n = len(a)
    m = len(b)
    if n == 0 or m == 0:
        return [], 0.0
    if np is None:
        return _dtw_python(a, b, band_ratio=band_ratio)
    semi_a = np.fromiter((to_semi(v) for v in a), dtype=np.float64, count=n)
    semi_b = np.fromiter((to_semi(v) for v in b), dtype=np.float64, count=m)
    path, dist, _ = _dtw_numpy_once(semi_a, semi_b, band_ratio)
    if not path and band_ratio < 0.5:
        wider = min(0.5, max(band_ratio * 1.5, 0.35))
        path2, dist2, _ = _dtw_numpy_once(semi_a, semi_b, wider)
        if path2:
            return path2, dist2
    return path, dist


def _dtw_python(a, b, band_ratio=BAND_RATIO):
    n = len(a)
    m = len(b)
    if n == 0 or m == 0:
        return [], 0.0
    w = max(MIN_BAND, int(band_ratio * max(n, m)), abs(n - m) + 1)
    INF = float("inf")
    dp = [array("d", [INF]) * m for _ in range(n)]
    bt = [bytearray(m) for _ in range(n)]
    for i in range(n):
        lo = max(0, i - w)
        hi = min(m, i + w + 1)
        for j in range(lo, hi):
            c = frame_cost(a[i], b[j])
            if i == 0 and j == 0:
                dp[i][j] = c
                continue
            best = INF
            move = 0
            if i > 0 and j > 0 and dp[i - 1][j - 1] < best:
                best = dp[i - 1][j - 1]
                move = 0
            if i > 0 and dp[i - 1][j] < best:
                best = dp[i - 1][j]
                move = 1
            if j > 0 and dp[i][j - 1] < best:
                best = dp[i][j - 1]
                move = 2
            dp[i][j] = c + best
            bt[i][j] = move
    if dp[n - 1][m - 1] == INF:
        return [], 0.0
    path = []
    i = n - 1
    j = m - 1
    guard = n + m + 1
    while guard > 0:
        guard -= 1
        path.append([i, j])
        if i == 0 and j == 0:
            break
        if i == 0:
            j -= 1
            continue
        if j == 0:
            i -= 1
            continue
        mv = bt[i][j]
        if mv == 0:
            i -= 1
            j -= 1
        elif mv == 1:
            i -= 1
        else:
            j -= 1
    path.reverse()
    if not path:
        return [], 0.0
    dist = dp[n - 1][m - 1] / len(path)
    return path, round(dist, 4)
