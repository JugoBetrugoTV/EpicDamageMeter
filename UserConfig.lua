--[[
    EpicDamageMeter - UserConfig
    ----------------------------------------------------------------------
    For clients that do not restore saved variables.

    The WoW Forever beta writes addon settings at logout and never reads
    them back, so nothing set in the options panel survives a reload there.
    It is not this addon: BugGrabber's own session counter stands at 1 on
    that install while reading 4 and 53 on the Classic Era and Anniversary
    installs beside it. A counter that only ever increments cannot stay at
    1 unless the previous value is never read.

    This file is different. It is an addon file, not a saved variable, so
    the client loads it at every start. Anything set here is applied after
    the database is built and outranks whatever the (unreadable) saved
    variables held.

    On a healthy client leave this file alone -- the options panel and the
    saved variables do their job, and nothing here is needed.

    ----------------------------------------------------------------------
    HOW TO PIN THE WINDOW

    1. Move and size the window the way you want it.
    2. Type:  /edm savepos
       It prints a ready-made block with your current numbers.
    3. Paste that block over the `window` entry below and reload.

    Only the fields you set are applied; the rest stay as they were.
]]

local _, EDM = ...

EDM.UserConfig = {

    -- Pin the main window. Remove or comment out to let the addon manage it.
    -- window = {
    --     point    = "BOTTOMRIGHT",
    --     relPoint = "BOTTOMRIGHT",
    --     x        = -405.8,
    --     y        = 78.3,
    --     width    = 300,
    --     height   = 200,
    --     scale    = 1.0,
    -- },

}
