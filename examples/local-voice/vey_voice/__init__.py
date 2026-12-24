# SPDX-License-Identifier: MIT
"""Optional operator-run voice pipeline for Vey."""

import os

# Apply only inside this process, before Pipecat loads the ONNX runtime.
os.environ["ORT_DISABLE_TELEMETRY"] = "1"
