#!/usr/bin/env bash
# =============================================================================
# install_aider.sh -- install aider for the aider function in bash_function.sh
#
#   install_aider.sh [--no-confs]
#
# Installs (or updates) aider in its own isolated environment, the same way
# aider's own `aider-install` does (with uv), and puts the `aider` command in
# $AIDER_INSTALL_DIR, or ~/.local/bin if that isn't set. Then links the
# example config files in confs/ into your home directory, leaving alone any
# you already have (--no-confs skips this).
#
# uv is installed with your default python (pip install --user). If that
# python won't allow it, uv goes into a throwaway virtual environment in a
# temporary directory instead, deleted again afterwards. Either way aider
# itself lives in uv's tool directory (~/.local/share/uv/tools by default).
#
# Nothing is added to your PATH or ~/.bashrc: the aider function calls aider
# by its full path.
#
# Environment (all optional):
#   AIDER_INSTALL_DIR  where the aider command goes (default: ~/.local/bin)
#   PYTHON             python used to install uv (default: python3)
# =============================================================================
set -euo pipefail

script_dir="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
repo_root="$(dirname "$script_dir")"
install_dir="${AIDER_INSTALL_DIR:-$HOME/.local/bin}"
link_confs=1

die() { echo "install_aider.sh: $*" >&2; exit 1; }

case "${1:-}" in
    "") ;;
    --no-confs) link_confs=0 ;;
    -h|--help) awk 'NR > 2 { if (/^# =====/) exit; sub(/^# ?/, ""); print }' "$0"; exit 0 ;;
    *) die "unknown option: $1 (see: $0 --help)" ;;
esac

python="$(command -v "${PYTHON:-python3}")" ||
    die "no ${PYTHON:-python3} found; set PYTHON to a python 3.8+ interpreter"
[[ "$python" == /* ]] || python="$PWD/$python"

tmp=""
trap '[[ -z "$tmp" ]] || rm -rf "$tmp"' EXIT

# uv_bin <python>: the uv executable that this python's uv package provides.
# Run from / so that nothing in the current directory can shadow the module.
uv_bin() {
    local bin
    bin=$(cd / && "$1" -c 'import uv; print(uv.find_uv_bin())' 2>/dev/null) &&
        [[ -x "$bin" ]] && echo "$bin"
}

# ---------------------------------------------------------------------------
# 1. Get uv: default python first, a temporary virtual environment if not.
# ---------------------------------------------------------------------------
if uv=$(uv_bin "$python"); then
    echo "Using the uv that $python already has."
else
    echo "Installing uv with $python (pip install --user uv)..."
    if pip_log=$("$python" -m pip install --user --quiet uv 2>&1) && uv=$(uv_bin "$python"); then
        :
    else
        echo "$python won't install uv for your user, so using a temporary virtual environment instead."
        tmp=$(mktemp -d "${TMPDIR:-/tmp}/install_aider.XXXXXX")
        if ! venv_log=$("$python" -m venv "$tmp/venv" 2>&1) ||
           ! venv_log=$("$tmp/venv/bin/python" -m pip install --quiet uv 2>&1) ||
           ! uv=$(uv_bin "$tmp/venv/bin/python"); then
            printf '%s\n' "pip install --user said:" "$pip_log" "" \
                          "The temporary virtual environment said:" "$venv_log" >&2
            die "could not install uv with $python. Install pip (or python3-venv) for it, or set PYTHON to another python."
        fi
    fi
fi

# ---------------------------------------------------------------------------
# 2. Install aider, exactly as aider-install would, but with the command put
#    in $install_dir, and without `uv tool update-shell` editing ~/.bashrc.
# ---------------------------------------------------------------------------
echo "Installing aider into $install_dir (this can take a minute)..."
mkdir -p "$install_dir"
UV_TOOL_BIN_DIR="$install_dir" "$uv" tool install --force --python python3.12 --with pip aider-chat@latest
[[ -x "$install_dir/aider" ]] || die "uv finished, but there is no aider at $install_dir/aider"
echo "Installed: $("$install_dir/aider" --version 2>/dev/null || echo aider) at $install_dir/aider"
echo "(There is no need to add $install_dir to your PATH; the aider function calls it by its full path.)"

# ---------------------------------------------------------------------------
# 3. Link the example configs where aider looks for them.
# ---------------------------------------------------------------------------
if (( link_confs )); then
    echo "Linking config files into $HOME:"
    for f in .aider.conf.yml .aider.model.metadata.json .aider.model.settings.yml; do
        src="$script_dir/confs/$f"
        dest="$HOME/$f"
        if [[ -L "$dest" && "$(readlink -f "$dest")" == "$(readlink -f "$src")" ]]; then
            echo "  $dest already links to this repository"
        elif [[ -e "$dest" || -L "$dest" ]]; then
            echo "  $dest already exists, left it alone (compare it with $src)"
        else
            ln -s "$src" "$dest"
            echo "  linked $dest"
        fi
    done
fi

# ---------------------------------------------------------------------------
# 4. Check the pre-fetched model lists are there. They are not copied into
#    the cache: the aider function reads them directly until its first
#    refresh, and a fresh copy in the cache would delay that refresh by a day.
# ---------------------------------------------------------------------------
for service in desy blablador; do
    lists=("$repo_root/service_descriptions/${service}"_*.json)
    if [[ -e "${lists[-1]}" ]]; then
        echo "Model list for $service until the first refresh: ${lists[-1]#"$repo_root/"}"
    else
        echo "Note: no pre-fetched $service model list in $repo_root/service_descriptions;" \
             "model names for $service will be known after the first refresh (run: refresh_models)."
    fi
done

if ! "$repo_root/secret.sh" list 2>/dev/null | grep -qx desy; then
    echo "Note: no DESY key is stored yet. Store one with: $repo_root/secret.sh set desy"
fi
echo "Done. The aider function from $script_dir/bash_function.sh will use this aider."
