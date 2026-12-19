"""Five neutral patches at 3%, 18%, 46%, 83% and 400% of diffuse white."""
from array import array
import subprocess


def encode(name, pixels, fmt, options):
    subprocess.run([
        'ffmpeg', '-v', 'error', '-y', '-f', 'rawvideo', '-s', '320x360',
        '-pix_fmt', fmt, '-i', '-', *options, '.build/' + name,
    ], input=pixels, check=True)


row = b''.join(bytes([x] * 3) * 64 for x in [48, 118, 181, 235, 255])
encode('patches.png', row * 360, 'rgb24', ['-frames:v', '1'])

# Limited-range Y' codes for BT.709, HLG (1000 nit display), and PQ.
# The two HDR curves use 203 nits as diffuse white.
for transfer, curve, codes in [
    ('bt709', 1, [176, 422, 656, 863, 940]),
    ('arib-std-b67', 18, [245, 446, 605, 694, 912]),
    ('smpte2084', 16, [294, 424, 503, 556, 703]),
]:
    y = array('H', [v for v in codes for _ in range(64)]) * 360
    uv = array('H', [512]) * (320 * 180)
    hdr = transfer != 'bt709'
    primaries = matrix = 9 if hdr else 1
    encode(transfer + '.mov', (y + uv).tobytes() * 25, 'yuv420p10le', [
        '-c:v', 'libx265', '-x265-params', f'log-level=error:pools=2:colorprim={primaries}:transfer={curve}:colormatrix={matrix}', '-tag:v', 'hvc1',
        '-color_primaries', 'bt2020' if hdr else 'bt709', '-color_trc', transfer,
        '-colorspace', 'bt2020nc' if hdr else 'bt709',
    ])
