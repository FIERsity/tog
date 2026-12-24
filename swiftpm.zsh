#!/bin/zsh
# Keep the build database out of synced Documents folders and separate each checkout.
set -euo pipefail
export PATH=/usr/bin:/bin:/usr/sbin:/sbin
cd "$(dirname "$0")"
checkout=$(printf '%s' "$PWD" | shasum -a 256 | cut -c1-16)
scratch="$HOME/Library/Developer/Xcode/DerivedData/Tog-$checkout"
action=$1
shift
case $action in
    build|test) exec xcrun swift "$action" --scratch-path "$scratch" --disable-automatic-resolution -c release "$@" ;;
    scratch) print -r -- "$scratch" ;;
    *) echo "Use build, test or scratch" >&2; exit 1 ;;
esac
