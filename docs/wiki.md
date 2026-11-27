# The wiki

`docs/wiki` is the game's wiki for players: what is in the game and how it
works. Its pages are written by a tool from the game's own code, so the
numbers on them are the numbers in play, and a balance change shows up in
the wiki the next time it is written. Nobody edits a page by hand.

It covers the enemies (a page per enemy with its portrait, what it
carries, what it can do and how to beat it, and an index by where you meet
them: `docs/wiki/enemies/README.md`), the guns (`docs/wiki/weapons`) and
the abilities (`docs/wiki/abilities`) and the soundtracks (`docs/wiki/music`).

## Commands

- `make wiki` writes the pages (`luajit tools/wiki/run.lua`), headless, in
  a second or two. `luajit tools/wiki/run.lua --check` only says which are
  out of date.
- `make wiki-portraits` draws the pictures that are missing (guns,
  abilities, enemies), then writes the pages. `WIKI_ALL=1` draws them all
  again; `WIKI_ONLY="icons city karen"` only does those (the guns' and
  abilities' pictures, the city, and quest ids). It opens a small LÖVE
  window for a few minutes; `WIKI_ONLY=icons` takes seconds.
- `make wiki-music` records the soundtracks that changed or have no
  recording yet (`luajit tools/wiki/record.lua`), then writes the pages.
  `WIKI_ALL=1` records them all again. Half a minute, headless; it needs
  libsndfile (`apt install libsndfile1`, there on most Linux desktops).

The audit (`make audit`, docs/audit.md) flags a page that is out of date
and an enemy met in play with no page, so run `make wiki` (and
`make wiki-portraits` for a new enemy, `make wiki-music` for a new or
changed theme) before a pull request and commit `docs/wiki` with the change.

## Enemies: `wikiEnemies(add)`

Every feature with enemies answers `wikiEnemies(add)` (docs/features.md)
and calls `add({...})` once per page. The numbers come from the feature's
own constants, formatted into the text (`("%g"):format(...)`), never typed
in as literals: that is what keeps the wiki right. A number that is a
module's `local` either gets its `add` call in that file or becomes a field
of the module. The entry is added by the feature that draws the enemy (its
`drawBelowCars`/`drawAboveCars` draw the portrait). Police
(`src/features/police/init.lua`) is the worked example.

| Field | |
|---|---|
| `kind` | the kind its `serverEnemies` reports: the portrait is drawn from it |
| `id` | the page's name, when two pages share a kind (the kind with `/` as `-` otherwise) |
| `pick(e)` | true for the `serverEnemies` entry to draw (`e.id` is the enemy's own table): which of a shared kind is this page's, or when it looks itself (a droid out of its cloak) |
| `name`, `where`, `about` | what players call it, where and when you meet it, what it is like (required) |
| `quests` | the quest ids it is on, in story order; the first decides its section of the index. None for the city |
| `boss` | true for a boss |
| `scaling` | "boss", "enemy" or "none", when the default (boss for bosses, enemy on a quest) is wrong: the page's footnote on how its numbers grow (src/features/bosses) |
| `stats` | `{ label, value[, unit] }` rows: Health, Shield, Hits, Speed, Sight, how many |
| `weapons` | `{ name, text }`: each gun or attack, its damage, type, rate and range |
| `abilities`, `tips` | sentences: what it does, and how to beat it |
| `drops` | what it leaves |
| `dropsItems` | the guns and abilities it drops, as items (`{ Karen.uzi }`, "gun-uzi"): their pages say it drops them and link here |
| `portrait` | false for something the portrait run can't meet (a bot car, the dropship) |
| `portraitLayers` | "all" when its portrait needs what its feature draws under cars too (the portrait is drawn from `drawAboveCars` alone otherwise, so the level under it stays out) |
| `drawImmune` | true to draw it although it is always `immune` (VEX's projection) |

Write it the way CHANGELOG.md is written: for players, plain, short.

## Guns and abilities

Their pages need no hook: `tools/wiki/items.lua` reads every gun
(`weapons/guns.lua`) and every ability (`abilities/kinds.lua`), and their
numbers are the rows the shop's side panel shows (`shop/details.lua`) in
each tier, with the shop's prices (`shop/catalog.lua`). A new gun or
ability gets its page from `make wiki` and its picture, drawn with its
icon from `weapons/icons.lua` or `abilities/icons.lua`, from
`make wiki-portraits`. Where one is won comes from the enemy that drops
it: its `wikiEnemies` entry lists it in `dropsItems`. A gun or ability
that is only won (`unlock`, `unsold`) and that no entry drops is flagged.

## Portraits

`tools/wiki/portraits` is a LÖVE program (`make wiki-portraits` links it
and the game into `build/wiki-love`). It is the audit's headless game
(`tools/audit/harness.lua`) with LÖVE's real graphics put back: the city
first, then every quest toured the way the audit tours them
(`tools/audit/stages.lua`). The first time it meets an enemy that has a
page and no portrait, it walks the player up to it and draws only that
enemy's feature (its `drawAboveCars`, where bodies are, unless the entry
says `portraitLayers = "all"`), centred on it, on a plain ground, without
words or the flat bars over heads, and keeps only the shape the enemy is
(what is joined to it; a neighbour or a speech bubble is wiped). What is
painted and what is ground is told by drawing the same frame on black and
on white (the same dice for both): paint comes out the same on either,
whatever its colour, and faint cones and glows don't:
`docs/wiki/enemies/img/<id>.png`. Enemies the tours never
bring out (city events, an ability's horde, a fight's late waves) get a
scene in `tools/wiki/scenes.lua`.

## Soundtracks: `wikiMusic(add)`

Every feature that plays a theme answers `wikiMusic(add)` (docs/features.md)
and calls `add({...})` once per theme; the menu's two are added by
`tools/wiki/music.lua` itself, src/audio being no feature's. The page,
`docs/wiki/music/README.md`, lists them by the story arc of their quest,
in board order, the menu first. Borderline is the worked example.

| Field | |
|---|---|
| `id` | the recording's name, `docs/wiki/music/<id>.ogg` (the map's name, as a rule) |
| `name`, `about` | the theme's name and what it sounds like (required) |
| `quest` | the quest id it plays on: its section and its **Where** line come from it |
| `where` | the **Where** line, for a theme on no quest |
| `render` | the function that synthesises the loop, returning a SoundData (the theme's own `render`) |
| `intro` | the one that synthesises what plays once before the loop, if anything does (`renderIntro`) |
| `duration` | the loop's seconds, from the theme (`Theme.duration()`), never a literal |

`make wiki-music` (`tools/wiki/record.lua`) boots the game headless, plays
every theme the way the game does (`Synth.reseed()` first, so a theme comes
out the same whatever was rendered before it) and writes it as Ogg Vorbis
through libsndfile, mono at the synth's rate. Only the ones that sound
different from their recording are written again: the Ogg stream's serial
number is random, so encoding the same theme twice gives different bytes,
and `docs/wiki/music/recordings.txt` keeps a sum of each recording's
samples to compare against. A theme with no recording yet is listed by
`make wiki` and shows "not recorded yet" on the page.
