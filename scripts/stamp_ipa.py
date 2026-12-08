"""Stamps version, build number and commit into the IPA's Info.plist. Called by scripts/package-ipa.sh.

Rewrites the zip deterministically (sorted entries, fixed timestamps), like YTP's repack. Nothing is signed here:
KravaSign re-signs the app.
"""
import argparse
import os
import plistlib
import shutil
import stat
import tempfile
import zipfile

FIXED_TIME = (2020, 1, 1, 0, 0, 0)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument('--ipa', required=True)
    ap.add_argument('--short-version', required=True)
    ap.add_argument('--build-number', required=True)
    ap.add_argument('--commit', required=True)
    ap.add_argument('--built-at', required=True)
    a = ap.parse_args()

    stage = tempfile.mkdtemp(prefix='tokchat-ipa-')
    try:
        with zipfile.ZipFile(a.ipa) as z:
            z.extractall(stage)
        payload = os.path.join(stage, 'Payload')
        apps = [d for d in os.listdir(payload) if d.endswith('.app')]
        if len(apps) != 1:
            raise SystemExit(f'expected one .app in Payload, got {apps}')
        app = os.path.join(payload, apps[0])
        path = os.path.join(app, 'Info.plist')
        raw = open(path, 'rb').read()
        fmt = plistlib.FMT_BINARY if raw.startswith(b'bplist') else plistlib.FMT_XML
        p = plistlib.loads(raw)
        p.update({'CFBundleShortVersionString': a.short_version, 'CFBundleVersion': a.build_number,
                  'TokChatCommit': a.commit, 'TokChatBuiltAt': a.built_at})
        open(path, 'wb').write(plistlib.dumps(p, fmt=fmt, sort_keys=True))
        print(f'stamp: {a.short_version} (build {a.build_number}, {a.commit})')

        out = a.ipa + '.tmp'
        entries = []
        for root, dirs, files in os.walk(stage):
            for d in dirs:
                entries.append(os.path.join(root, d))
            for f in files:
                entries.append(os.path.join(root, f))
        with zipfile.ZipFile(out, 'w', zipfile.ZIP_DEFLATED, compresslevel=9) as z:
            for full in sorted(entries, key=lambda e: os.path.relpath(e, stage)):
                rel = os.path.relpath(full, stage)
                st = os.lstat(full)
                if stat.S_ISDIR(st.st_mode):
                    zi = zipfile.ZipInfo(rel + '/', FIXED_TIME)
                    zi.external_attr = (0o40755 << 16) | 0x10
                    z.writestr(zi, b'')
                elif stat.S_ISLNK(st.st_mode):
                    zi = zipfile.ZipInfo(rel, FIXED_TIME)
                    zi.external_attr = (0o120777 << 16)
                    z.writestr(zi, os.readlink(full))
                else:
                    zi = zipfile.ZipInfo(rel, FIXED_TIME)
                    mode = 0o755 if st.st_mode & 0o111 else 0o644
                    zi.external_attr = (0o100000 | mode) << 16
                    zi.compress_type = zipfile.ZIP_DEFLATED
                    with open(full, 'rb') as fh:
                        z.writestr(zi, fh.read())
        os.replace(out, a.ipa)
    finally:
        shutil.rmtree(stage, ignore_errors=True)


if __name__ == '__main__':
    main()
