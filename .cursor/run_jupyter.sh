#!/usr/bin/env bash
# Launches the REP Jupyter notebook server (the project's primary application).
# Used as a Cloud Agent `terminals` entry so its logs stay visible.
set -euo pipefail

CONDA_HOME="${CONDA_HOME:-$HOME/miniconda}"
REP_ENV_NAME="rep_py2"
NOTEBOOK_DIR="${NOTEBOOK_DIR:-/workspace/notebooks}"
PORT="${PORT_JUPYTER:-8888}"

# shellcheck disable=SC1091
source "$CONDA_HOME/etc/profile.d/conda.sh"
conda activate "$REP_ENV_NAME"

export MPLBACKEND=agg
mkdir -p "$NOTEBOOK_DIR"

exec jupyter notebook \
    --no-browser \
    --ip=0.0.0.0 \
    --port="$PORT" \
    --NotebookApp.token='' \
    --NotebookApp.password='' \
    --notebook-dir="$NOTEBOOK_DIR"
