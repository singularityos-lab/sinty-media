BUILD_DIR ?= build
FOUNDATION ?= foundationc-selfhost
CFLAGS ?= -O2
PKG_CONFIG ?= pkg-config

out := $(abspath $(BUILD_DIR))
core := $(out)/core/lib/libsinty_dsd.a
libs := gstreamer-audio-1.0
sources := $(wildcard src/*.fn) foundation.package foundation.lock
linker := ../tools/foundation-cc.sh

.PHONY: all check

all: $(out)/libgstdsd.so

check:
	$(FOUNDATION) lint .

$(core): $(sources) Makefile $(linker)
	SINTY_NATIVE_CC="$(CC)" SINTY_NATIVE_FLAGS="$(CPPFLAGS) $(CFLAGS)" \
		SINTY_NATIVE_OBJECTS="" SINTY_NATIVE_LIBS="" \
		FOUNDATION_C_COMPILER="$(abspath $(linker))" FOUNDATION_ARCHIVER="$(AR)" \
		$(FOUNDATION) build-library . -o "$(out)/core" --kind static --pic --backend c

$(out)/plugin.o: native/plugin.c $(core) $(CONFIG_HEADER) Makefile
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=gnu11 -fPIC -I"$(out)/core/include" \
		$(if $(CONFIG_HEADER),-include "$(CONFIG_HEADER)") \
		$$($(PKG_CONFIG) --cflags $(libs)) -c "$<" -o "$@"

$(out)/libgstdsd.so: $(out)/plugin.o $(core) native/exports.map
	$(CC) $(LDFLAGS) -shared -Wl,--no-undefined -Wl,--version-script,native/exports.map \
		-o "$@" $(out)/plugin.o "$(core)" $$($(PKG_CONFIG) --libs $(libs)) -lm -pthread $(LDLIBS)
