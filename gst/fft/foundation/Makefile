BUILD_DIR ?= build
FOUNDATION ?= foundationc-selfhost
ZIG ?= zig
CFLAGS ?= -O3

ifeq ($(origin CC),default)
CC = $(ZIG) cc
endif

out := $(abspath $(BUILD_DIR))
core := $(out)/lib/libsinty_fft.a
project := $(out)/foundation
manifests := foundation.package foundation.lock
sources := $(wildcard src/*.fn)
linker := ../../../tools/foundation-cc.sh
archiver := ../../../tools/foundation-ar.sh

.PHONY: all check

all: $(core)

check: $(project)/foundation.package
	$(FOUNDATION) lint "$(project)"

$(project)/foundation.package: $(sources) $(manifests) Makefile
	mkdir -p "$(project)/src"
	cp $(sources) "$(project)/src/"
	sed -e 's/F64/F32/g' -e 's/f64/f32/g' src/f64.fn > "$(project)/src/f32.fn"
	sed -e 's/F64/F32/g' -e 's/f64/f32/g' src/real-f64.fn > "$(project)/src/real-f32.fn"
	cp foundation.lock "$(project)/"
	cp foundation.package "$@"

$(core): $(project)/foundation.package $(linker) $(archiver)
	SINTY_NATIVE_ZIG="$(ZIG)" SINTY_NATIVE_CC="$(CC)" \
		SINTY_NATIVE_FLAGS="$(CPPFLAGS) $(CFLAGS) -flto=thin -ffp-contract=off" \
		SINTY_NATIVE_OBJECTS="" SINTY_NATIVE_LIBS="" \
		FOUNDATION_C_COMPILER="$(abspath $(linker))" FOUNDATION_ARCHIVER="$(abspath $(archiver))" \
		$(FOUNDATION) build-library "$(project)" -o "$(out)" --kind static --pic --backend c
