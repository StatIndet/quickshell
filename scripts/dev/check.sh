#!/usr/bin/env bash
set -euo pipefail
script_dir=$(CDPATH='' cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
repo_root=$(CDPATH='' cd -- "${script_dir}/../.." && pwd)
build_root=${CLAVIS_BUILD_DIR:-${repo_root}/build}
cd "${repo_root}"
# shellcheck source=scripts/dev/files.sh
source "${script_dir}/files.sh"

scope=changed
native=false
case "${1:-}" in
    '') ;;
    --full) scope=all; native=true ;;
    --native) native=true ;;
    -h|--help)
        printf 'Usage: %s [--native|--full]\nDefault: changed files; --native: also build/CTest; --full: all lint/build/CTest.\n' "$0"
        exit 0 ;;
    *) printf 'error: unknown option: %s\n' "$1" >&2; exit 2 ;;
esac
[[ $# -le 1 ]] || exit 2

require() {
    command -v "$1" >/dev/null 2>&1 || {
        printf 'error: %s required (Arch package: %s)\n' "$1" "$2" >&2
        exit 127
    }
}

# Keep successful output short, retain full failed diagnostics on disk.
log_dir=$(mktemp -d "${TMPDIR:-/tmp}/clavis-check.XXXXXX")
keep_logs=false
trap 'status=$?; if (( status == 0 )) && ! ${keep_logs}; then rm -rf -- "${log_dir}"; else printf "check: logs: %s\n" "${log_dir}" >&2; fi' EXIT
step() {
    local label=$1
    shift
    printf 'check: %s\n' "${label}"
    if "$@" >"${log_dir}/${label}.log" 2>&1; then
        if [[ ${label} == qml-lint ]]; then
            local warnings
            warnings=$(grep -c '^Warning:' "${log_dir}/${label}.log" || true)
            if (( warnings > 0 )); then
                printf 'check: qml-lint completed with %d advisory warnings; see log\n' "${warnings}"
                keep_logs=true
            fi
        elif [[ ${label} == tests ]]; then
            tail -n 6 "${log_dir}/${label}.log"
        fi
        return 0
    else
        local status=$?
        tail -n 60 "${log_dir}/${label}.log" >&2
        printf 'check: %s failed (exit %d)\n' "${label}" "${status}" >&2
        return "${status}"
    fi
}

step whitespace git diff --check HEAD
mapfile -d '' -t files < <(clavis_files "${scope}")
cpp_files=() shell_files=() python_files=()
qml=false
catalog=false
for file in "${files[@]}"; do
    # Include deletions when deciding whether native build/tests are affected.
    case ${file} in
        core/*|CMakeLists.txt|VERSION|*.cmake|tests/qml/*|scripts/release.py|scripts/install/*|install.sh|tests/test_release.py|tests/test_installer.py|packaging/*) native=true ;;
    esac
    case ${file} in
        Common/settings-routes.json|Common/generated/SearchCatalog.js|Modules/ControlCenter/*.qml|scripts/system/hypr-actions.json|scripts/dev/generate-search-catalog.py|tests/test_search_catalog.py) catalog=true ;;
    esac
    [[ -f ${file} ]] || continue
    case ${file} in
        build/*|generated/*|third-party/*|vendor/*) continue ;;
    esac
    case ${file} in
        *.qml) qml=true ;;
        *.cpp|*.h|*.hpp) cpp_files+=("${file}") ;;
        *.sh|*.sh.in|*/PKGBUILD.in|*.install) shell_files+=("${file}") ;;
        *.py) python_files+=("${file}") ;;
    esac
done
if ${qml}; then
    # Even --full avoids imposing a formatter migration on legacy QML.
    step qml-format "${script_dir}/format-qml.sh" --check
fi
if (( ${#cpp_files[@]} )); then
    require clang-format clang
    step cpp-format clang-format --dry-run --Werror "${cpp_files[@]}"
fi
if (( ${#shell_files[@]} )); then
    require shellcheck shellcheck
    for file in "${shell_files[@]}"; do bash -n "${file}"; done
    step shell-lint shellcheck -s bash -x "${shell_files[@]}"
fi
if (( ${#python_files[@]} )); then
    require python3 python
    step python-syntax python3 -c 'import pathlib, sys; [compile(pathlib.Path(p).read_bytes(), p, "exec") for p in sys.argv[1:]]' "${python_files[@]}"
fi
# Existing black-box script tests need no CMake/native build.
if ! ${native}; then
    matugen_test=false
    hypr_config_test=false
    display_test=false
    for file in "${files[@]}"; do
        case "${file}" in
            scripts/theme/*|scripts/lib/matugen-registry.sh|tests/test_matugen_registry.sh|scripts/lib/clavis-paths.sh) matugen_test=true ;;
            scripts/system/hypr*.py|tests/test_hypr_config.py) hypr_config_test=true; display_test=true ;;
            scripts/system/display_preview.py|tests/test_display_preview.py|tests/fixtures/hyprctl) display_test=true ;;
        esac
    done
    if ${matugen_test}; then
        require matugen matugen
        require jq jq
        step matugen_registry bash tests/test_matugen_registry.sh
    fi
    if ${hypr_config_test}; then step hypr_config python3 tests/test_hypr_config.py; fi
    if ${display_test}; then step display_preview python3 tests/test_display_preview.py; fi
fi
if ${catalog} && ! ${native}; then
    step search-catalog python3 "${script_dir}/generate-search-catalog.py"
    step search-catalog-contracts python3 tests/test_search_catalog.py
fi
if ${native}; then
    require cmake cmake
    require ninja ninja
    step configure cmake -S "${repo_root}" -B "${build_root}" -G Ninja \
        -DCMAKE_BUILD_TYPE="${CLAVIS_BUILD_TYPE:-Debug}" -DBUILD_TESTING=ON
    step build cmake --build "${build_root}"
    step tests ctest --test-dir "${build_root}" --output-on-failure --no-tests=error
fi
if ${qml}; then
    lint_args=()
    [[ ${scope} != all ]] || lint_args+=(--all)
    step qml-lint "${script_dir}/lint-qml.sh" "${lint_args[@]}"
fi
printf 'check: passed (%s scope)\n' "${scope}"
