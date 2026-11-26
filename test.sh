#!/bin/bash
set -e

DEV_DIR="$(xcode-select -p 2>/dev/null || true)"
if [[ "$DEV_DIR" == "/Library/Developer/CommandLineTools" ]]; then
    exec swift test \
        -Xswiftc -F -Xswiftc /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
        -Xlinker -F -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
        -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/Frameworks \
        -Xlinker -rpath -Xlinker /Library/Developer/CommandLineTools/Library/Developer/usr/lib \
        "$@"
else
    exec swift test "$@"
fi
