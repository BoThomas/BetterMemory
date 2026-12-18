"""Measure the two known frequencies in the actual AAC exports."""
import array
import math
import subprocess


def audio(name):
    samples = subprocess.check_output([
        'ffmpeg', '-v', 'error', '-i', '.build/' + name + '.mp4',
        '-ac', '1', '-ar', '8000', '-f', 'f32le', '-',
    ])
    return array.array('f', samples)


def amplitude(samples, hz, start):
    block = samples[round(start * 8000):round(start * 8000) + 800]
    assert len(block) == 800
    components = [
        sum(f(2 * math.pi * i * hz / 8000) * v for i, v in enumerate(block))
        for f in [math.sin, math.cos]
    ]
    return 2 * math.hypot(*components) / len(block)


mixed = audio('mix')
music = amplitude(mixed, 440, 0.4)
video = amplitude(mixed, 880, 1.8)
assert music > 0.05 and video > 0.1
assert 0.21 < amplitude(mixed, 440, 1.8) / music < 0.29
assert amplitude(mixed, 440, 2.8) > 0.9 * music
assert amplitude(mixed, 880, 0.8) < 0.01
assert 0 < amplitude(mixed, 880, 1.1) < video * 0.5
assert 0 < amplitude(mixed, 880, 2.6) < video * 0.5
assert amplitude(audio('solo'), 880, 1.8) > amplitude(audio('raw'), 880, 1.8) * 3
# The trimmed song loops at one second without the silent head or tail.
for i in range(36):
    assert amplitude(mixed, 440, i / 10) > music * 0.15
print('Passed soundtrack trim, ducking, fades and normalization checks')
