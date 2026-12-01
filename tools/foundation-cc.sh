#!/bin/sh
set -eu

for arg do
    if [ "$arg" = -c ]; then
        exec $SINTY_NATIVE_CC $SINTY_NATIVE_FLAGS "$@"
    fi
done
exec $SINTY_NATIVE_CC $SINTY_NATIVE_FLAGS "$@" $SINTY_NATIVE_OBJECTS $SINTY_NATIVE_LIBS
