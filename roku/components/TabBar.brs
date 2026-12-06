sub init()
    m.items = m.top.FindNode("items")
    m.top.ObserveField("focusedChild", "highlight")
end sub

sub build()
    m.items.RemoveChildrenIndex(m.items.GetChildCount(), 0)
    x = 0
    for each title in m.top.tabs
        width = 60 + Len(title) * 17
        item = m.items.CreateChild("Group")
        item.translation = [x, 0]
        pill = item.CreateChild("Rectangle")
        pill.SetFields({ width: width, height: 64, color: "0x4C8DFFFF", opacity: 0 })
        label = item.CreateChild("Label")
        label.SetFields({ text: title, width: width, height: 64, horizAlign: "center", vertAlign: "center", font: "font:SmallBoldSystemFont", color: "0x8B91A1FF" })
        underline = item.CreateChild("Rectangle")
        underline.SetFields({ width: width - 40, height: 4, translation: [20, 70], color: "0x4C8DFFFF", visible: false })
        x = x + width + 12
    end for
    highlight()
end sub

sub highlight()
    focused = m.top.IsInFocusChain()
    for i = 0 to m.items.GetChildCount() - 1
        item = m.items.GetChild(i)
        isSelected = i = m.top.selected
        item.GetChild(0).opacity = 0
        if isSelected and focused then item.GetChild(0).opacity = 1
        color = "0x8B91A1FF"
        if isSelected then color = "0xE8EAF0FF"
        if isSelected and focused then color = "0x0F1115FF"
        item.GetChild(1).color = color
        item.GetChild(2).visible = isSelected and not focused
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
