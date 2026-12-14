#!/usr/bin/env bash
# Companion to setup_Jtop_thor.sh. Patch source before pip builds the wheel.
# Usage: bash patch_thor_jp7_in_repo.sh [/opt/jtop/jetson_stats]
set -euo pipefail

if (( $# > 1 )); then
  echo "Usage: $0 [jetson_stats repository]" >&2
  exit 2
fi

# No automatic sudo or network access. The caller needs write access to the repo.
python3 - "${1:-/opt/jtop/jetson_stats}" <<'PY'
import ast
from datetime import datetime, timezone
from pathlib import Path
import re
import shutil
import sys


def fail(message):
    sys.exit(f"ERROR: {message}")


repo = Path(sys.argv[1]).resolve()
variables = repo / "jtop/core/jetson_variables.py"
gpu = repo / "jtop/core/gpu.py"
service = repo / "services/jtop.service"
for path in (variables, gpu, service):
    if not path.is_file():
        fail(f"Missing {path}. Pass the jetson_stats source directory.")

# Version/name tables alone cannot add Thor GPU monitoring. The setup script
# fetches upstream master, which includes NVML and Thor devfreq support.
gpu_source = gpu.read_text(encoding="utf-8")
if "pynvml" not in gpu_source or "gpu-gpc-0" not in gpu_source:
    fail("This checkout lacks upstream Thor GPU support. Run setup_Jtop_thor.sh "
         "to refresh it from https://github.com/rbonghi/jetson_stats.git. "
         "Adding board names alone is insufficient.")

source = variables.read_text(encoding="utf-8")
tree = ast.parse(source, filename=str(variables))
# CUDA_TABLE feeds CUDA_ARCH_BIN, so these are compute capabilities.
# https://developer.nvidia.com/cuda/gpus lists Thor T5000/T4000 as 11.0.
required = {
    "NVIDIA_JETPACK": {"38.2.0": "7.0", "38.2.1": "7.0", "36.4.4": "6.2.1"},
    "CUDA_TABLE": {"tegra264": "11.0", "tegra26x": "11.0"},
    "MODULE_NAME_TABLE": {"p3834-0008": "NVIDIA Jetson AGX Thor (Developer kit)"},
}
lines = source.splitlines(keepends=True)
offsets = [0]
for line in lines:
    offsets.append(offsets[-1] + len(line))


def position(node, end=False):
    # AST columns are UTF-8 byte offsets, while string slicing uses characters.
    row = node.end_lineno if end else node.lineno
    col = node.end_col_offset if end else node.col_offset
    return offsets[row - 1] + len(lines[row - 1].encode("utf-8")[:col].decode("utf-8"))


edits = []
for name, entries in required.items():
    matches = [node.value for node in tree.body if isinstance(node, ast.Assign)
               and any(isinstance(t, ast.Name) and t.id == name for t in node.targets)]
    if len(matches) != 1 or not isinstance(matches[0], ast.Dict):
        fail(f"Cannot locate the {name} dictionary in {variables}")
    table = matches[0]
    existing = {ast.literal_eval(key) for key in table.keys if key is not None}
    for key, value in zip(table.keys, table.values):
        if key is None:
            fail(f"Unexpected dictionary expansion in {name}")
        key_text = ast.literal_eval(key)
        if key_text not in entries:
            continue
        # Preserve existing upstream version/name descriptions. Correct the
        # old installer's 13.0 compute capability, including duplicate entries.
        if name == "CUDA_TABLE" and ast.literal_eval(value) != entries[key_text]:
            edits.append((position(value), position(value, True), repr(entries[key_text])))
    missing = {k: v for k, v in entries.items() if k not in existing}
    if missing:
        if not lines[table.lineno - 1].rstrip().endswith("{"):
            fail(f"Unexpected {name} formatting. No files have been changed.")
        insertion = "".join(f"    {k!r}: {v!r},\n" for k, v in missing.items())
        edits.append((offsets[table.lineno], offsets[table.lineno], insertion))

for start, end, replacement in sorted(edits, reverse=True):
    source = source[:start] + replacement + source[end:]
compile(source, str(variables), "exec")

# Upstream's build hook can copy this unit during pip install. Keep it aligned
# with the venv unit that setup_Jtop_thor.sh installs after pip completes.
unit = service.read_text(encoding="utf-8")
if len(re.findall(r"^ExecStart=", unit, flags=re.MULTILINE)) != 1:
    fail(f"Expected one ExecStart in {service}. No files have been changed.")
patched_unit = re.sub(r"^ExecStart=.*$", "ExecStart=/opt/jtop/venv/bin/jtop --force",
                      unit, flags=re.MULTILINE)

stamp = datetime.now(timezone.utc).strftime("%Y%m%dT%H%M%S.%fZ")
for path, content in ((variables, source), (service, patched_unit)):
    if path.read_text(encoding="utf-8") == content:
        print(f"Already compatible: {path}")
        continue
    backup = path.with_name(f"{path.name}.bak.{stamp}")
    shutil.copy2(path, backup)
    path.write_text(content, encoding="utf-8")
    print(f"Updated {path} (backup {backup.name})")
print("Thor source checks passed. Install this checkout and nvidia-ml-py in the jtop venv.")
PY
