#!/usr/bin/env bash
# Cloud Agent install script for REP (Reproducible Experiment Platform).
#
# REP is a 2016-era Python 2.7 scientific stack with heavily pinned, legacy
# dependencies (numpy 1.10, scipy 0.17, scikit-learn 0.17.1, matplotlib 1.5.1,
# theano 0.8.2, ...). Those exact builds no longer resolve on modern PyPI or
# conda-forge, so we recreate the intended environment with Miniconda using
# Anaconda's archived `free`/`main` channels plus pinned pip wheels.
#
# The script is idempotent: it can run repeatedly against a warm or partially
# prepared machine without re-doing completed work.
set -euo pipefail

REP_ROOT="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONDA_HOME="${CONDA_HOME:-$HOME/miniconda}"
REP_ENV_NAME="rep_py2"

FREE_CHANNEL="https://repo.anaconda.com/pkgs/free"
MAIN_CHANNEL="https://repo.anaconda.com/pkgs/main"

echo ">>> [1/6] Installing Miniconda (if needed) at $CONDA_HOME"
if [ ! -x "$CONDA_HOME/bin/conda" ]; then
    tmp_installer="$(mktemp --suffix=.sh)"
    curl -fsSL https://repo.anaconda.com/miniconda/Miniconda3-latest-Linux-x86_64.sh -o "$tmp_installer"
    bash "$tmp_installer" -b -p "$CONDA_HOME"
    rm -f "$tmp_installer"
fi

# shellcheck disable=SC1091
source "$CONDA_HOME/etc/profile.d/conda.sh"
conda config --set always_yes yes --set changeps1 no >/dev/null 2>&1 || true

echo ">>> [2/6] Accepting Terms of Service for archived Anaconda channels"
conda tos accept --override-channels --channel "$MAIN_CHANNEL" >/dev/null 2>&1 || true
conda tos accept --override-channels --channel "$FREE_CHANNEL" >/dev/null 2>&1 || true

echo ">>> [3/6] Creating conda env '$REP_ENV_NAME' with pinned scientific stack"
if ! conda env list | awk '{print $1}' | grep -qx "$REP_ENV_NAME"; then
    conda create -n "$REP_ENV_NAME" --override-channels -c "$FREE_CHANNEL" -c "$MAIN_CHANNEL" \
        python=2.7 numpy=1.10.4 scipy=0.17.0 pandas=0.17.1 scikit-learn=0.17.1 \
        matplotlib=1.5.1 six=1.10.0
fi

echo ">>> [3b/6] Installing Jupyter/plotting stack from archived channels (py2-compatible builds)"
conda install -n "$REP_ENV_NAME" --override-channels -c "$FREE_CHANNEL" -c "$MAIN_CHANNEL" \
    notebook=4.2.1 ipykernel=4.3.1 bokeh=0.11.1

conda activate "$REP_ENV_NAME"

echo ">>> [4/6] Installing legacy pip dependencies"
# ML backends & tooling. --no-deps preserves the pinned scientific stack above.
#   * xgboost 0.4a30 (the requirements pin) ships no buildable wheel/lib on
#     modern toolchains; 0.72.1 is the last py2.7 manylinux wheel and REP's
#     wrapper only touches the stable low-level Booster API.
pip install --no-input \
    "nose==1.3.7" "nose-parameterized==0.5.0" "requests==2.9.1" \
    "neurolab==0.3.5" "mpld3==0.2" "pybrain==0.3" \
    "theano==0.8.2" "downhill==0.4.0"
pip install --no-input --no-deps "theanets==0.7.3" "hep_ml==0.4" "xgboost==0.72.1"

echo ">>> [5/6] Installing 'climate' compatibility shim (upstream package was removed)"
# theanets 0.7.3 imports climate.get_logger; the climate package was deleted
# from PyPI and GitHub, so we install a tiny shim providing that API.
CLIMATE_SHIM_DIR="$CONDA_HOME/envs/$REP_ENV_NAME/_climate_shim"
if ! python -c "import climate" >/dev/null 2>&1; then
    mkdir -p "$CLIMATE_SHIM_DIR/climate"
    cat > "$CLIMATE_SHIM_DIR/setup.py" <<'PYEOF'
from setuptools import setup
setup(name='climate', version='0.4.6', packages=['climate'],
      description='Minimal compatibility shim for the removed climate package '
                  '(provides the API theanets 0.7.3 relies on).')
PYEOF
    cat > "$CLIMATE_SHIM_DIR/climate/__init__.py" <<'PYEOF'
"""Minimal shim replacing the removed `climate` helper library.

theanets 0.7.3 only uses ``climate.get_logger``; the other small helpers are
kept for compatibility with any other legacy imports.
"""
import logging as _logging

__version__ = '0.4.6'


def get_logger(name=None):
    logger = _logging.getLogger(name)
    if not logger.handlers:
        logger.addHandler(_logging.NullHandler())
    return logger


def enable_default_logging(level=_logging.INFO, stream=None):
    _logging.basicConfig(level=level, stream=stream,
                         format='%(levelname)s %(name)s: %(message)s')
    return get_logger()


def add_arg(*args, **kwargs):
    return None


def add_group(*args, **kwargs):
    return None


def parse_args(*args, **kwargs):
    import argparse
    return argparse.Namespace()


class _Flags(object):
    def __getattr__(self, item):
        return None


flags = _Flags()
PYEOF
    pip install --no-input "$CLIMATE_SHIM_DIR"
fi

echo ">>> [6/6] Installing REP itself (editable) and configuring headless matplotlib"
pip install --no-input --no-deps -e "$REP_ROOT"
mkdir -p "$HOME/.config/matplotlib"
echo 'backend: agg' > "$HOME/.config/matplotlib/matplotlibrc"

echo ">>> Verifying installation"
python - <<'PYEOF'
import rep
from rep.estimators import (SklearnClassifier, XGBoostClassifier,
                            TheanetsClassifier, NeurolabClassifier,
                            PyBrainClassifier)
from rep.metaml import FoldingClassifier
from rep.report.metrics import RocAuc
import numpy, scipy, pandas, sklearn, matplotlib, xgboost, theano, theanets
print("REP %s ready | numpy %s scipy %s pandas %s sklearn %s xgboost %s theano %s"
      % (rep.__version__, numpy.__version__, scipy.__version__, pandas.__version__,
         sklearn.__version__, xgboost.__version__, theano.__version__))
PYEOF

echo ">>> REP environment install complete."
