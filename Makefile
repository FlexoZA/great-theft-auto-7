NAME    := great-theft-auto-7
BUILD   := build
LOVE    ?= love
SOURCES := main.lua conf.lua CHANGELOG.md src lib assets
WORLD   ?= world
IMAGE   ?= gta7-server

.PHONY: run server check audit wiki wiki-portraits wiki-music fmt build docker clean

run:            ## Run the game
	$(LOVE) .

server:         ## Run a headless dedicated server (docs/dedicated-server.md)
	GTA7_SERVER=1 GTA7_WORLD=$(WORLD) $(LOVE) .

check:          ## Lint with luacheck
	luacheck .

audit:          ## Rate this branch out of 10 against origin/staging (docs/audit.md)
	luajit tools/audit/run.lua --md build/audit/report.md

wiki:           ## Write the wiki's pages in docs/wiki from the game's code (docs/wiki.md)
	luajit tools/wiki/run.lua

wiki-portraits: ## Draw the wiki's missing pictures: guns, abilities, enemies (WIKI_ALL=1 for all, WIKI_ONLY="icons city karen" for some)
	rm -rf $(BUILD)/wiki-love && mkdir -p $(BUILD)/wiki-love
	ln -s ../../tools/wiki/portraits/main.lua ../../tools/wiki/portraits/conf.lua ../../src ../../lib ../../assets \
		$(BUILD)/wiki-love/
	$(LOVE) $(BUILD)/wiki-love
	luajit tools/wiki/run.lua

wiki-music:     ## Record the wiki's soundtracks in docs/wiki/music, the themes that changed (WIKI_ALL=1 for all)
	luajit tools/wiki/record.lua $(if $(WIKI_ALL),--all)
	luajit tools/wiki/run.lua

fmt:            ## Format with stylua (if installed)
	stylua .

build: clean    ## Package a .love archive into build/
	mkdir -p $(BUILD)
	zip -9 -r $(BUILD)/$(NAME).love $(SOURCES) -x '*.gitkeep' -x '*/README.md'
	@echo "Built $(BUILD)/$(NAME).love"

docker:         ## Build the dedicated server image
	docker build -t $(IMAGE) .

clean:
	rm -rf $(BUILD)
