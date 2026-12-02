BUILD_DIR ?= build
FOUNDATION ?= foundationc-selfhost
CFLAGS ?= -O2

out := $(abspath $(BUILD_DIR))
core := $(out)/lib/libsinty_fft.a
sources := $(wildcard src/*.fn) foundation.package foundation.lock
linker := ../../../tools/foundation-cc.sh

.PHONY: all check

all: $(core)

check:
	$(FOUNDATION) lint .

$(core): $(sources) Makefile $(linker)
	SINTY_NATIVE_CC="$(CC)" SINTY_NATIVE_FLAGS="$(CPPFLAGS) $(CFLAGS) -ffp-contract=off" \
		SINTY_NATIVE_OBJECTS="" SINTY_NATIVE_LIBS="" \
		FOUNDATION_C_COMPILER="$(abspath $(linker))" FOUNDATION_ARCHIVER="$(AR)" \
		$(FOUNDATION) build-library . -o "$(out)" --kind static --pic --backend c
