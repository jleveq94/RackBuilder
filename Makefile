# Shortcuts for the build script (see scripts/build-app.sh --help).
.PHONY: app install dmg test clean

app:
	./scripts/build-app.sh

install:
	./scripts/build-app.sh --install

dmg:
	./scripts/build-app.sh --dmg

test:
	swift test

clean:
	rm -rf build .build
