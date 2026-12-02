BUILD_DIR ?= build
FOUNDATION ?= $(if $(FOUNDATION_SDK_ROOT),$(FOUNDATION_SDK_ROOT)/bin/)foundationc-selfhost
FOUNDATION_SDK_ROOT := $(or $(FOUNDATION_SDK_ROOT),$(abspath $(dir $(shell command -v $(FOUNDATION)))/..))
CFLAGS ?= -O2
PKG_CONFIG ?= pkg-config

out := $(abspath $(BUILD_DIR))
project := foundation
sources := $(wildcard $(project)/src/*.fn) $(project)/foundation.package $(project)/foundation.lock
native := $(wildcard $(project)/native/*.c)
objects := $(patsubst $(project)/native/%.c,$(out)/%.o,$(native))
libs := gstreamer-app-1.0 gstreamer-allocators-1.0
linker := ../tools/foundation-cc.sh

.PHONY: all check

all: $(out)/bin/sinty-mediad

check:
	$(FOUNDATION) lint "$(project)"

$(out)/%.o: $(project)/native/%.c $(wildcard $(project)/native/*.h) Makefile
	mkdir -p "$(@D)"
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=gnu11 -I"$(FOUNDATION_SDK_ROOT)/runtime/include" 		$$($(PKG_CONFIG) --cflags $(libs)) -c "$<" -o "$@"

$(out)/bin/sinty-mediad: $(sources) $(objects) $(linker) Makefile
	mkdir -p "$(@D)"
	SINTY_NATIVE_CC="$(CC)" SINTY_NATIVE_FLAGS="$(CPPFLAGS) $(CFLAGS)" 		SINTY_NATIVE_LIBS="$(LDFLAGS) $$($(PKG_CONFIG) --libs $(libs)) $(LDLIBS)" 		SINTY_NATIVE_OBJECTS="$(objects)" FOUNDATION_C_COMPILER="$(abspath $(linker))" 		$(FOUNDATION) build "$(project)" -o "$@" --backend c

playfeed_project := $(out)/playfeed
playfeed_sources := $(addprefix $(project)/src/,wire.fn requests.fn packets.fn unix.fn)
playfeed_objects := $(addprefix $(out)/,playfeed.o memory.o unix.o wire.o)

.PHONY: playfeed check-playfeed
playfeed: $(out)/bin/playfeed

check-playfeed: $(playfeed_project)/src/main.fn
	$(FOUNDATION) lint "$(playfeed_project)"

$(playfeed_project)/src/main.fn: playfeed.fn $(playfeed_sources) $(project)/foundation.package $(project)/foundation.lock Makefile
	mkdir -p "$(@D)"
	cp $(project)/foundation.package $(project)/foundation.lock "$(@D)/.."
	cp $(playfeed_sources) "$(@D)"
	cp "$<" "$@"

$(out)/playfeed.o: playfeed.c Makefile
	mkdir -p "$(@D)"
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=gnu11 $$($(PKG_CONFIG) --cflags gstreamer-1.0) -c "$<" -o "$@"

$(out)/bin/playfeed: $(playfeed_project)/src/main.fn $(playfeed_objects) $(linker) Makefile
	mkdir -p "$(@D)"
	SINTY_NATIVE_CC="$(CC)" SINTY_NATIVE_FLAGS="$(CPPFLAGS) $(CFLAGS)" \
		SINTY_NATIVE_LIBS="$(LDFLAGS) $$($(PKG_CONFIG) --libs gstreamer-1.0) $(LDLIBS)" \
		SINTY_NATIVE_OBJECTS="$(playfeed_objects)" FOUNDATION_C_COMPILER="$(abspath $(linker))" \
		$(FOUNDATION) build "$(playfeed_project)" -o "$@" --backend c
