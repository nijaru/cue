#!/usr/bin/env python3
"""Validate Cue release versions and prepare an explicit version change."""
import argparse
import plistlib
import re
import subprocess
from pathlib import Path

PLIST = Path(__file__).resolve().parent.parent / 'Resources' / 'Info.plist'
MARKETING = 'CFBundleShortVersionString'
BUILD = 'CFBundleVersion'


def parse(value, count):
    parts = value.split('.') if isinstance(value, str) else []
    if len(parts) != count or not all(re.fullmatch(r'0|[1-9][0-9]*', p) for p in parts):
        raise SystemExit(f'Invalid version: {value!r}')
    return tuple(map(int, parts))


def read(path):
    info = plistlib.loads(path.read_bytes())
    version = parse(info.get(MARKETING), 3)
    build, = parse(info.get(BUILD), 1)
    if not build:
        raise SystemExit('Build number must be positive.')
    return info, version, build


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    mode = parser.add_mutually_exclusive_group()
    mode.add_argument('--next', metavar='X.Y.Z', help='preview the next marketing version and build')
    mode.add_argument('--check', type=Path, metavar='PLIST', help='compare a packaged build')
    mode.add_argument('--signable', action='store_true', help='reject previously used versions')
    parser.add_argument('--write', action='store_true', help='apply --next to Resources/Info.plist')
    args = parser.parse_args()
    if args.write and args.next is None:
        parser.error('--write requires --next X.Y.Z')
    info, current, build = read(PLIST)
    if args.check:
        packaged, version, number = read(args.check)
        if (version, number, packaged.get('CFBundleIdentifier')) != (current, build, info['CFBundleIdentifier']):
            raise SystemExit('Packaged app does not match the source identifier, version and build.')
    if args.next is not None or args.signable:
        target = current if args.next is None else parse(args.next, 3)
        number = build if args.next is None else build + 1
        if args.next is not None and target <= current:
            raise SystemExit('Marketing version must increase.')
        # The withdrawn first release has no remaining tag.
        if target <= (0, 0, 1) or number <= 1:
            raise SystemExit('Version 0.0.1 and build 1 are retired.')
        repo = PLIST.parent.parent
        tags = subprocess.check_output(['git', 'tag', '--list', 'v*'], text=True, cwd=repo)
        for tag in tags.splitlines():
            if not re.fullmatch(r'v[0-9]+\.[0-9]+\.[0-9]+', tag):
                continue
            previous = subprocess.check_output(['git', 'show', f'{tag}:Resources/Info.plist'], cwd=repo)
            prior, = parse(plistlib.loads(previous)[BUILD], 1)
            if target <= parse(tag[1:], 3) or number <= prior:
                raise SystemExit(f'Version and build must both exceed {tag} ({prior}).')
    if args.next is None:
        print(info[MARKETING])
        return
    print(f'{info[MARKETING]} ({build}) -> {args.next} ({number})')
    if args.write:
        info.update({MARKETING: args.next, BUILD: str(number)})
        data = plistlib.dumps(info, sort_keys=False).replace(b'\n\t', b'\n    ')
        temporary = PLIST.with_suffix('.plist.new')
        with temporary.open('xb') as file:
            file.write(data)
        temporary.replace(PLIST)


if __name__ == '__main__':
    main()
