#!/bin/zsh
set -euo pipefail
cd "${0:A:h}"
clang -fobjc-arc -Wall -Wextra -Wno-unused-parameter -I../src test_zip.m ../src/zipwriter.c -framework Cocoa -lz -o /tmp/securezip-tests
/tmp/securezip-tests
