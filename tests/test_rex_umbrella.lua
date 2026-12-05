package.path = "lua/?.lua;" .. package.path

local plugin = require("rex_umbrella")

assert(type(plugin.setup) == "function")
plugin.setup()

print("Module loads and setup runs")
