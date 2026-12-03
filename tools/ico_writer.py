"""Write a multi-resolution .ico that .NET Framework can actually load.

Windows accepts PNG-compressed frames at every size, and Pillow's own ICO
writer emits them by default.  System.Drawing.Icon cannot parse them: loading
by size returns the wrong frame and ToBitmap() then throws
"Requested range extends past the end of the array".  Every frame below 256 px
is therefore written as a 32bpp bottom-up bitmap with a real AND mask; only
the 256 px frame stays PNG, where the shell uses it and .NET never looks.

Usage:
    from ico_writer import write_ico
    frames = [master.resize((s, s), Image.LANCZOS) for s in SIZES]
    write_ico(frames, "Assets/App.ico")

Verify after writing, from PowerShell:
    foreach ($s in 16,20,24,32,40,48,64,128) {
        $fs = [IO.File]::OpenRead($ico); $icon = [Drawing.Icon]::new($fs, [Drawing.Size]::new($s,$s))
        $bmp = $icon.ToBitmap(); "$s $($bmp.PixelFormat) $($bmp.GetPixel(0,0).A)"   # 32bppArgb, corner 0
    }
    # .NET never selects the 256 frame (it falls back to 128), so request <=128.
"""

import io
import struct


def bmp_frame(image):
    """One ICO frame as a 32bpp bottom-up bitmap plus its AND mask."""
    width, height = image.size
    header = struct.pack(
        "<IiiHHIIiiII",
        40,          # biSize
        width,
        height * 2,  # XOR image + AND mask
        1,           # biPlanes
        32,          # biBitCount
        0, 0, 0, 0, 0, 0)

    pixels = image.tobytes("raw", "BGRA")
    stride = width * 4
    rows = [pixels[y * stride:(y + 1) * stride] for y in range(height - 1, -1, -1)]

    mask_stride = ((width + 31) // 32) * 4
    alpha = image.getchannel("A").tobytes()
    mask_rows = []
    for y in range(height - 1, -1, -1):
        bits = bytearray(mask_stride)
        for x in range(width):
            if alpha[y * width + x] == 0:
                bits[x >> 3] |= 0x80 >> (x & 7)
        mask_rows.append(bytes(bits))

    return header + b"".join(rows) + b"".join(mask_rows)


def write_ico(images, path):
    """Write the frames as an .ico: bitmaps below 256px, PNG at 256px."""
    images = sorted(images, key=lambda im: im.size[0])
    payloads = []
    for image in images:
        if image.size[0] >= 256:
            buffer = io.BytesIO()
            image.save(buffer, format="PNG", optimize=True)
            payloads.append(buffer.getvalue())
        else:
            payloads.append(bmp_frame(image))

    offset = 6 + 16 * len(images)
    directory = b""
    for image, payload in zip(images, payloads):
        width, height = image.size
        directory += struct.pack(
            "<BBBBHHII",
            width if width < 256 else 0,   # 0 means 256
            height if height < 256 else 0,
            0,                              # colour count (0 for 32bpp)
            0,                              # reserved
            1,                              # planes
            32,                             # bit count
            len(payload),
            offset)
        offset += len(payload)

    with open(path, "wb") as handle:
        handle.write(struct.pack("<HHH", 0, 1, len(images)))
        handle.write(directory)
        for payload in payloads:
            handle.write(payload)
