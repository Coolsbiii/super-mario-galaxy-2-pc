#!/usr/bin/env python3
"""Run the port from power-on with a scripted pad and write report.txt plus the named shots.

The game replays the script itself (GALAXY_INPUT_SCRIPT, docs/controls.md "Scripted input"); this runner only sets
the environment a test run needs, starts the process, and turns its log into the report CI gates on: the route's
marks, the input summary (events landed of asked), the perf windows, and the shots the run was asked to take.

    python scripts/playtest/run_playtest.py --exe build/smg2v131/galaxy --script scripts/playtest/title.txt \\
        --seconds 60 --shots build/playtest/shots --report build/playtest/report.txt
"""
import argparse
import os
import re
import subprocess
import sys
import time
from pathlib import Path

PERF = re.compile(r'perf: frame (\d+): interval avg ([\d.]+) ms max ([\d.]+) ms \(([\d.]+) fps\)')
MARK = re.compile(r'input: mark (\S+) at frame (\d+)')
SCRIPT_DONE = re.compile(r'input: script (done|ended) at frame (\d+): (\d+) of (\d+) events landed')
WAIT = re.compile(r'input: script frame \d+: wait (\S+ \S+) (held at ([\d.]+) ms|timed out)')
FS_OPEN = re.compile(r'fs\s+([\d.]+) @([\d.]+) (\S+) (\S.*)$')
STREAM = re.compile(r'Sound/Resource/Stream/(?!Ui_|Pv_)(\S+)\.bwav')   # the screen-marking streams an input recording waits on


def summarise(log: str) -> dict:
    """The numbers a run is judged by, read out of its own log lines."""
    marks, waits, perfs, opens, streams = [], [], [], [], []
    landed = None
    for line in log.splitlines():
        if m := MARK.search(line):
            marks.append((m.group(1), int(m.group(2))))
        elif m := WAIT.search(line):
            waits.append((m.group(1), m.group(2)))
        elif m := SCRIPT_DONE.search(line):
            landed = dict(kind=m.group(1), frame=int(m.group(2)), landed=int(m.group(3)), asked=int(m.group(4)))
        elif m := PERF.search(line):
            perfs.append(dict(frame=int(m.group(1)), avg_ms=float(m.group(2)), max_ms=float(m.group(3)),
                              fps=float(m.group(4))))
        elif m := FS_OPEN.search(line):
            opens.append((float(m.group(1)), float(m.group(2)), m.group(3), m.group(4)))
            if s := STREAM.search(m.group(4)):
                streams.append((float(m.group(2)), s.group(1)))
    return dict(marks=marks, waits=waits, landed=landed, perfs=perfs, opens=opens, streams=streams)


def main():
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[0])
    ap.add_argument('--exe', type=Path, required=True)
    ap.add_argument('--script', type=Path, required=True)
    ap.add_argument('--seconds', type=float, default=60.0, help='game time of the run')
    ap.add_argument('--shots', type=Path, required=True, help='folder for the shots')
    ap.add_argument('--report', type=Path, required=True)
    ap.add_argument('--profile', type=Path, required=True, help='fresh profile folder (saves); emptied first')
    ap.add_argument('--shot-frames', default='', help='presented frames to photograph, comma separated')
    ap.add_argument('--timeout', type=float, default=1800.0, help='wall clock ceiling for the run, seconds')
    args = ap.parse_args()

    args.shots.mkdir(parents=True, exist_ok=True)
    if args.profile.exists():
        import shutil
        shutil.rmtree(args.profile)
    args.profile.mkdir(parents=True)
    env = dict(os.environ)
    env.update(GALAXY_HEADLESS='1', GALAXY_VOLUME='0', GALAXY_STALL_DUMP='10', GALAXY_TRACE='fs,perf',
               GALAXY_PROFILE_DIR=str(args.profile), GALAXY_INPUT_SCRIPT=str(args.script),
               GALAXY_SHOT_DIR=str(args.shots))
    if args.shot_frames:
        env['GALAXY_SHOT_FRAMES'] = args.shot_frames
    log_path = args.report.with_suffix('.log')
    t0 = time.monotonic()
    with log_path.open('wb') as log:
        proc = subprocess.run([str(args.exe), '--seconds', str(args.seconds)], env=env, stdout=log,
                              stderr=subprocess.STDOUT, timeout=args.timeout, check=False)
    wall = time.monotonic() - t0
    text = log_path.read_text(errors='replace')
    got = summarise(text)
    shots = sorted(p.name for p in args.shots.glob('*.png'))
    lines = [f'run: {args.exe} --seconds {args.seconds}', f'script: {args.script}',
             f'exit: {proc.returncode}, wall {wall:.0f} s', f'shots: {len(shots)} ({", ".join(shots) or "none"})']
    for label, frame in got['marks']:
        lines.append(f'mark: {label} at frame {frame}')
    for name, how in got['waits']:
        lines.append(f'wait: {name} {how}')
    landed = got['landed']
    if landed:
        lines.append(f'input: {landed["kind"]} at frame {landed["frame"]}, '
                     f'{landed["landed"]} of {landed["asked"]} events landed')
    else:
        lines.append('input: no script summary line (the run did not get to the end of the script)')
    if got['perfs']:
        fps = [p['fps'] for p in got['perfs']]
        worst = max(p['max_ms'] for p in got['perfs'])
        lines.append(f'perf: {len(fps)} windows, fps mean {sum(fps) / len(fps):.1f}, '
                     f'best {max(fps):.1f}, worst {min(fps):.1f}, worst frame {worst:.1f} ms')
        for p in got['perfs'][:8]:
            lines.append(f'  frame {p["frame"]}: {p["fps"]:.1f} fps, avg {p["avg_ms"]:.1f} ms, max {p["max_ms"]:.1f} ms')
    else:
        lines.append('perf: no perf windows logged (GALAXY_TRACE=perf)')
    if got['streams']:
        lines.append('streams: ' + ', '.join(f'@{ms / 1000:.1f}s {name}' for ms, name in got['streams'][:24]))
    lines.append(f'file opens: {len(got["opens"])} (report.opens.txt)')
    for wall_s, ms, kind, path in got['opens'][:40]:
        lines.append(f'  open @{ms / 1000:.1f}s {kind} {path[:120]}')
    args.report.parent.mkdir(parents=True, exist_ok=True)
    args.report.write_text('\n'.join(lines) + '\n')
    # The screen-marking streams and the file opens, so the next script's `wait file` lines name real opens.
    trace = args.report.with_name(args.report.stem + '.opens.txt')
    trace.write_text(''.join(f'{wall_s:.3f} @{ms:.1f} {kind} {path}\n' for wall_s, ms, kind, path in got['opens']))
    print('\n'.join(lines))
    return 0 if proc.returncode == 0 else proc.returncode


if __name__ == '__main__':
    sys.exit(main())
