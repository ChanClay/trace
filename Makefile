APP_NAME := Trace
BUILD_DIR := build

.PHONY: build run install clean package release

build:
	./build.sh

run: build
	open build/$(APP_NAME).app

install: build
	cp -R build/$(APP_NAME).app /Applications/

package:
	./package.sh

release:
	./release.sh

clean:
	rm -rf $(BUILD_DIR) dist
