"""Lossless PNG -> uncompressed TGA (24 or 32 bit, bottom-left origin) for delivered artwork, standard library only.
Usage: python tools/png2tga.py <in.png> <out.tga>. No resampling, no colour change; prints size, depth and SHA-256 of both files."""
import hashlib, struct, sys, zlib

def decode(path):
    data = open(path, "rb").read()
    assert data[:8] == b"\x89PNG\r\n\x1a\n"
    pos, idat, header = 8, b"", None
    while pos < len(data):
        length, kind = struct.unpack(">I4s", data[pos:pos + 8])
        body = data[pos + 8:pos + 8 + length]
        if kind == b"IHDR": header = struct.unpack(">IIBBBBB", body)
        elif kind == b"IDAT": idat += body
        pos += 12 + length
    width, height, depth, ctype, _, _, interlace = header
    assert depth == 8 and ctype in (2, 6) and interlace == 0, header
    channels = 3 if ctype == 2 else 4
    raw, stride = zlib.decompress(idat), width * channels
    rows, previous = [], bytearray(stride)
    for y in range(height):
        start = y * (stride + 1)
        ft, line = raw[start], bytearray(raw[start + 1:start + 1 + stride])
        for i in range(stride):
            a = line[i - channels] if i >= channels else 0
            b, c = previous[i], (previous[i - channels] if i >= channels else 0)
            if ft == 1: line[i] = (line[i] + a) & 255
            elif ft == 2: line[i] = (line[i] + b) & 255
            elif ft == 3: line[i] = (line[i] + ((a + b) >> 1)) & 255
            elif ft == 4:
                pa, pb, pc = abs(b - c), abs(a - c), abs(a + b - 2 * c)
                line[i] = (line[i] + (a if pa <= pb and pa <= pc else b if pb <= pc else c)) & 255
        rows.append(bytes(line))
        previous = line
    return width, height, channels, rows

def write(path, width, height, channels, rows):
    head = bytearray(18)
    head[2], head[12:14], head[14:16], head[16] = 2, struct.pack("<H", width), struct.pack("<H", height), channels * 8
    head[17] = 8 if channels == 4 else 0
    out = bytearray(head)
    for line in reversed(rows):                      # bottom-up
        for x in range(width):
            px = line[x * channels:(x + 1) * channels]
            out += bytes((px[2], px[1], px[0]) + ((px[3],) if channels == 4 else ()))
    open(path, "wb").write(bytes(out))

if __name__ == "__main__":
    w, h, c, rows = decode(sys.argv[1])
    write(sys.argv[2], w, h, c, rows)
    sha = lambda p: hashlib.sha256(open(p, "rb").read()).hexdigest()
    print(sys.argv[2], w, h, c * 8, "bit; png sha256", sha(sys.argv[1]), "tga sha256", sha(sys.argv[2]))
