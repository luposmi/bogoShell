# Source from Bash to select the optional bogoShell Python environment.
quickshell_venv="${ILLOGICAL_IMPULSE_VIRTUAL_ENV:-${XDG_STATE_HOME:-$HOME/.local/state}/quickshell/.venv}"
if [[ "$quickshell_venv" == '~/'* ]]; then
    quickshell_venv="$HOME/${quickshell_venv:2}"
fi

quickshell_python=python3
if [[ -x "$quickshell_venv/bin/python3" ]]; then
    quickshell_python="$quickshell_venv/bin/python3"
fi
