NAME    := great-theft-auto-7
BUILD   := build
LOVE    ?= love
SOURCES := main.lua conf.lua CHANGELOG.md src lib assets

.PHONY: run check audit wiki wiki-portraits wiki-music fmt build windows clean

run:            ## Run the game
	$(LOVE) .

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

# Windows: love.exe with the game glued on, plus LÖVE's DLLs, zipped. Unzip on Windows and double-click
# great-theft-auto-7.exe; nothing else to install. The LÖVE runtime is downloaded once into build/.
LOVE_WIN     := love-11.5-win64
LOVE_WIN_URL := https://github.com/love2d/love/releases/download/11.5/$(LOVE_WIN).zip
WIN_DIR      := $(BUILD)/windows/$(NAME)

windows:        ## Package a Windows build: build/$(NAME)-windows.zip (unzip, run $(NAME).exe)
	mkdir -p $(BUILD)/windows
	rm -f $(BUILD)/$(NAME).love $(BUILD)/$(NAME)-windows.zip && rm -rf $(WIN_DIR)
	zip -q -9 -r $(BUILD)/$(NAME).love $(SOURCES) -x '*.gitkeep' -x '*/README.md'
	test -f $(BUILD)/$(LOVE_WIN).zip || curl -fsSL -o $(BUILD)/$(LOVE_WIN).zip $(LOVE_WIN_URL)
	rm -rf $(BUILD)/windows/$(LOVE_WIN) && unzip -q -o $(BUILD)/$(LOVE_WIN).zip -d $(BUILD)/windows
	mkdir -p $(WIN_DIR)
	cat $(BUILD)/windows/$(LOVE_WIN)/love.exe $(BUILD)/$(NAME).love > $(WIN_DIR)/$(NAME).exe
	cp $(BUILD)/windows/$(LOVE_WIN)/*.dll $(BUILD)/windows/$(LOVE_WIN)/license.txt $(WIN_DIR)/
	cd $(BUILD)/windows && zip -q -9 -r ../$(NAME)-windows.zip $(NAME)
	@echo "Built $(BUILD)/$(NAME)-windows.zip"

clean:
	rm -rf $(BUILD)
