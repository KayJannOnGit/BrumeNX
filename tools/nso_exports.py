#!/usr/bin/env python3
# Print the symbols an NSO exports (defined GLOBAL/WEAK entries of its .dynsym), one per line, sorted.
#   python3 -I nso_exports.py <file.nso>
import struct, sys


def lz4_block(src, out_size):
    dst = bytearray()
    i = 0
    n = len(src)
    while i < n:
        tok = src[i]; i += 1
        lit = tok >> 4
        if lit == 15:
            while True:
                b = src[i]; i += 1; lit += b
                if b != 255:
                    break
        dst += src[i:i + lit]; i += lit
        if i >= n:
            break
        off = src[i] | (src[i + 1] << 8); i += 2
        ml = tok & 15
        if ml == 15:
            while True:
                b = src[i]; i += 1; ml += b
                if b != 255:
                    break
        ml += 4
        start = len(dst) - off
        for k in range(ml):
            dst.append(dst[start + k])
    assert len(dst) == out_size, (len(dst), out_size)
    return bytes(dst)


def main(path):
    d = open(path, 'rb').read()
    assert d[:4] == b'NSO0', 'not an NSO'
    flags = struct.unpack_from('<I', d, 0xC)[0]
    segs = []
    for k in range(3):
        foff, moff, size, _ = struct.unpack_from('<IIII', d, 0x10 + 0x10 * k)
        fsize = struct.unpack_from('<I', d, 0x60 + 4 * k)[0]
        raw = d[foff:foff + fsize]
        segs.append(lz4_block(raw, size) if flags & (1 << k) else raw)
    # the module image in memory (text, ro, data at their memory offsets), then MOD0 -> .dynamic
    moffs = [struct.unpack_from('<I', d, 0x14 + 0x10 * k)[0] for k in range(3)]
    img = bytearray(moffs[2] + len(segs[2]))
    for k in range(3):
        img[moffs[k]:moffs[k] + len(segs[k])] = segs[k]
    mod0 = struct.unpack_from('<I', img, 4)[0]
    assert img[mod0:mod0 + 4] == b'MOD0', 'no MOD0'
    dyn = mod0 + struct.unpack_from('<i', img, mod0 + 4)[0]
    tags = {}
    while True:
        tag, val = struct.unpack_from('<qQ', img, dyn)
        dyn += 16
        if tag == 0:
            break
        tags.setdefault(tag, val)
    symtab, strtab_off, strsz = tags[6], tags[5], tags[10]
    if 4 in tags:                                   # DT_HASH: nchain = number of symbols
        nsym = struct.unpack_from('<I', img, tags[4] + 4)[0]
    else:                                           # .dynsym sits right before .dynstr
        assert strtab_off > symtab
        nsym = (strtab_off - symtab) // 24
    strtab = bytes(img[strtab_off:strtab_off + strsz])
    names = set()
    for p in range(symtab, symtab + 24 * nsym, 24):
        st_name, st_info, _, st_shndx, _, _ = struct.unpack_from('<IBBHQQ', img, p)
        bind = st_info >> 4
        if st_shndx == 0 or bind not in (1, 2) or st_name == 0:
            continue
        e = strtab.index(b'\0', st_name)
        names.add(strtab[st_name:e].decode())
    for s in sorted(names):
        print(s)


if __name__ == '__main__':
    main(sys.argv[1])
