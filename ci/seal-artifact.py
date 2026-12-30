#!/usr/bin/env python3
"""Seal macOS 27.3 CI build outputs with CMS AES-256-GCM / RSA-OAEP-SHA256.

Only the checked-in public certificate (ci/recipient.pem) is used in CI.
No private key or plaintext Apple binary ever leaves the runner.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tarfile
import tempfile


def sha256_file(path: Path) -> str:
    h = hashlib.sha256()
    with path.open('rb') as f:
        for chunk in iter(lambda: f.read(1 << 20), b''):
            h.update(chunk)
    return h.hexdigest()


def main():
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument('source_dir', type=Path, help='Directory containing build outputs to seal')
    ap.add_argument('output_dir', type=Path, help='Output directory for sealed .tar.gz.cms + manifest.json')
    ap.add_argument('certificate', type=Path, help='Public X.509 recipient certificate (ci/recipient.pem)')
    ap.add_argument('--name', default='macos27-build', help='Archive base name')
    args = ap.parse_args()

    if not args.source_dir.is_dir():
        ap.error(f'source_dir not found: {args.source_dir}')
    if not args.certificate.is_file():
        ap.error(f'certificate not found: {args.certificate}')

    files = sorted(p for p in args.source_dir.rglob('*') if p.is_file() and not p.is_symlink())
    if not files:
        ap.error(f'no files found in {args.source_dir}')

    args.output_dir.mkdir(parents=True, exist_ok=True)
    identity = {
        k: os.environ.get(k, 'local')
        for k in ('GITHUB_REPOSITORY', 'GITHUB_SHA', 'GITHUB_RUN_ID', 'GITHUB_RUN_ATTEMPT')
    }
    file_hashes = {str(p.relative_to(args.source_dir)).replace('\\', '/'): sha256_file(p) for p in files}
    details = dict(identity, archive_name=args.name, files=file_hashes)

    ciphertext = args.output_dir / f'{args.name}.tar.gz.cms'
    openssl = os.environ.get('OPENSSL', 'openssl')

    with tempfile.TemporaryDirectory(prefix='pad2macos-seal-') as tmp:
        tmp_path = Path(tmp)
        info = tmp_path / 'build-info.json'
        info.write_text(json.dumps(details, indent=2) + '\n', encoding='utf-8')
        bundle = tmp_path / f'{args.name}.tar.gz'
        with tarfile.open(bundle, 'w:gz') as tar:
            tar.add(info, arcname='build-info.json')
            for p in files:
                rel = str(p.relative_to(args.source_dir)).replace('\\', '/')
                tar.add(p, arcname=f'payload/{rel}', recursive=False)
        subprocess.run([
            openssl, 'cms', '-encrypt', '-binary', '-aes-256-gcm',
            '-in', str(bundle), '-out', str(ciphertext), '-outform', 'DER',
            '-recip', str(args.certificate),
            '-keyopt', 'rsa_padding_mode:oaep', '-keyopt', 'rsa_oaep_md:sha256',
        ], check=True)

    manifest = dict(
        identity,
        archive_name=args.name,
        ciphertext=ciphertext.name,
        ciphertext_sha256=sha256_file(ciphertext),
        certificate_sha256=sha256_file(args.certificate),
        file_count=len(files),
        encryption='CMS AuthEnvelopedData / AES-256-GCM / RSA-OAEP-SHA256',
    )
    (args.output_dir / 'manifest.json').write_text(json.dumps(manifest, indent=2) + '\n', encoding='utf-8')
    print(f'Sealed {len(files)} file(s) -> {ciphertext} ({ciphertext.stat().st_size} bytes)')


if __name__ == '__main__':
    main()
