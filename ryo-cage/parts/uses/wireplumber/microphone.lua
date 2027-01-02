-- Which apps may hear the microphone. Settings writes it where Linux keeps what an app may do (the permission store of
-- the portals, table "devices", entry "microphone": "no" for an app's name; the name "*" is every app). An app that may
-- not doesn't see any microphone, from the moment that is written, also in the middle of a recording.

log = Log.open_topic ("s-ryo")
lutils = require ("linking-utils")
app = require ("ryo-app")
store = Plugin.find ("portal-permissionstore")
denied = {}

local function read (permissions)
  denied = {}
  for app, words in pairs (permissions or {}) do
    for _, word in pairs (words) do
      if word == "no" then denied[app] = true end
    end
  end
end

local function may (client, denied)
  if denied["*"] then return false end
  for _, name in ipairs (app.names (client)) do
    if denied[name] then return false end
  end
  return true
end

local managers = {}
local function manager (rest)
  local pm = PermissionManager ()
  pm:set_default_permissions (rest)
  pm:add_interest_match (function (_, client, _)
    return may (client, denied) and rest or Perm.NONE
  end, Interest { type = "node", Constraint { "media.class", "c", "Audio/Source", "Audio/Source/Virtual" } })
  pm:activate (Features.ALL, function (_, e)
    if e then log:warning ("the microphone can't be kept from apps: " .. tostring (e)) end
  end)
  table.insert (managers, pm)
  return pm
end
-- The same rights as WirePlumber gives (client/find-default-access.lua, find-flatpak-access.lua), and the microphone apart.
local usual = manager (Perm.ALL)
local sandboxed = manager (Perm.RX)

SimpleEventHook {
  name = "ryo/microphone",
  after = { "client/find-config-access", "client/find-portal-access" },
  before = { "client/find-flatpak-access", "client/find-default-access" },
  interests = { EventInterest { Constraint { "event.type", "=", "select-access" } } },
  execute = function (event)
    if event:get_data ("permission-manager") ~= nil or event:get_data ("default-permissions") ~= nil then return end
    local client = event:get_subject ()
    local access = client:get_property ("pipewire.access")
    if access == "flatpak" and client:get_property ("media.category") ~= "Manager" then
      event:set_data ("permission-manager", sandboxed)
    elseif access ~= "restricted" and access ~= "portal" then
      event:set_data ("permission-manager", usual)
    end
  end
}:register ()

-- PipeWire cuts a recording off by itself when its app may not hear any more, and WirePlumber doesn't notice: it believes
-- that they are still connected, and would never connect them again. So that is forgotten for every app whose answer changed.
local clients = ObjectManager { Interest { type = "client" } }
clients:activate ()
local function again (before)
  local events = Plugin.find ("standard-event-source")
  local items = events:call ("get-object-manager", "session-item")
  for link in items:iterate { type = "SiLink" } do
    local to = link.properties:get_int ("in.item.id")
    local stream = items:lookup { Constraint { "id", "=", to, type = "gobject" } }
    local owner = stream and stream.properties["client.id"]
    local client = owner and clients:lookup { Constraint { "bound-id", "=", owner, type = "gobject" } }
    if client and may (client, before) ~= may (client, denied) then
      lutils:get_flags (to).peer_id = nil
      link:remove ()
    end
  end
  events:call ("schedule-rescan", "linking")
end

if store ~= nil then
  read (store:call ("lookup", "devices", "microphone"))
  store:connect ("changed", function (_, tab, id, _, permissions)
    if tab == "devices" and id == "microphone" then
      local before = denied
      read (permissions)
      for _, pm in ipairs (managers) do pm:update_permissions () end
      again (before)
    end
  end)
else
  log:warning ("there is no permission store: every app hears the microphone")
end
