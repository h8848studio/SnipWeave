# Bash 3 compatible. Wire and Keychain are standalone test executables.
collect_swift() {
  local LC_ALL=C path
  for path in "$1"/*; do
    case "$path" in Tests/Wire|Tests/Keychain) continue ;; esac
    if [[ -L "$path" ]]; then
      echo "Unexpected source symlink: $path" >&2
      return 1
    elif [[ -d "$path" ]]; then
      collect_swift "$path" || return 1
    elif [[ -f "$path" && "$path" == *.swift ]]; then
      sources+=("$path")
    fi
  done
}
sources=()
collect_swift Sources
[[ -f Sources/main.swift ]] || { echo 'Missing Sources/main.swift' >&2; exit 1; }
if [[ "${1:-}" == --tests ]]; then
  count=${#sources[@]}
  collect_swift Tests
  (( ${#sources[@]} > count )) || { echo 'Missing test sources' >&2; exit 1; }
fi
