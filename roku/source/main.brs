' Flooded Stream for Roku: entry point. All of the app lives in the SceneGraph components.
sub Main(args as Dynamic)
    screen = CreateObject("roSGScreen")
    port = CreateObject("roMessagePort")
    screen.SetMessagePort(port)

    ' Shared by the scene, screens and list items; added before any of them is created so they can observe them.
    globals = screen.GetGlobalNode()
    globals.AddField("epgTask", "node", false)     ' the running EpgTask, if the account has guide data
    globals.AddField("playingUrl", "string", false) ' the channel playing (or last played)
    globals.AddField("clock", "integer", false)    ' bumped every 30 seconds so "now" displays refresh
    globals.clock = CreateObject("roDateTime").AsSeconds()

    screen.CreateScene("MainScene")
    screen.Show()

    while true
        msg = Wait(0, port)
        if type(msg) = "roSGScreenEvent" and msg.IsScreenClosed() then return
    end while
end sub
