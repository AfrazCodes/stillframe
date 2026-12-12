#!/usr/bin/env python3
"""Create an allowlisted source archive, never including recordings or build output."""
import hashlib
import plistlib
import stat
import zipfile
from pathlib import Path

root = Path(__file__).resolve().parent.parent
with (root / 'Sources/Stillframe/Info.plist').open('rb') as stream:
    version = plistlib.load(stream)['CFBundleShortVersionString']
if not all(part.isdigit() for part in version.split('.')):
    raise SystemExit('Expected a numeric release version.')
files = {root / name for name in (
    '.gitignore', 'README.md', 'LICENSE', 'CONTRIBUTING.md', 'PRIVACY.md', 'CHANGELOG.md',
    'docs/images/stillframe.png'
)}
allowed = {
    'Sources': {'.swift', '.plist', '.entitlements'},
    'Tests': {'.swift'},
    'scripts': {'.sh', '.py'},
    'docs': {'.md'},
    '.github': {'.yml', '.yaml', '.md'},
    'Stillframe.xcodeproj': {'.pbxproj', '.xcscheme'},
}
for directory, suffixes in allowed.items():
    for path in (root / directory).rglob('*'):
        if 'xcuserdata' in path.parts or path.name.startswith('.'):
            continue
        if path.is_file() and path.suffix in suffixes:
            files.add(path)
output = root / 'dist' / f'Stillframe-{version}-source.zip'
output.parent.mkdir(exist_ok=True)
with zipfile.ZipFile(output, 'w', compression=zipfile.ZIP_DEFLATED) as archive:
    for path in sorted(files):
        if path.is_symlink() or not path.is_file():
            raise SystemExit(f'Refusing missing file or symlink: {path.relative_to(root)}')
        info = zipfile.ZipInfo(f'Stillframe-{version}/{path.relative_to(root).as_posix()}')
        info.create_system = 3
        info.external_attr = (stat.S_IFREG | (0o755 if path.stat().st_mode & 0o111 else 0o644)) << 16
        info.compress_type = zipfile.ZIP_DEFLATED
        archive.writestr(info, path.read_bytes())
digest = hashlib.sha256(output.read_bytes()).hexdigest()
output.with_suffix('.zip.sha256').write_text(f'{digest}  {output.name}\n')
print(f'{output}\n{len(files)} source files; SHA-256 {digest}')
