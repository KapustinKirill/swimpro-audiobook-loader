APP_NAME := SwimPro Audiobook Loader
VERSION := 0.1.0

.PHONY: app package run install clean

app:
	./scripts/build_app.sh

package:
	./scripts/package_release.sh $(VERSION)

run: app
	open "dist/$(APP_NAME).app"

install: app
	cp -R "dist/$(APP_NAME).app" /Applications/

clean:
	rm -rf .build dist
