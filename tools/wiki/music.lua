-- The wiki's soundtracks (docs/wiki/music): every theme the game plays,
-- from the features' `wikiMusic` entries (docs/features.md, docs/wiki.md)
-- and the menu's own two (src/audio). The themes are synthesised in play
-- (src/audio/synth.lua), so their recordings are rendered by the game's own
-- code too: tools/wiki/record.lua (`make wiki-music`) plays each one
-- headless and writes it as Ogg Vorbis through libsndfile.

local Music = {}

Music.DIR = "docs/wiki/music"
Music.SUMS = Music.DIR .. "/recordings.txt" -- "<file> <sum>": what each recording was rendered from

local MENU = "Menu"

-- The menu's themes are src/audio's, which is no feature's to describe.
local function menuEntries()
  local Menu = require("src.audio.menu_theme")
  local Rap = require("src.audio.rap_theme")
  return {
    {
      id = "menu",
      name = "Great Theft Auto 7",
      where = "The title screen",
      about = "Retro metal at full gallop: a galloping riff, a double-kick section, then a lead that rides it out.",
      render = Menu.render,
      duration = Menu.duration(),
    },
    {
      id = "menu-rap",
      name = "Great Theft Auto 7 (inclusive mode)",
      where = "The title screen, in inclusive mode",
      about = "A boom-bap loop: sub bass and electric piano stabs under swung drums, a hook on top, a scratch "
        .. "on every turnaround and vinyl crackle over the lot.",
      render = Rap.render,
      duration = Rap.duration(),
    },
  }
end

local function nonEmpty(s)
  return type(s) == "string" and s:match("%S") ~= nil
end

--- Every track, checked: the menu's, then each feature's. Returns entries, problems.
function Music.collect(Features)
  local entries, problems, seen = {}, {}, {}
  local quests = Features.byName.quests
  local function check(e, where)
    if type(e) ~= "table" or type(e.id) ~= "string" or not e.id:match("^[%w-]+$") then
      problems[#problems + 1] = where .. ": a track without an id like \"map-name\""
      return
    end
    where = ("%s (%s)"):format(where, e.id)
    for _, field in ipairs({ "name", "about" }) do
      if not nonEmpty(e[field]) then
        problems[#problems + 1] = ("%s: no %s"):format(where, field)
      end
    end
    if type(e.render) ~= "function" or (e.intro ~= nil and type(e.intro) ~= "function") then
      problems[#problems + 1] = where .. ": render (and intro, if it has one) must be functions"
    end
    if type(e.duration) ~= "number" or e.duration <= 0 then
      problems[#problems + 1] = where .. ": no duration"
    end
    if e.quest and not (quests and quests.byId[e.quest]) then
      problems[#problems + 1] = ("%s: no quest %s"):format(where, tostring(e.quest))
    end
    if seen[e.id] then
      problems[#problems + 1] = ("%s: the track %s is %s's already"):format(where, e.id, seen[e.id])
      return
    end
    seen[e.id] = where
    entries[#entries + 1] = e
  end
  for _, e in ipairs(menuEntries()) do
    check(e, "src/audio")
  end
  for _, feature in ipairs(Features.list) do
    if feature.wikiMusic then
      local name = feature.name or "?"
      local ok, err = pcall(feature.wikiMusic, feature, function(e)
        check(e, ("%s's wikiMusic"):format(name))
      end)
      if not ok then
        problems[#problems + 1] = ("%s's wikiMusic failed: %s"):format(name, tostring(err))
      end
    end
  end
  return entries, problems
end

--- The recordings of `entry`: { file, render } for its intro (if any) and its loop.
function Music.files(entry)
  local files = {}
  if entry.intro then
    files[#files + 1] = { file = entry.id .. "-intro.ogg", render = entry.intro }
  end
  files[#files + 1] = { file = entry.id .. ".ogg", render = entry.render }
  return files
end

local function fileExists(path)
  local f = io.open(path, "rb")
  if f then
    f:close()
  end
  return f ~= nil
end

local function length(seconds)
  local s = math.floor(seconds + 0.5)
  return ("%d:%02d"):format(math.floor(s / 60), s % 60)
end

--- The soundtracks page. `ctx`: { notice, order (arcs in board order), questArc, quests }.
function Music.page(entries, ctx)
  local out = {}
  local function add(s)
    out[#out + 1] = s or ""
  end
  local function arcOf(e)
    return e.quest and ctx.questArc[e.quest] or MENU
  end
  add(ctx.notice)
  add()
  add("# Soundtracks")
  add()
  add("[Wiki](../README.md) / Soundtracks")
  add()
  add("Every theme in the game, by where it plays. The game writes its music as it loads, so these are "
    .. "recordings of the game's own code. Each theme loops; some play an intro once before the loop starts.")
  add()
  local order = { MENU }
  for _, arc in ipairs(ctx.order) do
    order[#order + 1] = arc
  end
  for _, arc in ipairs(order) do
    local here = {}
    for _, e in ipairs(entries) do
      if arcOf(e) == arc then
        here[#here + 1] = e
      end
    end
    if #here > 0 then
      add("## " .. arc)
      add()
      for _, e in ipairs(here) do
        add("### " .. e.name)
        add()
        add(e.about)
        add()
        local where = e.where
        if not where and e.quest then
          local q = ctx.quests.byId[e.quest]
          where = ("%s (%s)"):format(q.title, e.quest)
        end
        add(("- **Where**: %s"):format(where or "-"))
        add(("- **Loop**: %s"):format(length(e.duration)))
        local listen = {}
        for _, f in ipairs(Music.files(e)) do
          if fileExists(Music.DIR .. "/" .. f.file) then
            listen[#listen + 1] = ("[%s](%s)"):format(f.file:match("%-intro%.ogg$") and "intro" or "loop", f.file)
          end
        end
        add(("- **Listen**: %s"):format(#listen > 0 and table.concat(listen, ", ") or "not recorded yet"))
        add()
      end
    end
  end
  return table.concat(out, "\n")
end

--- The recordings among `entries` not made yet.
function Music.missing(entries)
  local missing = {}
  for _, e in ipairs(entries) do
    for _, f in ipairs(Music.files(e)) do
      if not fileExists(Music.DIR .. "/" .. f.file) then
        missing[#missing + 1] = f.file
      end
    end
  end
  return missing
end

-- Recording -----------------------------------------------------------------

local ffi = require("ffi")
local Synth = require("src.audio.synth")

local sndfile = nil
local function libsndfile()
  if sndfile == nil then
    ffi.cdef([[
      typedef struct SNDFILE_tag SNDFILE;
      typedef struct { int64_t frames; int samplerate; int channels; int format; int sections; int seekable; } SF_INFO;
      SNDFILE *sf_open(const char *path, int mode, SF_INFO *info);
      int sf_command(SNDFILE *sndfile, int command, void *data, int datasize);
      int64_t sf_write_short(SNDFILE *sndfile, const short *ptr, int64_t items);
      int sf_close(SNDFILE *sndfile);
      const char *sf_strerror(SNDFILE *sndfile);
    ]])
    local ok, lib = pcall(ffi.load, "sndfile")
    if not ok then
      ok, lib = pcall(ffi.load, "libsndfile.so.1")
    end
    sndfile = ok and lib or false
  end
  return sndfile or nil
end

local SFM_WRITE = 0x20
local SF_FORMAT_OGG_VORBIS = 0x200000 + 0x0060
local SFC_SET_VBR_ENCODING_QUALITY = 0x1300
local QUALITY = 0.4 -- Vorbis quality 0..1: ~50 kbit/s at the synth's rate, plenty for it

--- A sum of `sd`'s samples, to tell whether a theme sounds any different
--- from its recording without encoding it again (the Ogg stream's serial
--- number is random, so the same theme never encodes to the same bytes).
local function sum(sd)
  local ptr, n = ffi.cast("int16_t*", sd:getFFIPointer()), sd:getSampleCount()
  local a, b = 1, 0
  for i = 0, n - 1 do
    a = (a + ptr[i] + 32768) % 65521
    b = (b + a) % 65521
  end
  return ("%d-%d-%08x"):format(n, sd:getSampleRate(), b * 65536 + a)
end

local function readSums()
  local sums = {}
  local f = io.open(Music.SUMS, "rb")
  if f then
    for line in f:lines() do
      local file, s = line:match("^(%S+) (%S+)$")
      if file then
        sums[file] = s
      end
    end
    f:close()
  end
  return sums
end

local function encode(sd, path)
  local lib = libsndfile()
  local info = ffi.new("SF_INFO")
  info.samplerate, info.channels, info.format = sd:getSampleRate(), 1, SF_FORMAT_OGG_VORBIS
  local f = lib.sf_open(path, SFM_WRITE, info)
  if f == nil then
    error(("can't write %s: %s"):format(path, ffi.string(lib.sf_strerror(nil))), 0)
  end
  local q = ffi.new("double[1]", QUALITY)
  lib.sf_command(f, SFC_SET_VBR_ENCODING_QUALITY, q, ffi.sizeof("double"))
  local n = sd:getSampleCount()
  local wrote = lib.sf_write_short(f, ffi.cast("const short*", sd:getFFIPointer()), n)
  lib.sf_close(f)
  if tonumber(wrote) ~= n then
    error(("%s: wrote %d of %d samples"):format(path, tonumber(wrote), n), 0)
  end
end

--- Render every track and write the ones that sound different from their
--- recording (or have none), `all` to write them all again. Recordings of
--- tracks that are gone are removed. Returns the files written.
function Music.record(entries, all, log)
  if not libsndfile() then
    error("libsndfile is needed to write the recordings (apt install libsndfile1)", 0)
  end
  os.execute(("mkdir -p '%s'"):format(Music.DIR))
  local old, sums, wrote, wanted = readSums(), {}, {}, {}
  for _, e in ipairs(entries) do
    for _, f in ipairs(Music.files(e)) do
      local path = Music.DIR .. "/" .. f.file
      wanted[f.file] = true
      Synth.reseed()
      local sd = f.render()
      local s = sum(sd)
      if all or old[f.file] ~= s or not fileExists(path) then
        encode(sd, path)
        wrote[#wrote + 1] = f.file
        log(("wiki: recorded %s (%s)"):format(f.file, length(sd:getDuration())))
      end
      sums[#sums + 1] = f.file .. " " .. s
    end
  end
  for path in io.popen("ls " .. Music.DIR .. "/*.ogg 2>/dev/null"):lines() do
    if not wanted[path:match("[^/]+$")] then
      os.remove(path)
      log("wiki: removed " .. path .. " (not in the game any more)")
    end
  end
  table.sort(sums)
  local f = assert(io.open(Music.SUMS, "wb"))
  f:write(table.concat(sums, "\n"), "\n")
  f:close()
  return wrote
end

return Music
