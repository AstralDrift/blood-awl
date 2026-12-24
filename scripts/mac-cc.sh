#!/bin/bash
# The C compiler scripts/build-mac.sh gives Blood: clang for LLVM IR, Zig's for C and the link.
own=1
for a in "$@"; do
  case $a in
  *.c) own=; break ;;
  -c | -S | -E | --version | -v | -print-*) own=2 ;;
  esac
done
[ "$own" != 2 ] || exec clang "$@"
args=()
for a in "$@"; do
  case $a in
  --target=arm64-apple-macos*) args+=(-target aarch64-macos.15.0) ;;
  -mcpu=apple-m1) args+=(-mcpu=apple_m1) ;;
  -- | -Wl,-x | -F/* | -Werror=frame-larger-than*) ;; # what Zig's cc does not take
  *) args+=("$a") ;;
  esac
done
# shellcheck disable=SC2086 # ZIG may be a command with arguments
exec $ZIG cc "${args[@]}"
