#!/bin/bash
# SPDX-License-Identifier: MIT
set -euo pipefail
umask 077
here="$(cd "$(dirname "$0")" && pwd -P)"
mode="${1:---test}"
case "$mode" in
    --test|--measure) if [[ $# -gt 0 ]]; then shift; fi ;;
    *) echo "Choose --test or --measure." >&2; exit 2 ;;
esac
python="${PYTHON:-$(command -v python3)}"
if [[ "$python" != /* ]]; then echo 'Set PYTHON to an absolute path.' >&2; exit 2; fi
work="$(mktemp -d "${TMPDIR:-/tmp}/vey-hans.XXXXXXXX")"
cleanup() {
    local failed=0
    if find "$work" \( -name 'deviceid' -o -name '.onnxruntime' -o -name 'onnxruntime.db*' \) | grep -q .; then
        echo 'Unexpected runtime records in the disposable test environment.' >&2
        failed=1
    fi
    "$python" -IB - "$work" <<'PY'
from pathlib import Path
import sys, shutil
folder = Path(sys.argv[1])
assert folder.name.startswith("vey-hans.") and not folder.is_symlink()
shutil.rmtree(folder)
PY
    if [[ "$failed" == 1 ]]; then exit 3; fi
}
trap cleanup EXIT
mkdir -p "$work/modules"
clean=(env -i PATH=/usr/bin:/bin:/usr/sbin:/sbin HOME="$work" CFFIXED_USER_HOME="$work" TMPDIR="$work"
       XDG_CACHE_HOME="$work" LANG=en_US.UTF-8 ORT_DISABLE_TELEMETRY=1 DO_NOT_TRACK=1
       HF_HUB_DISABLE_TELEMETRY=1 OTEL_SDK_DISABLED=true HF_HUB_OFFLINE=1
       VECLIB_MAXIMUM_THREADS=2 OPENBLAS_NUM_THREADS=2 OMP_NUM_THREADS=2)
"${clean[@]}" xcrun swiftc -module-cache-path "$work/modules" -O "$here/Convert.swift" -o "$work/convert"
"${clean[@]}" /usr/bin/sandbox-exec -p '(version 1)(allow default)(deny network*)' "$work/convert" --test
if [[ "$mode" == --measure ]]; then
    "${clean[@]}" "$python" -IB "$here/measure.py" "$@"
else
    "${clean[@]}" "$python" -IB "$here/test_controls.py"
fi
