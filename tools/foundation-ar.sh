#!/bin/sh
exec "${SINTY_NATIVE_ZIG:-zig}" ar "$@"
