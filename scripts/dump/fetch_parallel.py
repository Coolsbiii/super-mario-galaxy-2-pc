#!/usr/bin/env python3
"""Download one https file over several ranged connections at once.

archive.org serves a big file to one connection at a slow rate; a few ranged GETs at once go faster and each chunk is
retried on its own, so a dropped connection costs one chunk instead of the whole file. The file is written in place
at each chunk's offset, and a finished file whose size is right is left alone (so a rerun only fetches what is missing).

    python scripts/dump/fetch_parallel.py <url> <out file> [--connections 8] [--chunk 8MiB] [--size N]

Standard library only. Never follows a redirect to another host silently: it prints the final URL.
"""
import argparse
import os
import queue
import sys
import threading
import time
import urllib.request

TIMEOUT = 180              # one chunk request that hangs is retried
TRIES = 6
UA = 'galaxy2-pc-dump-fetch/1'


def head_size(url: str) -> tuple[int, str]:
    """(size, final url) from a one-byte range request; 0 when the server does not say."""
    req = urllib.request.Request(url, headers={'User-Agent': UA, 'Range': 'bytes=0-0'})
    with urllib.request.urlopen(req, timeout=TIMEOUT) as r:
        cr = r.headers.get('Content-Range')            # bytes 0-0/3044835806
        total = int(cr.rsplit('/', 1)[1]) if cr and '/' in cr and cr.rsplit('/', 1)[1].isdigit() else 0
        if not total:
            total = int(r.headers.get('Content-Length') or 0)
        return total, r.geturl()


def fetch_chunk(url: str, out: str, start: int, end: int) -> None:
    """Write bytes [start, end] to out at their offset; retries the whole chunk on any error."""
    for attempt in range(1, TRIES + 1):
        try:
            req = urllib.request.Request(url, headers={'User-Agent': UA, 'Range': f'bytes={start}-{end}'})
            with urllib.request.urlopen(req, timeout=TIMEOUT) as r:
                if r.status not in (200, 206):
                    raise OSError(f'HTTP {r.status}')
                got = 0
                fd = os.open(out, os.O_WRONLY)
                try:
                    while True:
                        block = r.read(1 << 20)
                        if not block:
                            break
                        os.pwrite(fd, block, start + got)
                        got += len(block)
                finally:
                    os.close(fd)
            if got != end - start + 1:
                raise OSError(f'short chunk: {got} of {end - start + 1}')
            return
        except Exception as e:                        # noqa: BLE001 - any failure retries the chunk
            if attempt == TRIES:
                raise
            print(f'chunk {start}: {e}; retry {attempt}/{TRIES - 1}', flush=True)
            time.sleep(min(30, 2 ** attempt))


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('url')
    ap.add_argument('out')
    ap.add_argument('--connections', type=int, default=8)
    ap.add_argument('--chunk', type=int, default=8 << 20)
    ap.add_argument('--size', type=int, default=0, help='expected size; overrides what the server reports')
    args = ap.parse_args()

    size, final = head_size(args.url)
    if args.size:
        size = args.size
    if not size:
        print('fetch_parallel: the server did not report a size; pass --size', file=sys.stderr)
        return 2
    print(f'total {size} bytes, final url {final}', flush=True)
    if os.path.exists(args.out) and os.path.getsize(args.out) == size:
        print(f'{args.out} is already {size} bytes; nothing to do', flush=True)
        return 0
    fd = os.open(args.out, os.O_RDWR | os.O_CREAT, 0o644)
    os.ftruncate(fd, size)
    os.close(fd)

    work: queue.Queue = queue.Queue()
    for start in range(0, size, args.chunk):
        work.put((start, min(start + args.chunk, size) - 1))
    done = [0]
    lock = threading.Lock()
    errors: list[BaseException] = []

    def worker():
        while True:
            try:
                start, end = work.get_nowait()
            except queue.Empty:
                return
            try:
                fetch_chunk(args.url, args.out, start, end)
                with lock:
                    done[0] += end - start + 1
                    if done[0] % (256 << 20) < args.chunk:
                        print(f'{done[0] / 1e6:.0f} of {size / 1e6:.0f} MB', flush=True)
            except BaseException as e:                # noqa: BLE001 - reported after the pool joins
                with lock:
                    errors.append(e)
                return

    t0 = time.monotonic()
    threads = [threading.Thread(target=worker, daemon=True) for _ in range(max(1, args.connections))]
    for t in threads:
        t.start()
    for t in threads:
        t.join()
    dt = time.monotonic() - t0
    if errors:
        print(f'fetch_parallel: failed after {done[0]} bytes: {errors[0]}', file=sys.stderr)
        return 1
    if os.path.getsize(args.out) != size:
        print(f'fetch_parallel: size {os.path.getsize(args.out)} != {size}', file=sys.stderr)
        return 1
    print(f'fetched {size} bytes in {dt:.0f} s ({size / dt / 1e6:.1f} MB/s)', flush=True)
    return 0


if __name__ == '__main__':
    sys.exit(main())
