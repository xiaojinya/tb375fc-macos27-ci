#!/usr/bin/env python3
"""Decrypt and SHA-256-verify a sealed .tar.gz.cms artifact from GitHub Actions."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tarfile


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('sealed_dir', type=Path, help='Directory containing manifest.json and *.tar.gz.cms')
    ap.add_argument('output_dir', type=Path, help='Destination directory for decrypted payload')
    ap.add_argument('--cert', type=Path, default=Path(__file__).resolve().parent / 'recipient.pem')
    ap.add_argument('--key', type=Path, default=Path(__file__).resolve().parent.parent / 'backups/ci_recipient_key.pem')
    args = ap.parse_args()

    manifest = json.loads((args.sealed_dir / 'manifest.json').read_text(encoding='utf-8'))
    ciphertext = args.sealed_dir / manifest['ciphertext']
    if sha256_file(ciphertext) != manifest['ciphertext_sha256']:
        ap.error('ciphertext SHA-256 mismatch!')
    if sha256_file(args.cert) != manifest['certificate_sha256']:
        ap.error('recipient certificate SHA-256 mismatch!')

    args.output_dir.mkdir(parents=True, exist_ok=True)
    bundle = args.output_dir / 'decrypted.tar.gz'
    openssl = os.environ.get('OPENSSL', 'openssl')
    subprocess.run([
        openssl, 'cms', '-decrypt', '-binary', '-inform', 'DER',
        '-in', str(ciphertext), '-recip', str(args.cert),
        '-inkey', str(args.key.resolve()), '-out', str(bundle),
    ], check=True)

    try:
        with tarfile.open(bundle) as tar:
            tar.extractall(args.output_dir, filter='data')
        info = json.loads((args.output_dir / 'build-info.json').read_text(encoding='utf-8'))
        for rel, expected in info['files'].items():
            target = args.output_dir / 'payload' / rel
            if not target.is_file() or sha256_file(target) != expected:
                ap.error(f'digest mismatch for {rel}')
        print(f'Verified and decrypted {len(info["files"])} file(s) into {args.output_dir / "payload"}')
    finally:
        bundle.unlink(missing_ok=True)


if __name__ == '__main__':
    main()
