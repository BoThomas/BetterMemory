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
assert amplitude(audio('solo'), 880, 1.8) > amplitude(audio('tone'), 880, 1.2) * 3
# The trimmed song loops at one second without the silent head or tail.
for i in range(36):
    assert amplitude(mixed, 440, i / 10) > music * 0.15
print('Passed soundtrack trim, ducking, fades and normalization checks')

# Two four-second songs (the first trimmed) crossfade for 1.2 s, then loop.
fades = audio('fades')
base = amplitude(fades, 440, 1)
assert base > 0.1
for offset, outgoing, incoming in [(2.8, 440, 660), (5.6, 660, 440)]:
    assert amplitude(fades, incoming, offset - 0.1) < base * 0.02
    assert amplitude(fades, outgoing, offset + 1.2) < base * 0.02
    for i in range(12):
        start = offset + i / 10
        a = amplitude(fades, outgoing, start) / base
        b = amplitude(fades, incoming, start) / base
        angle = math.pi / 2 * (i + 0.5) / 12
        assert abs(a - math.cos(angle)) < 0.06 and abs(b - math.sin(angle)) < 0.06

# The picture fades from 6.9 to 8.0 seconds. Music continues until 8.3 seconds.
pixels = subprocess.check_output([
    'ffmpeg', '-v', 'error', '-ss', '6.9', '-i', '.build/fades.mp4',
    '-vf', 'scale=64:36', '-pix_fmt', 'rgb24', '-f', 'rawvideo', '-',
])
stride = 64 * 36 * 3
levels = [sum(pixels[k:k + stride]) / stride for k in range(0, len(pixels), stride)]
assert len(levels) == 42 and levels[0] > 80
assert levels[0] * 0.3 < levels[16] < levels[0] * 0.7
assert levels[30] > 1 and max(levels[33:]) < 1
assert 0 < amplitude(fades, 440, 8.2) < amplitude(fades, 440, 8.0) < base * 0.25
print('Passed crossfade, loop, fade-to-black and music tail checks')

final_video = audio("finalVideo")
assert amplitude(final_video, 880, 0.8) > 0.1
assert amplitude(final_video, 880, 1.6) < 0.002
assert amplitude(final_video, 440, 1.6) > 0.003
print('Passed final video audio cutoff check')

# A five-second photo is extended for an eight-second fade plus two seconds on black.
extended = audio("extended")
assert abs(len(extended) / 8000 - 15) < 0.05
frames = subprocess.check_output([
    "ffmpeg", "-v", "error", "-ss", "5", "-i", ".build/extended.mp4",
    "-vf", "fps=1,scale=64:36", "-pix_fmt", "rgb24", "-f", "rawvideo", "-",
])
levels = [sum(frames[k:k + stride]) / stride for k in range(0, len(frames), stride)]
assert len(levels) == 10 and levels[0] > 80 and levels[7] > 0.1
assert all(a > b for a, b in zip(levels[:8], levels[1:9])) and max(levels[8:]) < 1
assert max(amplitude(extended, hz, 14) for hz in [440, 660]) > 0.003
print("Passed extended final photo and music tail check")
