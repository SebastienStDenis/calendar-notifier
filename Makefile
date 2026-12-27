.PHONY: help install ci-local

help:
	@echo "make install   Build the app and install it in ~/Applications"
	@echo "make ci-local  Test your pull requests on this Mac"

install:
	@scripts/install.sh

ci-local:
	@./ci-local
