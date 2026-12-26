-- Evaluate source bindings because Hyprland exposes opaque dispatcher IDs.
local config, controller = assert(arg[1]), assert(arg[2])
local bindings = {}
local boolean_options = {
  "mouse", "repeating", "locked", "release", "non_consuming", "transparent",
  "ignore_mods", "dont_inhibit", "long_press", "submap_universal", "click",
  "drag", "allow_input_capture",
}

-- Integer keys stay nil so ipairs over a stubbed query, such as
-- hl.get_layers(), terminates instead of spinning forever.
local noop
noop = setmetatable({}, {
  __index = function(_, key)
    if type(key) == "number" then return nil end
    return noop
  end,
  __call = function() return noop end,
})

-- Queries find nothing here: no monitor, window or workspace is open yet. A
-- stub in their place would count as found and then fail in calculations.
local function query(name)
  if name:match("s$") then return function() return {} end end
  return function() return nil end
end

local dispatcher
dispatcher = setmetatable({}, {
  __index = function() return dispatcher end,
  __call = function() return function() end end,
})

local function options_lua(options)
  local fields = {
    "description = " .. string.format("%q", options.description or "CLIamp"),
  }
  for _, name in ipairs(boolean_options) do
    if type(options[name]) == "boolean" then
      fields[#fields + 1] = name .. " = " .. tostring(options[name])
    end
  end
  if type(options.device) == "table" then
    local device = {}
    if type(options.device.inclusive) == "boolean" then
      device[#device + 1] = "inclusive = " .. tostring(options.device.inclusive)
    end
    if type(options.device.list) == "table" then
      local names = {}
      for _, name in ipairs(options.device.list) do
        names[#names + 1] = string.format("%q", name)
      end
      device[#device + 1] = "list = { " .. table.concat(names, ", ") .. " }"
    end
    fields[#fields + 1] = "device = { " .. table.concat(device, ", ") .. " }"
  end
  return "{ " .. table.concat(fields, ", ") .. " }"
end

local function remember(keys, command, options)
  bindings[keys] = { command = command, options = options_lua(options or {}) }
  return noop
end

hl = setmetatable({
  dsp = setmetatable({ exec_cmd = function(command) return command end }, {
    __index = function() return dispatcher end,
  }),
  bind = remember,
  unbind = function(keys) bindings[keys] = nil end,
}, {
  __index = function(_, key)
    if type(key) == "string" and key:match("^get_") then return query(key) end
    return noop
  end,
})

local function load_config(path)
  local ok, error = pcall(dofile, path)
  if not ok then
    io.stderr:write("CLIamp binding scan failed: " .. tostring(error) .. "\n")
    os.exit(1)
  end
end

load_config(assert(os.getenv("OMARCHY_PATH"), "OMARCHY_PATH is required")
  .. "/default/hypr/bootstrap.lua")
load_config(config)

-- Returns the arguments after cliamp, or nil for any other command.
local function cliamp_args(command)
  if type(command) ~= "string" then return nil end
  command = command:gsub("['\"]", "") .. " "
  local args = command:match("^omarchy%-launch%-or%-focus%-tui%s+cliamp%s(.*)$")
    or command:match("^omarchy%-launch%-tui%s+cliamp%s(.*)$")
  return args and args:match("^%s*(.-)%s*$")
end

local function json_string(value)
  return '"' .. value:gsub('[%z\1-\31\\"]', function(char)
    return string.format("\\u%04x", char:byte())
  end) .. '"'
end

local keys = {}
for key, binding in pairs(bindings) do
  if cliamp_args(binding.command) then keys[#keys + 1] = key end
end
table.sort(keys)

-- The drop-down starts CLIamp with the flags of the user's own shortcut.
local launch_args = keys[1] and cliamp_args(bindings[keys[1]].command) or ""
local expressions = {
  string.format("_G.cliamp_launch_args = %q", launch_args),
}
local labels = {}
local command = string.format("function() dofile(%q).toggle() end", controller)
for _, key in ipairs(keys) do
  expressions[#expressions + 1] = string.format(
    "hl.unbind(%q); hl.bind(%q, %s, %s)",
    key, key, command, bindings[key].options
  )
  labels[#labels + 1] = json_string(key:gsub("%s*%+%s*", "+"))
end
io.write('{"expression":', json_string(table.concat(expressions, "; ")),
  ',"labels":[', table.concat(labels, ","), "]}\n")
