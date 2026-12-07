sub init()
    m.items = m.top.FindNode("items")
    m.bar = m.top.FindNode("bar")
    m.top.ObserveField("focusedChild", "highlight")
end sub

sub build()
    m.items.RemoveChildrenIndex(m.items.GetChildCount(), 0)
    x = 0
    for each title in m.top.tabs
        width = 64 + Len(title) * 16
        item = m.items.CreateChild("Group")
        item.translation = [x, 0]
        pill = item.CreateChild("Poster")
        pill.SetFields({ uri: "pkg:/images/ui/capsule.9.png", width: width, height: 60, blendColor: "0x151517FF", opacity: 0 })
        label = item.CreateChild("Label")
        label.SetFields({ text: title, width: width, height: 60, horizAlign: "center", vertAlign: "center", font: "font:SmallBoldSystemFont", color: "0xFFFFFFFF" })
        x = x + width + 6
    end for
    ' Centre the capsule on the screen, 6 px of glass around the pills.
    total = x - 6
    left = Int((1920 - total) / 2)
    if left < 520 then left = 520
    m.items.translation = [left, 28]
    m.bar.translation = [left - 6, 22]
    m.bar.width = total + 12
    highlight()
end sub

sub highlight()
    focused = m.top.IsInFocusChain()
    for i = 0 to m.items.GetChildCount() - 1
        item = m.items.GetChild(i)
        pill = item.GetChild(0)
        label = item.GetChild(1)
        isSelected = i = m.top.selected
        pill.opacity = 0
        label.color = "0xFFFFFFFF"
        if isSelected and focused then
            pill.blendColor = "0xFFFFFFFF"
            pill.opacity = 1
            label.color = "0x000000FF"
        else if isSelected then
            pill.blendColor = "0x151517FF"
            pill.opacity = 1
            label.color = "0x4C8DFFFF"
        end if
    end for
end sub

function onKeyEvent(key as String, press as Boolean) as Boolean
    if not press then return false
    count = m.items.GetChildCount()
    if key = "left" and m.top.selected > 0 then
        m.top.selected = m.top.selected - 1
        return true
    else if key = "right" and m.top.selected < count - 1 then
        m.top.selected = m.top.selected + 1
        return true
    else if key = "down" or key = "OK" then
        m.top.enter = true
        return true
    end if
    return false
end function
