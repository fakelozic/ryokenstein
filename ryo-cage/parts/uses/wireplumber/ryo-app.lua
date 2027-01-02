-- What an app is called where Linux keeps what it may do (the permission store of the portals): in a sandbox by its own
-- name, which it can't choose; otherwise by what it says of itself, or its program's name.
local module = {}

local ways = { "pipewire.access.portal.app_id", "application.id", "application.process.binary" }

function module.names (client)
  local names = {}
  for _, way in ipairs (ways) do
    local name = client:get_property (way)
    if name ~= nil and name ~= "" then table.insert (names, name) end
  end
  return names
end

return module
