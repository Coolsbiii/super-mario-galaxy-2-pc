#!/usr/bin/env python3
"""Read a Nintendo Switch dump (NSP or XCI) in place: list its NCAs, pull out one game's ExeFS, its RomFS.

The container, NCA and IVFC layouts follow MacNativeGames' extractors (MIT, tools/vendor/macnativegames,
https://github.com/ly05010419/MacNativeGames at b75be8cf), with the game-specific pins removed so that a dump of
any version can be read, hashed and identified before the build refuses it. Keys are read from a prod.keys file
of the player's own console; no key value is printed. Nothing here writes game files into the repository.
"""
import argparse
import hashlib
import io
import json
import struct
import sys
from pathlib import Path

from cryptography.hazmat.primitives.ciphers import Cipher, algorithms, modes

MAX_READ = 64 << 20          # one read: a header, a hash table or a chunk of a section
CHUNK = 8 << 20              # IVFC streaming chunk; a multiple of every IVFC block size in use
MAX_ENTRIES = 4096


def require(condition, message):
    if not condition:
        raise SystemExit(f'switch_dump: {message}')


def decrypt(key, mode, data):
    ctx = Cipher(algorithms.AES(key), mode).decryptor()
    return ctx.update(data) + ctx.finalize()


def read_at(f, offset, length):
    require(0 <= offset and 0 <= length <= MAX_READ, 'invalid or oversized read')
    f.seek(offset)
    data = f.read(length)
    require(len(data) == length, 'truncated input')
    return data


def partition_entries(f, offset, bound, magic=b'PFS0', stride=24):
    """Read a bounded PFS0/HFS0 table without loading its file payloads."""
    require(bound >= 16, 'truncated partition header')
    hdr = read_at(f, offset, 16)
    require(hdr[:4] == magic, f'expected {magic.decode()}')
    count, strings_size = struct.unpack_from('<II', hdr, 4)
    require(count <= MAX_ENTRIES and strings_size <= 1024 * 1024, 'invalid partition table')
    size = 16 + count * stride + strings_size
    require(size <= bound, 'partition table out of bounds')
    raw = read_at(f, offset, size)
    strings = raw[16 + count * stride:]
    entries = []
    names = set()
    for i in range(count):
        off, length, nameoff = struct.unpack_from('<QQI', raw, 16 + i * stride)
        require(nameoff < len(strings), 'invalid partition filename offset')
        end = strings.find(b'\0', nameoff)
        require(end >= 0, 'unterminated partition filename')
        name = strings[nameoff:end].decode('utf-8')
        require(name not in ('', '.', '..') and '/' not in name and '\\' not in name, 'unsafe partition filename')
        require(name not in names, 'duplicate partition filename')
        names.add(name)
        entries.append((name, offset + size + off, length))
    end = offset + size
    for _, start, length in sorted(entries, key=lambda e: e[1]):
        require(start >= end, 'overlapping partition entries')
        end = start + length
    return entries


def container_entries(f, size):
    if read_at(f, 0, 4) == b'PFS0':
        return 'nsp', partition_entries(f, 0, size)
    require(size >= 0x138 and read_at(f, 0x100, 4) == b'HEAD', 'expected an XCI or NSP (PFS0) game file')
    root = struct.unpack('<Q', read_at(f, 0x130, 8))[0]
    partitions = partition_entries(f, root, size - root, b'HFS0', 64)
    secure = [e for e in partitions if e[0] == 'secure']
    require(len(secure) == 1, 'expected one XCI secure partition')
    return 'xci', partition_entries(f, secure[0][1], secure[0][2])


def load_keys(path):
    keys = {}
    for number, line in enumerate(path.read_text().splitlines(), 1):
        line = line.split('#', 1)[0].strip()
        if '=' in line:
            name, value = line.split('=', 1)
            try:
                keys[name.strip().lower()] = bytes.fromhex(value.strip())
            except ValueError:
                raise SystemExit(f'switch_dump: invalid key encoding at line {number}') from None
    return keys


def common_tickets(f, entries):
    """Common (non-personalized) ticket keys from an NSP, kept in memory only; rights id -> title key."""
    tickets = {}
    bodies = {0x10000: 0x240, 0x10001: 0x140, 0x10002: 0x80,
              0x10003: 0x240, 0x10004: 0x140, 0x10005: 0x80}
    for name, offset, size in entries:
        if not name.lower().endswith('.tik'):
            continue
        require(size >= 4, 'truncated NSP ticket')
        sig = struct.unpack('<I', read_at(f, offset, 4))[0]
        require(sig in bodies, 'unsupported NSP ticket signature type')
        body = bodies[sig]
        require(size >= body + 0x180, 'truncated NSP ticket body')
        data = read_at(f, offset + body, 0x180)
        require(data[0x141] == 0, 'personalized NSP tickets are unsupported; a common ticket is required')
        rights, key = data[0x160:0x170], data[0x40:0x50]
        require(rights not in tickets or tickets[rights] == key, 'conflicting NSP tickets')
        tickets[rights] = key
    return tickets


def read_nca_header(f, offset, size, keys):
    require(size >= 0xc00, 'truncated NCA header')
    require('header_key' in keys, 'missing header_key in the keys file')
    raw = read_at(f, offset, 0xc00)
    hdr = b''.join(decrypt(keys['header_key'], modes.XTS(i.to_bytes(16, 'big')),
                           raw[i * 512:(i + 1) * 512]) for i in range(6))
    require(hdr[0x200:0x204] == b'NCA3', 'expected NCA3 (check the keys file and the game file)')
    require(struct.unpack_from('<Q', hdr, 0x208)[0] == size, 'NCA size does not match the container entry')
    for i in range(4):
        start, end = struct.unpack_from('<II', hdr, 0x240 + i * 16)
        require((start == end == 0) or 0xc00 <= start * 512 < end * 512 <= size, 'NCA section out of bounds')
    return hdr


def nca_ctr_key(hdr, keys, tickets):
    generation = max(max(hdr[0x206], hdr[0x220]) - 1, 0)
    rights = hdr[0x230:0x240]
    if rights != bytes(16):
        require(rights in tickets, 'no common ticket for a rights-managed NCA in this container')
        keyname = f'titlekek_{generation:02x}'
        require(keyname in keys, f'missing {keyname} in the keys file')
        return decrypt(keys[keyname], modes.ECB(), tickets[rights])
    require(hdr[0x207] < 3, 'unsupported NCA key area')
    area = ('application', 'ocean', 'system')[hdr[0x207]]
    keyname = f'key_area_key_{area}_{generation:02x}'
    require(keyname in keys, f'missing {keyname} in the keys file')
    return decrypt(keys[keyname], modes.ECB(), hdr[0x300:0x340])[32:48]


def nca_inventory(f, entries, keys):
    records = []
    for name, offset, length in entries:
        if not name.lower().endswith('.nca'):
            continue
        hdr = read_nca_header(f, offset, length, keys)
        records.append(dict(name=name, offset=offset, size=length, content_type=hdr[0x205],
                            title_id=f'{struct.unpack_from("<Q", hdr, 0x210)[0]:016X}',
                            key_generation=hdr[0x206], section_types=[hdr[0x400 + 512 * i + 2] for i in range(4)],
                            header=hdr))
    return records


def pick_program(records, title):
    """The Program NCA of one title id (a base game or an update NSP); fail closed on 0 or several."""
    programs = [r for r in records if r['content_type'] == 0]
    if title:
        chosen = [r for r in programs if r['title_id'].upper() == title.upper()]
    else:
        chosen = programs
    require(len(chosen) == 1, f'expected one Program NCA for {title or "this container"}, found {len(chosen)}')
    return chosen[0]


class Section:
    """One NCA section: offset, size and a decrypted reader on the container file."""

    def __init__(self, f, record, hdr, ctr_key, index):
        start, end = struct.unpack_from('<II', hdr, 0x240 + index * 16)
        require(start != 0, f'section {index} is empty')
        self.fs = hdr[0x400 + 512 * index:0x600 + 512 * index]
        require(hashlib.sha256(self.fs).digest() == hdr[0x280 + 32 * index:0x2A0 + 32 * index],
                f'section {index} FS header hash mismatch')
        self.f, self.base, self.key = f, record['offset'], ctr_key
        self.start, self.size = start * 512, (end - start) * 512

    def read(self, relative, size):
        require(0 <= relative and relative + size <= self.size, 'section read out of bounds')
        absolute = self.start + relative
        aligned = absolute & ~15
        skip = absolute - aligned
        iv = self.fs[0x140:0x148][::-1] + (aligned // 16).to_bytes(8, 'big')
        data = read_at(self.f, self.base + aligned, size + skip)
        return decrypt(self.key, modes.CTR(iv), data)[skip:]


def extract_exefs(section, out_dir):
    """Hierarchical-SHA256 PFS0 section (ExeFS): verify every block, then write the files out."""
    fs = section.fs
    require(fs[2:4] == b'\x01\x02', 'section is not an ExeFS')
    require(fs[4] == 3, 'only AES-CTR ExeFS is supported')
    blocksize, levels = struct.unpack_from('<II', fs, 0x28)
    hashoff, hashsize, pfsoff, pfssize = struct.unpack_from('<QQQQ', fs, 0x30)
    require(levels == 2 and blocksize > 0 and pfssize <= 512 * 1024 * 1024, 'unsupported ExeFS hash layout')
    hashes = section.read(hashoff, hashsize)
    require(hashlib.sha256(hashes).digest() == fs[8:40], 'ExeFS hash-table mismatch')
    pfs = section.read(pfsoff, pfssize)
    for index, pos in enumerate(range(0, pfssize, blocksize)):
        expected = hashes[index * 32:(index + 1) * 32]
        require(hashlib.sha256(pfs[pos:pos + blocksize]).digest() == expected, f'ExeFS block hash mismatch: {index}')
    files = [(name, pfs[off:off + size]) for name, off, size in
             partition_entries(io.BytesIO(pfs), 0, len(pfs))]
    require(any(name == 'main.npdm' for name, _ in files), 'PFS0 is not an ExeFS')
    out_dir.mkdir(parents=True, exist_ok=True)
    out = {}
    for name, data in files:
        (out_dir / name).write_bytes(data)
        out[name] = dict(size=len(data), sha256=hashlib.sha256(data).hexdigest())
    return out


def extract_romfs(section, out_file):
    """IVFC section (RomFS): verify the six hash levels and stream the data level to out_file."""
    fs = section.fs
    require(fs[2] == 0 and fs[4] == 3, 'section is not an AES-CTR RomFS')
    require(fs[8:12] == b'IVFC', 'section has no IVFC layout')
    levels = [struct.unpack_from('<QQII', fs, 0x18 + j * 24) for j in range(6)]
    parent = fs[0xc8:0xe8]
    counts = []
    with out_file.open('wb') as image:
        for level, (offset, size, power, reserved) in enumerate(levels):
            require(12 <= power <= 24 and reserved == 0, 'IVFC block size')
            block = 1 << power
            require(len(parent) >= (size + block - 1) // block * 32, 'IVFC parent size')
            captured = bytearray() if level < 5 else None
            index = 0
            for pos in range(0, size, CHUNK):
                chunk = section.read(offset + pos, min(CHUNK, size - pos))
                for j in range(0, len(chunk), block):
                    payload = chunk[j:j + block]
                    require(hashlib.sha256(payload + bytes(block - len(payload))).digest()
                            == parent[index * 32:index * 32 + 32], f'IVFC level {level} block {index} failed')
                    index += 1
                if captured is not None:
                    captured.extend(chunk)
                else:
                    image.write(chunk)
            counts.append(index)
            if captured is not None:
                parent = bytes(captured)
    return dict(levels=counts, size=levels[5][1],
                sha256=hashlib.file_digest(out_file.open('rb'), 'sha256').hexdigest())


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('dump', type=Path, help='an NSP or XCI file')
    ap.add_argument('--keys', type=Path, required=True, help='prod.keys of the dumping console')
    ap.add_argument('--title', help='title id of the Program NCA to read (default: the only one)')
    ap.add_argument('--exefs', type=Path, help='write the ExeFS here')
    ap.add_argument('--romfs', type=Path, help='write the IVFC RomFS image here')
    ap.add_argument('--expected', type=Path, help='expected-*.json to compare the ExeFS hashes against')
    args = ap.parse_args()

    keys = load_keys(args.keys)
    report = dict(source=args.dump.name, size=args.dump.stat().st_size)
    with args.dump.open('rb') as f:
        report['container'], entries = container_entries(f, args.dump.stat().st_size)
        tickets = common_tickets(f, entries)
        records = nca_inventory(f, entries, keys)
        report['ncas'] = [{k: v for k, v in r.items() if k != 'header'} for r in records]
        record, hdr = pick_program(records, args.title)
        ctr_key = nca_ctr_key(hdr, keys, tickets)
        report['program'] = {k: v for k, v in record.items() if k != 'header'}
        if args.exefs:
            for i in range(4):
                start, _ = struct.unpack_from('<II', hdr, 0x240 + 16 * i)
                if start and hdr[0x400 + 512 * i + 2] == 1:
                    report['exefs'] = extract_exefs(Section(f, record, hdr, ctr_key, i), args.exefs)
                    break
        if args.romfs:
            for i in range(4):
                start, _ = struct.unpack_from('<II', hdr, 0x240 + 16 * i)
                if start and hdr[0x400 + 512 * i + 2] == 0:
                    report['romfs'] = extract_romfs(Section(f, record, hdr, ctr_key, i), args.romfs)
                    break
    if args.expected and 'exefs' in report:
        expected = json.loads(args.expected.read_text())
        report['expected'] = expected.get('display_version')
        report['matches'] = {name: report['exefs'].get(name, {}).get('sha256') == sha
                             for name, sha in expected['exefs_sha256'].items()}
        report['all_match'] = all(report['matches'].values())
    print(json.dumps(report, indent=2))


if __name__ == '__main__':
    sys.exit(main())
