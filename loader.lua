-- Use this stable entry point: the bundle request gets a new cache key on every run.
local nonce = tostring(os.time()) .. "-" .. tostring(math.random(100000, 999999))
local url = "https://raw.githubusercontent.com/bevankeren/eldforge/refs/heads/main/main.lua?cache=" .. nonce
local source = game:HttpGet(url)
assert(type(source) == "string" and source ~= "", "Fluffy download returned no script")
local run, err = loadstring(source, "@Fluffy/main.lua")
assert(run, "Fluffy compile failed: " .. tostring(err))
return run()
