local view = dofile("lib/view.lua")

ui.window("Lifeline", function()
    local api = hs.UI
    local controller = api.plugins.Get("script:lifeline")
    if controller then view.draw(controller, api) end
end)
