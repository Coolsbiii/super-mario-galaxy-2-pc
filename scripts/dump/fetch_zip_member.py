#!/usr/bin/env python3
"""Pull one member out of a remote zip with HTTP range requests, without downloading the whole archive.

archive.org's zip-member endpoint streams the file from byte 0 and ignores Range, so it cannot be fetched in pieces;
the zip itself is a plain file that takes Range. This reads the archive's central directory through Range, finds the
member and fetches just its bytes, in parallel chunks when the server allows it. Only stored (uncompressed) members
are supported: that is how the dump archive stores its NSPs.

    python scripts/dump/fetch_zip_member.py <zip url> <name substring> <out file> [--connections 12]

Standard library only.
"""
import argparse
import os
import queue
import struct
import sys
import threading
import urllib.request
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
from fetch_parallel import UA, TIMEOUT, probe, fetch_chunk   # noqa: E402

TAIL = 1 << 20           # the end of the archive holds the central directory and its records
MAX_DIR = 32 << 20       # a central directory bigger than this is refused
CD_ENTRY = struct.Struct('<4sHHHHHHIIIHHHHHII')   # sig .. local header offset


def get_range(url: str, start: int, end: int) -> bytes:
    """Bytes [start, end] of url; end -1 reads from start to the end of the file."""
    last = str(end) if end >= 0 else ''
    for attempt in range(1, 4):
        try:
            req = urllib.request.Request(url, headers={'User-Agent': UA, 'Range': f'bytes={start}-{last}'})
            with urllib.request.urlopen(req, timeout=TIMEOUT) as r:
                if r.status != 206:
                    raise SystemExit(f'fetch_zip_member: the zip does not take Range (HTTP {r.status})')
                return r.read()
        except SystemExit:
            raise
        except Exception as e:                        # noqa: BLE001
            if attempt == 3:
                raise SystemExit(f'fetch_zip_member: range {start}-{last} failed: {e}')
    raise AssertionError


def central_directory(url: str, size: int) -> dict:
    """{name: entry} from the archive's central directory, read through Range (ZIP64 records included)."""
    tail = get_range(url, max(0, size - TAIL), -1)
    base = size - len(tail)
    at = tail.rfind(b'PK\x05\x06')
    if at < 0 or at + 22 > len(tail):
        raise SystemExit('fetch_zip_member: no end-of-central-directory record in the tail')
    cd_size, cd_off = struct.unpack_from('<II', tail, at + 12)
    loc = tail.rfind(b'PK\x06\x07', 0, at)          # ZIP64 locator, which sits right before the record
    if loc >= 0:
        zip64_off = struct.unpack_from('<Q', tail, loc + 8)[0]
        head = get_range(url, zip64_off, zip64_off + 55)
        if head[:4] != b'PK\x06\x06':
            raise SystemExit('fetch_zip_member: the ZIP64 record is missing where its locator points')
        cd_size = struct.unpack_from('<Q', head, 40)[0]
        cd_off = struct.unpack_from('<Q', head, 48)[0]
    if not cd_size or not cd_off or cd_off + cd_size > size:
        raise SystemExit(f'fetch_zip_member: bad central directory offset {cd_off} size {cd_size}')
    if cd_size > MAX_DIR:
        raise SystemExit(f'fetch_zip_member: central directory is {cd_size} bytes, over the cap')
    del base
    cd = get_range(url, cd_off, cd_off + cd_size - 1)
    entries, p = {}, 0
    while p + CD_ENTRY.size <= len(cd) and cd[p:p + 4] == b'PK\x01\x02':
        (_, _, _, _, method, _, _, _, csize, usize, nlen, elen, clen, _, _, _, loff) = \
            CD_ENTRY.unpack_from(cd, p)
        name = cd[p + CD_ENTRY.size:p + CD_ENTRY.size + nlen].decode('utf-8', errors='replace')
        extra = cd[p + CD_ENTRY.size + nlen:p + CD_ENTRY.size + nlen + elen]
        q = 0
        while q + 4 <= len(extra):
            tag, n = struct.unpack_from('<HH', extra, q)
            if tag == 1:                             # ZIP64 extended information: the 0xFFFFFFFF fields, in order
                vals = extra[q + 4:q + 4 + n]
                k = 0
                if usize == 0xFFFFFFFF:
                    usize = struct.unpack_from('<Q', vals, k)[0]
                    k += 8
                if csize == 0xFFFFFFFF:
                    csize = struct.unpack_from('<Q', vals, k)[0]
                    k += 8
                if loff == 0xFFFFFFFF:
                    loff = struct.unpack_from('<Q', vals, k)[0]
            q += 4 + n
        entries[name] = dict(name=name, method=method, csize=csize, usize=usize, offset=loff)
        p += CD_ENTRY.size + nlen + elen + clen
    return entries


def data_offset(url: str, entry: dict) -> int:
    """Where the member's bytes start: the local header's own name and extra lengths can differ from the directory's."""
    head = get_range(url, entry['offset'], entry['offset'] + 29)
    if head[:4] != b'PK\x03\x04':
        raise SystemExit(f'fetch_zip_member: no local header at {entry["offset"]}')
    nlen, elen = struct.unpack_from('<HH', head, 26)
    return entry['offset'] + 30 + nlen + elen


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('url')
    ap.add_argument('member', help='a substring of the member name to pull out')
    ap.add_argument('out')
    ap.add_argument('--connections', type=int, default=12)
    ap.add_argument('--chunk', type=int, default=8 << 20)
    ap.add_argument('--list', action='store_true', help='print the members and stop')
    args = ap.parse_args()

    size, final, ranged = probe(args.url)
    if not size or not ranged:
        raise SystemExit(f'fetch_zip_member: the zip must take Range (size {size}, ranged {ranged})')
    print(f'archive {size} bytes at {final}', flush=True)
    entries = central_directory(args.url, size)
    for e in entries.values():
        print(f'  {e["usize"]:>12} bytes  method {e["method"]}  {e["name"]}', flush=True)
    if args.list:
        return 0
    matches = [e for e in entries.values() if args.member.lower() in e['name'].lower()]
    if not matches:
        raise SystemExit(f'fetch_zip_member: no member matches {args.member!r}')
    entry = max(matches, key=lambda e: e['usize'])   # a bigger keys file or dump is the one worth having
    if len(matches) > 1:
        print(f'fetch_zip_member: {len(matches)} members match {args.member!r}; taking the largest: {entry["name"]}',
              flush=True)
    if entry['method'] != 0:
        raise SystemExit(f'fetch_zip_member: {entry["name"]} is deflated (method {entry["method"]}); stored only')
    want = entry['usize']
    if os.path.exists(args.out) and os.path.getsize(args.out) == want:
        print(f'{args.out} is already {want} bytes; nothing to do', flush=True)
        return 0
    start = data_offset(args.url, entry)
    print(f'member starts at byte {start}, {want} bytes', flush=True)
    fd = os.open(args.out, os.O_RDWR | os.O_CREAT, 0o644)
    os.ftruncate(fd, want)
    os.close(fd)
    q: queue.Queue = queue.Queue()
    for s in range(0, want, args.chunk):
        q.put((s, min(s + args.chunk, want) - 1))
    done = [0]
    errors: list[BaseException] = []
    lock = threading.Lock()

    def worker():
        while True:
            try:
                a, b = q.get_nowait()
            except queue.Empty:
                return
            try:
                fetch_chunk(args.url, args.out, start + a, start + b, a)
            except BaseException as e:                # noqa: BLE001 - reported after the pool joins
                with lock:
                    errors.append(e)
                return
            with lock:
                done[0] += b - a + 1
                if done[0] % (256 << 20) < args.chunk:
                    print(f'{done[0] / 1e6:.0f} of {want / 1e6:.0f} MB', flush=True)

    threads = [threading.Thread(target=worker, daemon=True) for _ in range(max(1, args.connections))]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    if errors:
        print(f'fetch_zip_member: failed after {done[0]} bytes: {errors[0]}', file=sys.stderr)
        return 1
    if os.path.getsize(args.out) != want:
        print(f'fetch_zip_member: size {os.path.getsize(args.out)} != {want}', file=sys.stderr)
        return 1
    print(f'pulled {want} bytes of {entry["name"]}', flush=True)
    return 0


if __name__ == '__main__':
    sys.exit(main())
