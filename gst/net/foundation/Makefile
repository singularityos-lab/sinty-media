BUILD_DIR ?= build
FOUNDATION ?= foundationc-selfhost
ZIG ?= zig
CFLAGS ?= -O3

ifeq ($(origin CC),default)
CC = $(ZIG) cc
endif

out := $(abspath $(BUILD_DIR))
core := $(out)/lib/libsinty_net.a
sources := $(wildcard src/*.fn) foundation.package foundation.lock
linker := ../../../tools/foundation-cc.sh
archiver := ../../../tools/foundation-ar.sh

.PHONY: all check

all: $(core)

check:
	$(FOUNDATION) lint .

$(core): $(sources) Makefile $(linker) $(archiver)
	SINTY_NATIVE_ZIG="$(ZIG)" SINTY_NATIVE_CC="$(CC)" \
		SINTY_NATIVE_FLAGS="$(CPPFLAGS) $(CFLAGS) -flto=thin -fno-semantic-interposition -ffp-contract=off" \
		SINTY_NATIVE_OBJECTS="" SINTY_NATIVE_LIBS="" \
		FOUNDATION_C_COMPILER="$(abspath $(linker))" FOUNDATION_ARCHIVER="$(abspath $(archiver))" \
		$(FOUNDATION) build-library . -o "$(out)" --kind static --pic --backend c
