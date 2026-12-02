BUILD_DIR ?= build
FOUNDATION ?= $(if $(FOUNDATION_SDK_ROOT),$(FOUNDATION_SDK_ROOT)/bin/)foundationc-selfhost
FOUNDATION_SDK_ROOT := $(or $(FOUNDATION_SDK_ROOT),$(abspath $(dir $(shell command -v $(FOUNDATION)))/..))
CFLAGS ?= -O2
PKG_CONFIG ?= pkg-config

out := $(abspath $(BUILD_DIR))
common := ../sinty-mediad
project := $(CURDIR)
wire := ../media-wire
sources := $(wildcard src/*.fn $(wire)/src/*.fn) foundation.package foundation.lock \
	$(wire)/foundation.package $(wire)/foundation.lock
common_objects := $(addprefix $(out)/,gst.o memory.o unix.o wire.o)
objects := $(out)/plugin.o $(out)/state.o $(common_objects)
core := $(out)/core/lib/libsinty_media_plugin.a
libs := gstreamer-base-1.0 gstreamer-app-1.0 gstreamer-allocators-1.0
linker := ../tools/foundation-cc.sh
exports := native/exports.map

.PHONY: all check

all: $(out)/libgstsintymedia.so

check:
	$(FOUNDATION) lint "$(project)"

$(core): $(sources) $(linker) Makefile
	SINTY_NATIVE_CC="$(CC)" SINTY_NATIVE_FLAGS="$(CPPFLAGS) $(CFLAGS)" \
		SINTY_NATIVE_LIBS="" SINTY_NATIVE_OBJECTS="" FOUNDATION_C_COMPILER="$(abspath $(linker))" \
		FOUNDATION_ARCHIVER="$(AR)" $(FOUNDATION) build-library "$(project)" -o "$(out)/core" --kind static --pic --backend c

$(out)/plugin.o: native/plugin.c $(CONFIG_HEADER) Makefile
	mkdir -p "$(@D)"
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=gnu11 -fPIC 		$(if $(CONFIG_HEADER),-include "$(CONFIG_HEADER)") 		$$($(PKG_CONFIG) --cflags $(libs)) -c "$<" -o "$@"

$(out)/state.o: native/state.c Makefile
	mkdir -p "$(@D)"
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=gnu11 -fPIC -c "$<" -o "$@"

$(common_objects): $(out)/%.o: $(common)/native/%.c $(wildcard $(common)/native/*.h) Makefile
	mkdir -p "$(@D)"
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=gnu11 -fPIC -I"$(FOUNDATION_SDK_ROOT)/runtime/include" 		$$($(PKG_CONFIG) --cflags $(libs)) -c "$<" -o "$@"

$(out)/libgstsintymedia.so: $(objects) $(core) $(exports)
	$(CC) $(LDFLAGS) -shared -Wl,--no-undefined -Wl,--version-script,"$(exports)" 		-o "$@" $(objects) -Wl,--whole-archive "$(core)" -Wl,--no-whole-archive 		$$($(PKG_CONFIG) --libs $(libs)) -lm -pthread $(LDLIBS)
