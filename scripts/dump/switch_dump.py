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
                            key_generation=hdr[0x206], rights=hdr[0x230:0x240].hex(),
                            section_types=[hdr[0x400 + 512 * i + 2] for i in range(4)],
                            header=hdr))
    return records


def program_ncas(records, title):
    """Every Program NCA of one title id (a base game, or an update that keeps the base title id).

    An update NSP's Program NCA can carry the base title id, so a container may hold two: the base and the update.
    Naming one title is a filter; leaving it out keeps them all, and each one is reported and extracted on its own.
    """
    programs = [r for r in records if r['content_type'] == 0]
    if title:
        programs = [r for r in programs if r['title_id'].upper() == title.upper()]
    require(programs, f'no Program NCA for {title or "this container"}')
    return programs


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


def index_romfs(path):
    """[(path, offset, size)] of every file in a RomFS image; same walk as MacNativeGames' extract_romfs.py."""
    with path.open('rb') as f:
        length = path.stat().st_size
        h = struct.unpack('<10Q', read_at(f, 0, 80))
        require(h[0] == 80, 'RomFS header')
        for off, size in ((h[1], h[2]), (h[3], h[4]), (h[5], h[6]), (h[7], h[8])):
            require(off + size <= length, 'RomFS table bounds')
        dirs, entries, files, seen_dirs, seen_files, paths = (read_at(f, h[3], h[4]), read_at(f, h[7], h[8]),
                                                            [], set(), set(), set())
        todo = [(0, '')]
        while todo:
            off, parent = todo.pop()
            require(off not in seen_dirs and off + 24 <= len(dirs), 'invalid or cyclic RomFS directory')
            seen_dirs.add(off)
            _, sibling, child, entry, _, n = struct.unpack_from('<6I', dirs, off)
            part = dirs[off + 24:off + 24 + n].decode('utf-8')
            require(part not in ('.', '..') and '/' not in part and '\\' not in part, 'unsafe RomFS name')
            prefix = parent + part + '/' if part else parent
            if sibling != 0xffffffff:
                todo.append((sibling, parent))
            if child != 0xffffffff:
                todo.append((child, prefix))
            while entry != 0xffffffff:
                require(entry not in seen_files and entry + 32 <= len(entries), 'invalid or cyclic RomFS file')
                seen_files.add(entry)
                _, next_entry, data, size, _, n = struct.unpack_from('<IIQQII', entries, entry)
                name = entries[entry + 32:entry + 32 + n].decode('utf-8')
                require(name and '/' not in name and '\\' not in name, 'unsafe RomFS file name')
                filename = prefix + name
                require(filename not in paths and h[9] + data + size <= length, 'duplicate or out-of-bounds RomFS file')
                paths.add(filename)
                files.append((filename, h[9] + data, size))
                entry = next_entry
    return sorted(files, key=lambda item: item[0])


def extract_romfs(section, out_dir):
    """IVFC section (RomFS): verify the six hash levels and write romfs.bin plus the index.json the build reads."""
    fs = section.fs
    require(fs[2] == 0 and fs[4] == 3, 'section is not an AES-CTR RomFS')
    require(fs[8:12] == b'IVFC', 'section has no IVFC layout')
    levels = [struct.unpack_from('<QQII', fs, 0x18 + j * 24) for j in range(6)]
    parent = fs[0xc8:0xe8]
    counts = []
    out_dir.mkdir(parents=True, exist_ok=True)
    out_file = out_dir / 'romfs.bin'
    digest = hashlib.sha256()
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
                    digest.update(chunk)
            counts.append(index)
            if captured is not None:
                parent = bytes(captured)
    files = index_romfs(out_file)
    manifest = dict(status='pass', source='extracted from the NCA with every IVFC level verified',
                    romfs_size=levels[5][1], romfs_sha256=digest.hexdigest(),
                    files=[dict(path=path, offset=offset, size=size) for path, offset, size in files])
    (out_dir / 'index.json').write_text(json.dumps(manifest) + '\n', encoding='utf-8')
    return dict(levels=counts, size=levels[5][1], sha256=digest.hexdigest(), files=len(files))


def key_candidates(hdr, keys, tickets, title_keys):
    """Candidate title keys for one NCA, best first.

    First the key its own header names: its key area (not rights-managed) or the common ticket of its rights id.
    Then title.keys' entry for that rights id, then any title.keys entry of the same title id (a repack can carry
    another key generation's name), then the key area's own slot 2 (some repacks fill it even when rights-managed),
    then every common ticket key under every titlekek the keys file has. The section's own hash is the judge.
    """
    out = []

    def add(k):
        if len(k) == 16 and k not in out:
            out.append(k)

    try:
        add(nca_ctr_key(hdr, keys, tickets))
    except SystemExit:
        pass
    rights = hdr[0x230:0x240]
    add(title_keys.get(rights, b''))
    title_id = hdr[0x210:0x218]
    for rid, key in title_keys.items():
        if rid[:8] == title_id:
            add(key)
    for name, kek in keys.items():
        if name.startswith('key_area_key_application_') and len(kek) == 16:
            add(decrypt(kek, modes.ECB(), hdr[0x300:0x340])[32:48])
    for encrypted in tickets.values():
        for name, kek in keys.items():
            if name.startswith('titlekek_') and len(kek) == 16:
                add(decrypt(kek, modes.ECB(), encrypted))
    add(bytes(16))   # a repack re-encrypted with a zero title key ("standard crypto" with no key area)
    return out


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('dump', type=Path, help='an NSP or XCI file')
    ap.add_argument('--keys', type=Path, required=True, help='prod.keys of the dumping console')
    ap.add_argument('--title-keys', type=Path, help='title.keys of the same console, for personalized tickets')
    ap.add_argument('--title', help='title id of the Program NCA to read (default: every one)')
    ap.add_argument('--exefs', type=Path, help='write the ExeFS here (one folder per Program NCA when there are several)')
    ap.add_argument('--romfs', type=Path, help='write romfs.bin and index.json into this folder')
    ap.add_argument('--expected', type=Path, help='expected-*.json to compare the ExeFS hashes against')
    args = ap.parse_args()

    keys = load_keys(args.keys)
    title_keys = load_keys(args.title_keys) if args.title_keys else {}
    size = args.dump.stat().st_size
    report = dict(source=args.dump.name, size=size, programs=[])
    expected = json.loads(args.expected.read_text()) if args.expected else None
    errors = []
    with args.dump.open('rb') as f:
        report['container'], entries = container_entries(f, size)
        report['entries'] = [dict(name=n, offset=o, size=s) for n, o, s in entries]
        tickets = common_tickets(f, entries)
        report['tickets'] = sorted(rights.hex() for rights in tickets)
        try:
            records = nca_inventory(f, entries, keys)
        except SystemExit as e:   # a report with the container listing is worth more than the failure alone
            records = []
            report['nca_error'] = str(e).removeprefix('switch_dump: ')
        report['ncas'] = [{k: v for k, v in r.items() if k != 'header'} for r in records]
        print(f'switch_dump: container {report["container"]}, {len(entries)} entries, '
              f'{len(tickets)} common ticket(s), {len(records)} NCA(s), {len(title_keys)} title key(s)',
              file=sys.stderr)
        for name, offset, length in entries:
            print(f'switch_dump: entry {name} {length} bytes', file=sys.stderr)
        for r in records:
            print(f'switch_dump: nca {r["title_id"]} type {r["content_type"]} keygen {r["key_generation"]} '
                  f'rights {r["rights"].rstrip("0") or "none"} '
                  f'titlekey {"yes" if bytes.fromhex(r["rights"]) in title_keys else "no"} '
                  f'sections {r["section_types"]} {r["size"]} bytes', file=sys.stderr)
        try:
            chosen = program_ncas(records, args.title)
        except SystemExit as e:
            chosen = []
            errors.append(str(e).removeprefix('switch_dump: '))
        single = len(chosen) == 1
        for n, record in enumerate(chosen):
            hdr = record['header']
            entry = {k: v for k, v in record.items() if k != 'header'}
            try:
                candidates = key_candidates(hdr, keys, tickets, title_keys)
                if not candidates:
                    raise SystemExit(f'no ticket key and no title key for this rights-managed NCA '
                                     f'(rights {record["rights"]}, keygen {record["key_generation"]})')
                last = None
                for ctr_key in candidates:
                    try:
                        if args.exefs:
                            out_dir = args.exefs if single else \
                                args.exefs.parent / f'{args.exefs.name}-{record["title_id"]}-{n}'
                            for i in range(4):
                                start, _ = struct.unpack_from('<II', hdr, 0x240 + 16 * i)
                                if start and hdr[0x400 + 512 * i + 2] == 1:
                                    entry['exefs_dir'] = out_dir.as_posix()
                                    entry['exefs'] = extract_exefs(Section(f, record, hdr, ctr_key, i), out_dir)
                                    break
                        if args.romfs:
                            out_dir = args.romfs if single else \
                                args.romfs.with_name(f'{args.romfs.name}-{record["title_id"]}-{n}')
                            for i in range(4):
                                start, _ = struct.unpack_from('<II', hdr, 0x240 + 16 * i)
                                if start and hdr[0x400 + 512 * i + 2] == 0:
                                    entry['romfs_dir'] = out_dir.as_posix()
                                    entry['romfs'] = extract_romfs(Section(f, record, hdr, ctr_key, i), out_dir)
                                    break
                        entry['key_candidates'] = len(candidates)
                        last = None
                        break
                    except SystemExit as e:
                        last = e
                        entry.pop('exefs', None)
                        entry.pop('romfs', None)
                if last is not None:
                    raise last
            except SystemExit as e:
                entry['error'] = str(e).removeprefix('switch_dump: ')
                errors.append(f'{record["title_id"]}: {entry["error"]}')
            if expected and 'exefs' in entry:
                entry['expected'] = expected.get('display_version')
                entry['matches'] = {name: entry['exefs'].get(name, {}).get('sha256') == sha
                                    for name, sha in expected['exefs_sha256'].items()}
                entry['all_match'] = all(entry['matches'].values())
            report['programs'].append(entry)
    print(json.dumps(report, indent=2))
    if errors:
        print('switch_dump: ' + '; '.join(errors), file=sys.stderr)
        return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
