#!/bin/sh
set -eu

for arg do
    if [ "$arg" = -c ]; then
        exec $SINTY_CAST_CC $SINTY_CAST_FLAGS "$@"
    fi
done
exec $SINTY_CAST_CC $SINTY_CAST_FLAGS "$@" $SINTY_CAST_OBJECTS $SINTY_CAST_LIBS
