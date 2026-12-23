-- Parameterized MAME Lua Telemetry Logger for Clean-Room Mechanics Research
-- Usage:
--   1. Copy to research_sandbox/run_logger.lua
--   2. Configure target CPU tag, RAM addresses (found via MAME cheat/watch finder), and output path
--   3. Launch: mame -autoboot_script research_sandbox/run_logger.lua <rom_short_name>

local CONFIG = {
    output_csv = "research_sandbox/telemetry_capture.csv",
    cpu_tag = ":maincpu",
    space_name = "program",
    -- Parameterized RAM watches: name, hex address, size ("u8" | "u16" | "u32" | "s16")
    watches = {
        { name = "gauge_val", addr = 0x000000, size = "u16" },
        { name = "speed_val", addr = 0x000000, size = "u16" },
        { name = "timer_val", addr = 0x000000, size = "u16" },
        { name = "score_val", addr = 0x000000, size = "u32" },
    },
    -- Optional input port tags to log button state bitmasks
    input_ports = { ":P1" },
    max_frames = 36000, -- 10 minutes at 60fps safety cap
}

local frame_count = 0
local file = io.open(CONFIG.output_csv, "w")
assert(file, "Failed to open output CSV: " .. CONFIG.output_csv)

local headers = { "frame" }
for _, port in ipairs(CONFIG.input_ports) do
    table.insert(headers, "port_" .. port:gsub("[^%w]", ""))
end
for _, w in ipairs(CONFIG.watches) do
    table.insert(headers, w.name)
end
file:write(table.concat(headers, ",") .. "\n")

local function read_watch(space, watch)
    if watch.addr == 0 then return 0 end
    if watch.size == "u8" then return space:read_u8(watch.addr)
    elseif watch.size == "u16" then return space:read_u16(watch.addr)
    elseif watch.size == "s16" then return space:read_i16(watch.addr)
    elseif watch.size == "u32" then return space:read_u32(watch.addr)
    end
    return 0
end

emu.register_frame_done(function()
    if frame_count >= CONFIG.max_frames then return end
    local cpu = manager.machine.devices[CONFIG.cpu_tag]
    if not cpu then return end
    local space = cpu.spaces[CONFIG.space_name]
    if not space then return end

    local row = { tostring(frame_count) }
    for _, port_tag in ipairs(CONFIG.input_ports) do
        local port = manager.machine.ioport.ports[port_tag]
        table.insert(row, port and tostring(port:read()) or "0")
    end
    for _, w in ipairs(CONFIG.watches) do
        table.insert(row, tostring(read_watch(space, w)))
    end

    file:write(table.concat(row, ",") .. "\n")
    frame_count = frame_count + 1
    if frame_count % 300 == 0 then
        file:flush()
    end
end, "telemetry_frame_logger")

emu.register_stop(function()
    if file then
        file:flush()
        file:close()
    end
end)
