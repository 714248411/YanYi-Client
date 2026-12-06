#!/usr/bin/env bash
set -euo pipefail

repo_root="$(cd "$(dirname "$0")/../.." && pwd)"
flutter_root="${FLUTTER_ROOT:-$repo_root/support/submodules/flutter}"
app_dir="$repo_root/app"
cd "$app_dir"
"$flutter_root/bin/flutter" pub get
"$flutter_root/bin/dart" run build_runner build -d
"$flutter_root/bin/flutter" build apk --release

# The Flutter build supplies the matching engine, AOT snapshots and plugin runtimes.
# The final APK compiles the Android activities of both YanYi and GKME in one package.
python3 "$repo_root/support/scripts/prepare_gamepad_android.py" \
  --app "$app_dir" --flutter "$flutter_root" \
  --runtime-apk "$app_dir/build/app/outputs/flutter-apk/app-release.apk" --assemble
