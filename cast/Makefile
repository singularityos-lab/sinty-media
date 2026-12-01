BUILD_DIR ?= build
PREFIX ?= /usr/local
FOUNDATION ?= $(if $(FOUNDATION_SDK_ROOT),$(FOUNDATION_SDK_ROOT)/bin/)foundationc-selfhost
FOUNDATION_SDK_ROOT := $(or $(FOUNDATION_SDK_ROOT),$(abspath $(dir $(shell command -v $(FOUNDATION)))/..))
CFLAGS ?= -O2
PKG_CONFIG ?= pkg-config
WAYLAND_SCANNER ?= wayland-scanner

out := $(abspath $(BUILD_DIR))
manifest := foundation/foundation.package foundation/foundation.lock
sources := $(wildcard foundation/src/*.fn) capture.fn hardware.fn native_memory.fn options.fn stream.fn
protocol := ../protocols/wlr-screencopy-unstable-v1.xml
header := $(out)/wlr-screencopy-unstable-v1-client-protocol.h
objects := $(addprefix $(out)/,wayland.o wlr-screencopy.o vaenc.o v4l2enc.o)
cast_pkgs := wayland-client libva libva-drm
foundation_env = SINTY_NATIVE_CC="$(CC)" SINTY_NATIVE_FLAGS="$(CPPFLAGS) $(CFLAGS)" \
	SINTY_NATIVE_LIBS="$(LDFLAGS) $$($(PKG_CONFIG) --libs $(cast_pkgs)) $(LDLIBS)" \
	SINTY_NATIVE_OBJECTS="$(objects)" FOUNDATION_C_COMPILER="$(abspath ../tools/foundation-cc.sh)"

.PHONY: all cast cast-audio cast-hwtest check test install

all: cast cast-audio cast-hwtest

cast: $(out)/bin/sinty-cast

cast-audio: $(out)/bin/sinty-cast-audio

cast-hwtest: $(out)/bin/sinty-cast-hwtest

check: $(out)/capture/src/main.fn $(out)/capture/tests/cast.fn $(out)/hwtest/src/main.fn
	$(FOUNDATION) lint "$(out)/capture"
	$(FOUNDATION) lint "$(out)/hwtest"

test: $(out)/capture/src/main.fn $(out)/capture/tests/cast.fn $(objects)
	$(foundation_env) $(FOUNDATION) test "$(out)/capture" --backend c

$(out)/capture/tests/cast.fn: tests/cast.fn
	mkdir -p "$(@D)"
	cp "$<" "$@"

$(out)/capture/src/main.fn: main.fn $(sources) $(manifest) Makefile
	mkdir -p "$(@D)" "$(@D)/../tests"
	cp $(manifest) "$(@D)/.."
	printf "\ntest_source tests\n" >> "$(@D)/../foundation.package"
	cp $(sources) "$(@D)"
	cp "$<" "$@"

$(out)/hwtest/src/main.fn: hwtest.fn $(sources) $(manifest) Makefile
	mkdir -p "$(@D)" "$(@D)/../tests"
	cp $(manifest) "$(@D)/.."
	printf "\ntest_source tests\n" >> "$(@D)/../foundation.package"
	cp $(sources) "$(@D)"
	cp "$<" "$@"

$(header): $(protocol)
	mkdir -p "$(@D)"
	$(WAYLAND_SCANNER) client-header "$<" "$@"

$(out)/wlr-screencopy.c: $(protocol)
	mkdir -p "$(@D)"
	$(WAYLAND_SCANNER) private-code "$<" "$@"

$(out)/wlr-screencopy.o: $(out)/wlr-screencopy.c
	$(CC) $(CPPFLAGS) $(CFLAGS) $$($(PKG_CONFIG) --cflags wayland-client) -c "$<" -o "$@"

$(out)/wayland.o: wayland.c wl.h $(header)
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=gnu11 -I"$(out)" -I"$(FOUNDATION_SDK_ROOT)/runtime/include" \
		$$($(PKG_CONFIG) --cflags wayland-client) -c "$<" -o "$@"

$(out)/vaenc.o: vaenc.c vaenc.h
	mkdir -p "$(@D)"
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=gnu11 $$($(PKG_CONFIG) --cflags libva libva-drm) -c "$<" -o "$@"

$(out)/v4l2enc.o: v4l2enc.c v4l2enc.h
	mkdir -p "$(@D)"
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=gnu11 -c "$<" -o "$@"

$(out)/bin/sinty-cast: $(out)/capture/src/main.fn $(objects) ../tools/foundation-cc.sh
	mkdir -p "$(@D)"
	$(foundation_env) $(FOUNDATION) build "$(out)/capture" -o "$@" --backend c

$(out)/bin/sinty-cast-hwtest: $(out)/hwtest/src/main.fn $(objects) ../tools/foundation-cc.sh
	mkdir -p "$(@D)"
	$(foundation_env) $(FOUNDATION) build "$(out)/hwtest" -o "$@" --backend c

$(out)/bin/sinty-cast-audio: audio.c
	mkdir -p "$(@D)"
	$(CC) $(CPPFLAGS) $(CFLAGS) -std=gnu11 $$($(PKG_CONFIG) --cflags libpipewire-0.3) \
		"$<" -o "$@" $(LDFLAGS) $$($(PKG_CONFIG) --libs libpipewire-0.3) $(LDLIBS)

install: cast cast-audio
	install -D -m 0755 "$(out)/bin/sinty-cast" "$(DESTDIR)$(PREFIX)/bin/sinty-cast"
	install -D -m 0755 "$(out)/bin/sinty-cast-audio" "$(DESTDIR)$(PREFIX)/bin/sinty-cast-audio"
