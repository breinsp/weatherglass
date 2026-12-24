"""Makes the sounds of rain and thunder: python tools/sounds.py. Needs numpy, and ffmpeg with libvorbis.

Nothing is recorded. Rain is many thousands of single drops over shaped noise, in loops without a seam.
Thunder is worked out from a crooked channel of lightning: every few meters of it send out a short pressure wave,
and what is heard is all of them, each as late, as weak and as dull as its distance makes it. See docs/how-it-works.md.
"""
import multiprocessing
import pathlib
import subprocess

import numpy as np

RATE = 44100
OUT = pathlib.Path(__file__).parent.parent / "addons" / "weatherglass" / "sounds"
SOUND = 340.0  # m/s


def filtered(x, gain):
    """x with gain(frequency) applied. Around the end it goes on at the start, so loops stay loops."""
    f = np.fft.rfftfreq(x.shape[-1], 1 / RATE)
    return np.fft.irfft(np.fft.rfft(x) * gain(np.maximum(f, 1.0)), x.shape[-1])


def band(low, high, steep=2):
    return lambda f: 1 / np.sqrt((1 + (low / f) ** (2 * steep)) * (1 + (f / high) ** (2 * steep)))


def whole(seconds):
    """Samples of a loop. ffmpeg fills the last block of an .ogg with silence, so there must be nothing to fill."""
    return round(seconds * RATE / 1024) * 1024


def rms(x):
    return np.sqrt(np.mean(x**2))


# --- Rain ---

def drops(rng, n, per_second, pitch, length, spread):
    """Single drops on both ears. pitch and length are ranges, spread says how much louder the rare big ones are."""
    out = np.zeros((2, n))
    for _ in range(int(per_second * n / RATE)):
        hz = pitch[0] * (pitch[1] / pitch[0]) ** rng.random()
        seconds = length[0] * (length[1] / length[0]) ** rng.random()
        t = np.arange(int(seconds * 7 * RATE)) / RATE
        ring = np.sin(2 * np.pi * hz * t + rng.uniform(0, 6.28)) * 0.5 + rng.normal(size=t.size) * 0.5
        # A tenth of a millisecond to start, or each one is a click.
        wave = ring * np.exp(-t / seconds) * (1 - np.exp(-t / 1e-4)) * np.exp(rng.normal() * spread)
        at = (rng.integers(n) + np.arange(t.size)) % n
        side = rng.uniform(0.15, 0.85)
        out[0, at] += wave * np.cos(side * np.pi / 2)
        out[1, at] += wave * np.sin(side * np.pi / 2)
    return out


def hiss(rng, n, gain, both=0.35):
    """Noise that is partly the same on both ears."""
    own, same = rng.normal(size=(2, n)), rng.normal(size=n)
    x = filtered(own * np.sqrt(1 - both) + same * np.sqrt(both), gain)
    return x / rms(x)


def gusts(rng, n, db):
    """Slowly up and down, whole waves only."""
    t = np.arange(n) / n * 2 * np.pi
    x = sum(np.sin(t * k + rng.uniform(0, 6.28)) / np.sqrt(k) for k in (1, 2, 3, 5, 7))
    return 10 ** (x / 2.5 * db / 20)


def rain(rng, seconds=14):
    """Steady rain on open ground: one hears the drops."""
    n = whole(seconds)
    air = hiss(rng, n, lambda f: band(500, 7500)(f) * (f / 1000) ** -0.35)
    near = drops(rng, n, 900, (1500, 7000), (0.0008, 0.004), 0.8)
    puddles = drops(rng, n, 45, (700, 2200), (0.004, 0.012), 0.5)
    return (air + near / rms(near) * 0.75 + puddles / rms(puddles) * 0.22) * gusts(rng, n, 1.0)


def downpour(rng, seconds=17):
    """So many drops that they run into a roar."""
    n = whole(seconds)
    air = hiss(rng, n, lambda f: band(140, 6500)(f) * (f / 1000) ** -0.6)
    near = drops(rng, n, 2600, (900, 5500), (0.001, 0.005), 0.6)
    return (air + near / rms(near) * 0.45) * gusts(rng, n, 1.8)


def roof(rng, seconds=13):
    """From inside: drops drum on the roof, the rest comes in dull."""
    n = whole(seconds)
    outside = hiss(rng, n, lambda f: band(120, 700, 1)(f) * (f / 1000) ** -0.3, both=0.6)
    drum = filtered(drops(rng, n, 420, (180, 1100), (0.004, 0.014), 0.7), band(120, 2200, 1))
    return (outside * 0.8 + drum / rms(drum)) * gusts(rng, n, 1.2)


# --- Thunder ---

def channel(rng):
    """Points along a flash: from the ground up into the cloud, then a few kilometers through it. Crooked all the way."""
    step = 4.0
    up, along = rng.uniform(1500, 2500), rng.uniform(2500, 5000)
    side = rng.uniform(0, 2 * np.pi)
    aims = [np.array([0.0, 0.0, 1.0])] * int(up / step)
    aims += [np.array([np.cos(side), np.sin(side), 0.12])] * int(along / step)
    way, points = np.array([0.0, 0.0, 1.0]), [np.zeros(3)]
    bend = np.zeros(3)
    for aim in aims:
        bend = bend * 0.97 + rng.normal(size=3) * 0.075  # large bends
        way = way * 0.6 + aim * 0.25 + bend * 0.35 + rng.normal(size=3) * 0.28  # and small ones
        way /= np.linalg.norm(way)
        points.append(points[-1] + way * step)
    return np.array(points)


def thunder(rng, distance, seconds):
    n = int(seconds * RATE)
    points = channel(rng)
    middle, along = (points[1:] + points[:-1]) / 2, np.diff(points, axis=0)
    ear = np.array([distance * np.cos(0.4), distance * np.sin(0.4), 1.5])
    way = ear - middle
    far = np.linalg.norm(way, axis=1)
    # A stretch of channel is loudest to its side.
    across = 1 - (np.sum(way * along, axis=1) / far / np.linalg.norm(along, axis=1)) ** 2
    loud = (0.08 + across**2) / far * np.exp(rng.normal(size=far.size) * 0.45)
    loud[int(far.size * 0.45):] *= 0.7
    first = far.min()
    width = 0.0035 * np.exp(rng.normal(size=far.size) * 0.4)  # length of the pressure wave, in seconds

    f = np.maximum(np.fft.rfftfreq(2 * n, 1 / RATE), 1.0)
    spectrum = np.zeros(f.size, complex)
    farness = np.quantile(far, np.linspace(0, 1, 13))
    for near_edge, far_edge in zip(farness[:-1], farness[1:]):
        for thin, thick in ((0, 0.003), (0.003, 0.0045), (0.0045, 1)):
            here = (far >= near_edge) & (far <= far_edge) & (width >= thin) & (width < thick)
            if not here.any():
                continue
            pulses = np.zeros(2 * n)
            # The stroke, and weaker ones through the same channel.
            for late, share in ((0.0, 1.0), (0.045, 0.45), (0.11, 0.3)):
                at = ((far[here] - first) / SOUND + 0.02 + late) * RATE
                ok = at < n
                np.add.at(pulses, at[ok].astype(int), loud[here][ok] * share)
            t = width[here].mean() * (1 + distance / 6000)
            # An N: up at once, down through zero, up again.
            x = np.arange(int(t * RATE)) / (t * RATE)
            wave = np.fft.rfft((1 - 2 * x) * (1 - np.exp(-x * 40)) * (1 - np.exp((x - 1) * 40)), 2 * n)
            # Air takes about 5 dB per kilometer from 1000 Hz, and far more from what is higher.
            air = 10 ** (-5.0 * (f / 1000) ** 1.4 * far[here].mean() / 1000 / 20)
            spectrum += np.fft.rfft(pulses) * wave * air
    direct = np.fft.irfft(spectrum)[:n]

    # Hills, clouds and layers of air throw it back for seconds, duller each time.
    t = np.arange(n) / RATE
    tail = np.zeros(n)
    for low, high, fade in ((25, 90, 3.6), (90, 300, 2.4), (300, 1200, 1.1)):
        noise = filtered(rng.normal(size=n), band(low, high))
        lumps = np.interp(t, np.arange(0, seconds + 1, 0.35), rng.uniform(0.15, 1.0, int((seconds + 1) / 0.35) + 1))
        tail += noise / rms(noise) * np.exp(-t / fade) * lumps * (1 - np.exp(-t / 0.15))
    echo = np.fft.irfft(np.fft.rfft(direct, 2 * n) * np.fft.rfft(tail, 2 * n))[:n]
    x = direct + echo * rms(direct) / rms(echo) * np.interp(distance, [800, 8000], [0.45, 1.1])

    # Most of it lies so low that small speakers would play nothing at all, so what is higher is lifted.
    x = filtered(np.pad(x, (0, n)), lambda f: band(45, 20000)(f) * (np.clip(f, 60, 2500) / 60) ** 0.6)[:n]
    # Ears turn down what is loud and up what is quiet. So does this, or only the first clap would be left.
    level = np.sqrt(np.maximum(filtered(np.pad(x**2, (0, n)), lambda f: 1 / (1 + (f / 2.5) ** 2))[:n], 0)) + rms(x) * 0.05
    x = x / level**0.45
    x = np.tanh(x / np.quantile(np.abs(x), 0.9995) * 1.3)
    x *= np.minimum(1, (seconds - t) / (seconds * 0.35)) ** 1.5
    return x[None, :]


def save(name, x, peak_db=None, rms_db=None, quality=5):
    x = x * (10 ** (peak_db / 20) / np.abs(x).max() if rms_db is None else 10 ** (rms_db / 20) / rms(x))
    # What still sticks out of the rain is rounded off.
    x = np.where(np.abs(x) > 0.6, np.sign(x) * (0.6 + 0.35 * np.tanh((np.abs(x) - 0.6) / 0.35)), x)
    OUT.mkdir(exist_ok=True)
    subprocess.run(
        ["ffmpeg", "-y", "-loglevel", "error", "-f", "f32le", "-ar", str(RATE), "-ac", str(len(x)), "-i", "-",
         "-map_metadata", "-1", "-fflags", "+bitexact", "-flags:a", "+bitexact",
         "-c:a", "libvorbis", "-q:a", str(quality), str(OUT / f"{name}.ogg")],
        input=x.T.astype("<f4").tobytes(), check=True)
    print(f"{name:16} {x.shape[1] / RATE:5.1f} s   rms {20 * np.log10(rms(x)):6.1f} dB   peak {20 * np.log10(np.abs(x).max()):5.1f} dB")


def make(job):
    kind, name, seed, *rest = job
    rng = np.random.default_rng(seed)
    if kind == "thunder":
        save(name, thunder(rng, *rest), peak_db=-1, quality=4)
    else:
        save(name, {"rain": rain, "downpour": downpour, "roof": roof}[kind](rng), rms_db=rest[0])


# Three distances, as weatherglass_sound.gd expects them.
JOBS = [("rain", "rain", 1, -22), ("downpour", "downpour", 2, -20), ("roof", "roof", 3, -22)] + [
    ("thunder", f"thunder_{name}_{i + 1}", seed + i, distance, seconds)
    for name, distance, seconds, seed in (("near", 350, 11, 11), ("middle", 1800, 14, 21), ("far", 5000, 16, 31))
    for i in range(3)]

if __name__ == "__main__":
    with multiprocessing.Pool(min(6, multiprocessing.cpu_count())) as pool:
        pool.map(make, JOBS, chunksize=1)
