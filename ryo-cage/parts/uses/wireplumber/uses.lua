-- Which app uses the microphone, or a camera through PipeWire, now and last. It is written into a file of WirePlumber's
-- (wireplumber/ryo-uses in the state folder) for the desktop's part ryo-uses, which shows it in Settings: "microphone/obs"
-- is "now 1767340000" since then, and "1767340000" when it ended. Nothing of what is heard or seen is in it.

log = Log.open_topic ("s-ryo")
app = require ("ryo-app")
state = State ("ryo-uses")

-- So many are kept, as in ryo-uses.
local most = 64

local kept = state:load ()
-- What was in use when the session before ended.
for key, words in pairs (kept) do kept[key] = words:gsub ("^now ", "") end

local devices = ObjectManager {
  Interest { type = "node", Constraint { "media.class", "c", "Audio/Source", "Audio/Source/Virtual" } },
  Interest { type = "node", Constraint { "media.class", "=", "Video/Source" }, Constraint { "media.role", "=", "Camera" } },
}
local streams = ObjectManager {
  Interest { type = "node", Constraint { "media.class", "c", "Stream/Input/Audio", "Stream/Input/Video" } },
}
local links = ObjectManager { Interest { type = "link" } }
local clients = ObjectManager { Interest { type = "client" } }

local function by (om, id)
  return id and om:lookup { Constraint { "bound-id", "=", tonumber (id), type = "gobject" } }
end

local function now ()
  local found = {}
  for link in links:iterate () do
    local device = by (devices, link.properties["link.output.node"])
    local stream = by (streams, link.properties["link.input.node"])
    -- An app that only waits stays connected, and hears nothing.
    if device and stream and stream.state == "running" then
      local client = by (clients, stream.properties["client.id"])
      local name = client and app.names (client)[1]
      -- The desktop itself shows how loud the microphone is.
      if name and name:sub (1, 4) ~= "ryo-" then
        local what = device.properties["media.class"] == "Video/Source" and "camera/" or "microphone/"
        found[what .. name] = true
      end
    end
  end
  return found
end

local function forget ()
  local count, oldest, when = 0, nil, nil
  for key, words in pairs (kept) do
    count = count + 1
    local ended = tonumber (words)
    if ended and (when == nil or ended < when) then oldest, when = key, ended end
  end
  if count > most and oldest then kept[oldest] = nil end
end

local function look ()
  local found, news = now (), false
  for key in pairs (found) do
    if not (kept[key] or ""):find ("^now ") then
      kept[key] = "now " .. os.time ()
      news = true
      forget ()
    end
  end
  for key, words in pairs (kept) do
    if words:find ("^now ") and not found[key] then
      kept[key] = tostring (os.time ())
      news = true
    end
  end
  if news then state:save_after_timeout (kept) end
end

streams:connect ("object-added", function (_, node)
  node:connect ("state-changed", look)
  look ()
end)
streams:connect ("object-removed", look)
links:connect ("object-added", look)
links:connect ("object-removed", look)
for _, om in ipairs ({ clients, devices, streams, links }) do om:activate () end
