# SPDX-License-Identifier: MPL-2.0

.PHONY: test test-app test-site mac sim device launch-mac launch-phone launch-tablet package

test: test-app test-site

test-app:
	sh app/Tests/run.sh
	python3 app/scripts/test_signing.py

test-site:
	node --check site/public/app.js
	python3 site/tests/test_site.py

mac:
	./app/scripts/build.sh mac

sim:
	./app/scripts/build.sh sim

device:
	./app/scripts/build.sh device

launch-mac:
	./app/scripts/launch.sh mac

launch-phone:
	./app/scripts/launch.sh phone

launch-tablet:
	./app/scripts/launch.sh tablet

package:
	python3 app/scripts/package.py
