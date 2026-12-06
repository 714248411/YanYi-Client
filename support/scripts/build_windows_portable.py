"""Package the output of `flutter build windows --release` as a portable EXE."""
from pathlib import Path
import argparse
import hashlib
import os
import re
import subprocess
import tempfile
import zipfile

root = Path(__file__).resolve().parents[2]
parser = argparse.ArgumentParser(description=__doc__)
parser.add_argument('--stage', type=Path, default=root / 'app/build/windows/x64/runner/Release')
parser.add_argument('--output', type=Path, default=root / 'app/build/portable/YanYi.exe')
args = parser.parse_args()
stage = args.stage.resolve()
for name in ['localsend_app.exe', 'AttendedHost.exe', 'AvcEncoder.dll', 'GkmeEditor.exe', 'flutter_windows.dll']:
    if not (stage / name).is_file():
        parser.error(f'Missing {name}; finish the Windows release build first.')
version = re.search(r'^version: (\d+\.\d+\.\d+)\+(\d+)$', (root / 'app/pubspec.yaml').read_text(), re.M)
if not version:
    parser.error('pubspec.yaml must specify version and build number.')
output = args.output.resolve()
if output.is_relative_to(stage):
    parser.error('Place the output outside the input stage directory.')
output.parent.mkdir(parents=True, exist_ok=True)
scratch = (root / 'app/build/portable').resolve()
assert scratch.is_relative_to(root.resolve())
scratch.mkdir(parents=True, exist_ok=True)
with tempfile.TemporaryDirectory(prefix='package-', dir=scratch) as folder:
    work = Path(folder)
    payload = work / 'payload.zip'
    with zipfile.ZipFile(payload, 'w', zipfile.ZIP_DEFLATED, compresslevel=6) as archive:
        for path in sorted(stage.rglob('*')):
            if not path.is_file():
                continue
            relative = path.relative_to(stage)
            if path.name == 'settings.json' or path.suffix in ['.log', '.db', '.sqlite'] or any(p in ['logs', 'yanyi-standalone-mail'] for p in relative.parts):
                continue
            archive.write(path, relative.as_posix())
    digest = hashlib.sha256(payload.read_bytes()).hexdigest()
    source = work / 'PortableLauncher.cs'
    template = (root / 'support/windows/PortableLauncher.cs').read_text(encoding='utf8')
    source.write_text(template.replace('BUILD_VERSION', f'{version[1]}.{version[2]}').replace('PAYLOAD_HASH', digest), encoding='utf-8-sig')
    compiler = Path(os.environ['SystemRoot']) / 'Microsoft.NET/Framework64/v4.0.30319/csc.exe'
    subprocess.run([str(compiler), '/nologo', '/target:winexe', '/platform:x64', '/reference:System.Windows.Forms.dll',
                    '/reference:System.IO.Compression.dll', '/reference:System.IO.Compression.FileSystem.dll',
                    '/win32icon:' + str(root / 'app/assets/img/logo.ico'), '/resource:' + str(payload) + ',payload.zip',
                    '/out:' + str(output), str(source)], check=True)
print(output)
print('SHA256:', hashlib.sha256(output.read_bytes()).hexdigest())
