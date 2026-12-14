ACTIONS_LINK := $(HOME)/.config/devdeck/actions

.PHONY: run app install link

# Dev run (inherits your terminal env; use `make app && open build/DevDeckBuild.app` to test the real launchd env).
run: link
	swift run DevDeck

app: link
	scripts/build-app.sh

install: link
	scripts/build-app.sh --install

# Point the app's default actions folder at this repo's actions/.
link:
	@mkdir -p $(dir $(ACTIONS_LINK))
	@if [ ! -e "$(ACTIONS_LINK)" ]; then ln -s "$(CURDIR)/actions" "$(ACTIONS_LINK)"; echo "Linked $(ACTIONS_LINK) -> $(CURDIR)/actions"; fi
