#!/bin/bash
# SPDX-FileCopyrightText: 2026 Chili.CHIPS
#
# SPDX-License-Identifier: BSD-3-Clause
#
# Format our C and C++ in the project style (.clang-format at the root).
# Files: the tracked *.c, *.h, *.cpp, *.hpp (git ls-files); clang-format
# itself skips the third-party and generated ones in .clang-format-ignore.
#
# usage:  bash run-clang-format.sh            format every file in place
#         bash run-clang-format.sh --check    only report the files that are not
#                                             formatted; exit 1 if there are any
#
# Needs clang-format 21.1.8 (CLANG_FORMAT can override the command): another
# version may format some lines another way.

set -u
HERE=$(cd "$(dirname "$0")" && pwd)
ROOT=$(cd "$HERE/../.." && pwd)
CLANG_FORMAT=${CLANG_FORMAT:-clang-format-21}
command -v "$CLANG_FORMAT" >/dev/null || CLANG_FORMAT=clang-format
command -v "$CLANG_FORMAT" >/dev/null || { echo "run-clang-format: clang-format not found" >&2; exit 2; }
VERSION=$("$CLANG_FORMAT" --version)
case "$VERSION" in
  *" 21.1.8"*) ;;
  *) echo "run-clang-format: needs clang-format 21.1.8, found: $VERSION" >&2; exit 2 ;;
esac

MODE=fix
[ "${1:-}" = "--check" ] && MODE=check

cd "$ROOT" || exit 2
mapfile -t FILES < <(git ls-files '*.c' '*.h' '*.cpp' '*.hpp')

bad=0
for f in "${FILES[@]}"; do
  if [ "$MODE" = check ]; then
    "$CLANG_FORMAT" --dry-run -Werror "$f" 2>/dev/null || { echo "not formatted: $f"; bad=$((bad + 1)); }
  else
    "$CLANG_FORMAT" -i "$f" || bad=$((bad + 1))
  fi
done

if [ "$MODE" = check ]; then
  if [ $bad -gt 0 ]; then
    echo "run-clang-format: $bad file(s) not formatted: bash 6.build/sw_build/run-clang-format.sh"
    exit 1
  fi
  echo "run-clang-format: ${#FILES[@]} files checked, all formatted"
fi
[ $bad -eq 0 ]
