local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
TutorialGraph = assert(loadfile(root .. "/lua/a11y-graph-tutorial.lua"))()
DialogueGraph = assert(loadfile(root .. "/lua/a11y-graph-dialogue.lua"))()
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
local Nav = assert(loadfile(root .. "/lua/a11y-graph-nav.lua"))()
local Notices = assert(loadfile(root .. "/lua/a11y-notices.lua"))()
local checks, serial = 0, 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local function node(kind, props, children)
    serial = serial + 1
    local id = serial
    return setmetatable({ Type = kind, props = props or {}, children = children or {} },
        { __tostring = function() return kind .. ":" .. id end })
end
local function text(s, name) return node("TextBlock", { Text = s, Name = name }) end
local activated = {}
local function button(name, label, extra)
    local object = node("ls.LSButton", { Name = name }, label and { text(label) } or {})
    for k, v in pairs(extra or {}) do object.props[k] = v end
    return object
end
local now, published, queue, spoken = 0, nil, {}, {}
Ext = { Graph = {}, Loca = { GetTranslatedString = function(handle) return handle end } }
local canvas = node("Canvas")
Pad = { HUD_WIDGETS = { HotBar = true, NotificationWidget = true } }
function Ext.Graph.GetRoot() return canvas end
function Ext.Graph.Read(o, name)
    assert(not (o.Type == "ls.LSButton" and name == "Content"), "unreadable native button Content avoided")
    return o.props[name] ~= nil, o.props[name]
end
function Ext.Graph.Children(o) return o.children end
function Ext.Graph.IsAvailable() return true end
function Ext.Graph.IsKeyboardMode() return true end
function Ext.Graph.CanOwnInput() return true end
function Ext.Graph.FocusControl() return true end
function Ext.Graph.Activate(o) activated[#activated + 1] = o; return true end
function Host.time() return now end
function Host.speak(line, interrupt) spoken[#spoken + 1] = { text = line, interrupt = interrupt } end
function Host.log(err) error(err) end
function Host.trace() end
function Host.publish(context, keys) published = { context = context, keys = keys }; return true end
function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key end end
function Host.release() published, queue = nil, {} end
function Host.subscribe() return 1 end
function Host.unsubscribe() end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end
local function tick(nav) now = now + 100; nav.tick() end
local function key(nav, value)
    check(published ~= nil, "input context published")
    queue[#queue + 1] = { context = published.context, key = value }
    tick(nav)
end
local function last() return spoken[#spoken] and spoken[#spoken].text or "" end

-- The modal tutorial: hidden content does not claim the screen.
local title, body = text("Combat", "Title"), text("Press Space to end your turn.", "TutorialText")
local step = text("1/2")
local previous, nextPage = button(nil, nil), button(nil, nil)
local finish = button("TutorialFinishButton", "Continue")
local closeIcon = button(nil, nil)
local rootGrid = node("Grid", { Name = "Root", Visibility = "Collapsed" }, {
    closeIcon, title, node("StackPanel", { Name = "ProgressPanel" }, { step, previous, nextPage }), body, finish })
local tutorial = node("ls.UIWidget", { Name = "ModalTutorial", ContextName = "Tutorial", DataContext = node("gui::DCTutorial") }, { rootGrid })
local hotbar = node("ls.UIWidget", { Name = "HotBar" }, { button("slot", "Attack") })
local banner = node("Control", { Name = "Notifications" })
local side = node("ItemsControl", { Name = "SideTutorials" })
local notification = node("ls.UIWidget", { Name = "NotificationWidget", ContextName = "Notifications" }, { banner, side })
local idleRoll = node("ls.UIWidget", { Name = "ActiveRoll", ContextName = "ActiveRoll" })
canvas.children = { hotbar, notification, tutorial }
local none, reason = Host.snapshot()
check(none == nil and reason == "no supported screen", "a collapsed tutorial does not claim input")

rootGrid.props.Visibility = nil
-- Live 2026-11-20: ActiveRoll stays in the tree and ranks below a visible tutorial.
canvas.children = { hotbar, notification, idleRoll, tutorial }
local snapshot = assert(Host.snapshot())
check(snapshot.key == "Tutorial" and snapshot.title == "Combat", "visible tutorial recognized over the HUD")
check(entry(snapshot, "text").label == "Press Space to end your turn.", "body read without title or step")
check(entry(snapshot, "button/progress1").label == "Previous page" and entry(snapshot, "button/progress2").label == "Next page",
    "icon page buttons named")
check(entry(snapshot, "button/TutorialFinishButton").label == "Continue", "finish button uses its rendered label")
local unlabeled = 0
for _, row in ipairs(snapshot.entries) do if row.label == nil or row.label == "" then unlabeled = unlabeled + 1 end end
check(unlabeled == 0 and #snapshot.entries == 4, "unlabelled close icon skipped")
check(snapshot.back == nil, "Escape stays with the game's FinishTutorial binding")

local nav = Nav.new(Host, K)
nav.start(); tick(nav)
check(last() == "Combat. 1/2. Press Space to end your turn.", "opening speaks title, step and text once")
local count = #spoken
tick(nav)
check(#spoken == count, "an unchanged tutorial stays quiet")
local keys = {}
for _, k in ipairs(published.keys) do keys[k] = true end
check(not keys.ESCAPE, "Escape not claimed")
check(snapshot.initialKey == "button/TutorialFinishButton" and nav.status().focus == "button/TutorialFinishButton",
    "the cursor opens on the button that goes on")
key(nav, "HOME")
check(last():find("Press Space to end your turn.", 1, true), "the text is the row above the buttons, in the same stop: " .. last())
key(nav, "END")
check(last():find("Continue", 1, true), "End reaches the finish button")
key(nav, "RETURN")
check(activated[#activated] == finish, "Enter clicks the real finish button")
step.props.Text, body.props.Text = "2/2", "Spells cost actions."
finish.children = { text("Finish") }
tick(nav)
check(last() == "Combat. 2/2. Spells cost actions.", "the next page is spoken")
rootGrid.props.Visibility = "Collapsed"
canvas.children = { hotbar, notification, tutorial }
tick(nav)
check(not Host.snapshot(), "closing releases input")
nav.stop()

-- The tutorial popup: Escape presses its own Close.
local close = button("CloseBtn", "Close", { CommandParameter = "CloseWidget" })
local popup = node("ls.UIWidget", { Name = "TutorialPopup", ContextName = "TutorialPopupContext" }, { node("StackPanel", {}, {
    text("Jumping", "txt"), text("Jump over gaps."), button("journal", "Open in Journal"), close }) })
canvas.children = { hotbar, notification, popup }
snapshot = assert(Host.snapshot())
check(snapshot.key == "TutorialPopup" and snapshot.title == "Jumping", "popup recognized")
check(entry(snapshot, "text").stop == "text" and entry(snapshot, "button/journal").stop == "text",
    "the popup is one stop too: its text is the row above its buttons")
check(snapshot.back and not entry(snapshot, snapshot.back) and entry(snapshot, "button/journal"),
    "Escape maps to Close, which is no entry; Open in Journal stays")
check(Host.perform(snapshot.context, snapshot.back, "activate") and activated[#activated] == close, "Close activates")

-- Notifications are spoken when they appear, and again only after they went away.
-- The reader's own "[notices]" lines are collected; anything else logged is a failure.
local logged = {}
local function noticesLog(line)
    if type(line) == "string" and line:find("[notices]", 1, true) == 1 then logged[#logged + 1] = line; return end
    error(line)
end
local notices = Notices.new({ ui = Host.ui, keyboard = function() return true end, time = Host.time, log = noticesLog, sentences = Host.sentences,
    speak = function(line, interrupt) spoken[#spoken + 1] = { text = line, interrupt = interrupt } end,
    root = function() return canvas end, available = function() return true end })
local function pass() now = now + 300; notices.tick() end
count = #spoken
pass()
check(#spoken == count, "no notification, nothing said")
banner.children = { text("Quest updated"), text("Escape the Nautiloid") }
pass()
check(last() == "Quest updated. Escape the Nautiloid" and spoken[#spoken].interrupt == false,
    "banner spoken whole without interrupting")
pass()
check(#spoken == count + 1, "a banner still showing is not repeated")
side.children = { node("ContentPresenter", {}, { text("Hiding"), text("Press C to sneak.") }) }
pass()
check(last() == "Hiding. Press C to sneak.", "only the new side tutorial is spoken")
-- A hint whose keys are pictures, all of it in one Span as the game builds it (live 2026-12-25).
do
    local kept = side.children
    local function picture(shortcut) return node("InlineUIContainer", { Child = node("ContentControl", { Content = node("gui::VMInputEvent", { IEventID = 7, Shortcut = shortcut }) }) }) end
    side.children = { node("ContentPresenter", {}, { node("TextBlock", { Text = "Use   or  , to turn the camera.", Inlines = { node("Span", { Inlines = {
        node("Run", { Text = "Use " }), picture("DELETE"), node("Run", { Text = " or " }), picture("END"), node("Run", { Text = ", to turn the camera." }) } }) } }) }) }
    pass()
    check(last() == "Use DELETE or END, to turn the camera.", "a hint names its key pictures: " .. tostring(last()))
    -- The loading tips' way: the control has no content, its template draws the key and carries the event.
    local function drawn(shortcut) return node("InlineUIContainer", { Child = node("ContentControl", {}, { node("Border", {}, {
        node("TextBlock", { Text = shortcut, DataContext = node("ls.VMInputEvent", { IEventID = "HighlightCharacters", Shortcut = shortcut }) }) }) }) }) end
    side.children = { node("ContentPresenter", {}, { node("TextBlock", { Text = "Mark everyone with   and see them.", Inlines = { node("Span", { Inlines = {
        node("Span", { Inlines = { node("Run", { Text = "Mark everyone with " }) } }), drawn("Grave"),
        node("Span", { Inlines = { node("Run", { Text = " and see them." }) } }) } }) } }) }) }
    pass()
    check(last() == "Mark everyone with Grave and see them.", "a key drawn by a template is named too: " .. tostring(last()))
    -- A picture that is no key (the thieves' tools in the tip about locks) leaves its brackets empty.
    side.children = { node("ContentPresenter", {}, { text("Use your thieves' tools ( ) to pick a lock.") }) }
    pass()
    check(last() == "Use your thieves' tools to pick a lock.", "empty brackets are not read: " .. tostring(last()))
    side.children = {}; pass(); side.children = kept; pass()
end
banner.children = {}
pass()
banner.children = { text("Quest updated"), text("Escape the Nautiloid") }
pass()
check(last() == "Quest updated. Escape the Nautiloid", "a notification shown again is spoken again")
banner.props.Visibility = "Collapsed"
count = #spoken
pass()
check(#spoken == count, "a collapsed banner is silent")
-- The turn and fight-start banners are the combat module's to say (2026-12-04: each turn twice).
banner.props.Visibility = nil
local function shown(kind, ...)
    return node("Control", { DataContext = node("ls.VMNotification", { Type = kind }) }, { ... })
end
banner.children = { shown("ls::NotificationType::CombatTurn", text("Your turn"), text("Lae'zel")) }
pass()
check(#spoken == count, "the turn banner is left to the combat module: " .. last())
banner.children = { shown("CombatStarted", text("Fight!")) }
pass()
check(#spoken == count, "so is the fight's start")
banner.children = { shown("JournalUpdate", text("Quest updated")) }
pass()
check(last() == "Quest updated" and #spoken == count + 1, "other banners are still read: " .. last())
banner.children = {}
pass()

-- Ambient subtitles and overhead texts: only what is visible on screen.
banner.props.Visibility = nil
banner.children = {}
local subtitleText = text("")
local subtitleGrid = node("Grid", { Name = "InnerDialogSubtitle", Opacity = 0 }, { subtitleText })
local function list(...) return node("ItemsControl", {}, { ... }) end
local function message(s) return node("ContentPresenter", {}, { node("Grid", {}, { text(s, "TextContent") }) }) end
local barks, messages, damages = list(), list(), list()
local rolls = list()
local targetText = text("Target text")
local target = node("DockPanel", { Visibility = "Collapsed" }, { targetText })
local presenter = node("ContentPresenter", {}, { node("Canvas", {}, {
    node("StackPanel", {}, { barks, messages, damages, target, rolls }) }) })
local overhead = node("ls.UIWidget", { Name = "OverheadInfo", ContextName = "Overheads" }, { node("Grid", {}, {
    subtitleGrid, node("ItemsControl", {}, { presenter }) }) })
local options = node("ls.UIOptions", { ShowSubtitles = true })
overhead.props.DataContext = node("ls.DCOverheads", { CurrentPlayer = node("P", { UIOptions = options }) })
local activeDialogue = node("ls.VMDialogue", { BodyText = "" })
local dialogueModel = node("ls.DCDialogue", { CurrentPlayer = node("P", { SelectedCharacter = node("C", {
    PlayerCharacterProperties = node("PCP", { ActiveDialogue = activeDialogue }) }) }) })
local dialogueWidget = node("ls.UIWidget", { Name = "Dialogue", ContextName = "Dialogue", DataContext = dialogueModel })
canvas.children = { hotbar, notification, overhead, dialogueWidget }
count = #spoken
pass()
check(#spoken == count, "a faded-out subtitle is silent")
damages.children = { message("12") }
pass()
check(last() == "12", "damage number spoken")
local rollModel = node("ls.OverheadPassiveRoll", { Finished = false, Successful = false })
rolls.children = { node("ContentPresenter", { DataContext = rollModel }, { text("Saved!"), text("(Spread Infestation)") }) }
pass()
check(last() == "12", "a passive roll still rolling is not spoken")
rollModel.props.Finished, rollModel.props.Successful = true, true
pass()
check(last() == "Saved! (Spread Infestation)", "a finished passive roll is its own text, the outcome said once: " .. last())
-- Whose roll it is comes from the character's overheads it shows on; an initiative roll has no
-- outcome to say (2026-12-09: five "Initiative: 6. Success" without names).
-- The game's shape: the presenter holds EntityOverheads alone, and the character is its
-- TargetObject (a name on the presenter itself is what the test faked until 2026-12-10).
presenter.props.DataContext = node("ls.LocalPlayerEntityOverheads", { DisplayName = "Wrong",
    EntityOverheads = node("ls.EntityOverheads", { TargetObject = node("ls.VMCharacter", { Name = "Gale" }) }) })
local initiative = node("ls.OverheadPassiveRoll", { Finished = true, Successful = true, Type = "Initiative" })
rolls.children = { node("ContentPresenter", { DataContext = initiative }, { text("Initiative: 6") }) }
pass()
check(last() == "Gale. Initiative: 6", "an initiative roll names who rolled, without an outcome: " .. last())
presenter.props.DataContext, rolls.children = nil, {}
pass()
target.props.Visibility, targetText.props.Text = nil, "75% chance to hit"
pass()
check(last() == "75% chance to hit", "targeting text spoken while aiming")
target.props.Visibility = "Collapsed"
damages.children, rolls.children = {}, {}
count = #spoken
subtitleText.props.Text = "Astarion: Mind the <i>tadpole</i>."
pass()
check(#spoken == count, "a subtitle the game keeps hidden (subtitles off) is not spoken")
subtitleGrid.props.Opacity = 1
barks.children = { message("Mind the tadpole.") }
pass()
check(last() == "Astarion: Mind the tadpole." and spoken[#spoken].interrupt == false and #spoken == count + 1,
    "visible subtitle spoken as shown, and its bark not repeated")
pass()
check(#spoken == count + 1, "a subtitle still showing is not repeated")
subtitleGrid.props.Opacity = 0
barks.children = { message("Help me!") }
messages.children = { message("Hidden") }
pass()
check(last() == "Help me! Hidden", "overhead bark and status message spoken, the bark's own \"!\" ending its sentence: " .. last())
presenter.props.Visibility = "Collapsed"
barks.children = { message("Far away") }
count = #spoken
pass()
check(#spoken == count, "overheads of characters off screen are silent")
presenter.props.Visibility = nil
activeDialogue.props.BodyText = "Wake up."
barks.children = { message("Wake up.") }
messages.children = {}
pass()
check(#spoken == count, "a line the dialogue window shows is left to the dialogue reader")

-- On the pad the game shows the controller twins: other x:Names, the same ContextNames.
notification.props.Name, overhead.props.Name, dialogueWidget.props.Name = "Notification_c", "OverheadInfo_c", "Dialogue_c"
pass()
check(#spoken == count, "the dialogue line is still left to the dialogue reader on the pad")
banner.children = { text("Quest updated"), text("Find a healer") }
pass()
check(last() == "Quest updated. Find a healer" and #spoken == count + 1, "the controller banner is spoken")
barks.children = {}
subtitleText.props.Text, subtitleGrid.props.Opacity = "Lae'zel: Keep up.", 1
pass()
check(last() == "Lae'zel: Keep up." and #spoken == count + 2, "the controller subtitle is spoken")

-- Talk follows the game's Subtitles option, which the game ties to the dialogue window alone
-- and not to the chatter it draws overhead (2026-12-07); the rest overhead is read either way.
local function wasLogged(how, line)
    for _, entry in ipairs(logged) do
        if entry == "[notices] subtitles off, unsaid (" .. how .. "): " .. line then return true end
    end
end
options.props.ShowSubtitles = false
subtitleText.props.Text = "Lae'zel: Move."
local function line(kind, s)
    return node("ContentPresenter", { DataContext = node("ls.OverheadMessage", { Type = "ls::OverheadMessageType::" .. kind }) },
        { node("Grid", {}, { text(s, "TextContent") }) })
end
barks.children = { line("DialogueNPC", "Grmpf."), line("Dialogue", "We must find Halsin.") }
messages.children = { message("Sneaking") }
count = #spoken
pass()
check(last() == "Sneaking" and #spoken == count + 1, "subtitles off: only the status message is spoken: " .. last())
check(wasLogged("subtitle", "Lae'zel: Move.") and wasLogged("DialogueNPC", "Grmpf.")
    and wasLogged("Dialogue", "We must find Halsin."), "the unsaid talk is logged, the party's banter too")
local loggedBefore = #logged
pass()
check(#logged == loggedBefore, "talk still showing is logged once")
messages.children = { message("Sneaking"), line("Status", "Hidden"), line("DialogueNPC", "Help me!") }
pass()
check(last() == "Hidden" and #spoken == count + 2 and wasLogged("DialogueNPC", "Help me!"),
    "talk is known by its type wherever it shows; a status line is still read: " .. last())
options.props.ShowSubtitles = true
barks.children, messages.children = { line("Dialogue", "Over here.") }, { message("Sneaking") }
pass()
check(last():find("Over here.", 1, true) and last():find("Lae'zel: Move.", 1, true) and not last():find("Sneaking", 1, true),
    "subtitles on: talk is spoken again, the status message still showing is not repeated: " .. last())
-- Multiplayer: another player's character talks to someone; its portrait shows the ear
-- (ListenToDialog), said once with the key, and the key joins through the button's command.
do
    local joined
    local gale = node("VMCharacter", { Name = "Gale" })
    local command = { Execute = function(_, who) joined = who end }
    local ear = node("ls.LSButton", { Name = "ListenToDialog", DataContext = gale, Command = command, CommandParameter = gale })
    local portraits = node("ls.UIWidget", { Name = "PlayerPortraits" }, { ear })
    canvas.children[#canvas.children + 1] = portraits
    pass()
    check(last() == "Gale is talking to someone. Ctrl+Shift+L listens in.", "another player's conversation is said: " .. last())
    count = #spoken
    pass()
    check(#spoken == count, "said once while it lasts")
    local graphHost = _G.GraphHost
    local traced = {}
    _G.GraphHost = { ui = Host.ui, trace = function(message) traced[#traced + 1] = message end }
    -- Review of the multiplayer branch (2026-12-20): the command runs through the fork's
    -- RunCommand, which checks IsEnabled and CanExecute and passes the button's own parameter.
    local ran, refuse = {}, false
    function Ext.Graph.RunCommand(object)
        ran[#ran + 1] = object
        if refuse then return false end
        object.props.Command:Execute(object.props.CommandParameter); return true
    end
    check(Notices.listenIn() == "Gale" and joined == gale and ran[1] == ear,
        "listening in runs the game's own command for that character, through RunCommand")
    joined, refuse = nil, true
    local result, why = Notices.listenIn()
    check(result == false and why == "refused" and joined == nil, "a command the game refuses is a refusal: " .. tostring(why))
    refuse, ear.props.IsEnabled, ran = false, false, {}
    result, why = Notices.listenIn()
    check(result == false and why == "refused" and #ran == 0, "a disabled ear is not pressed, and is a refusal")
    ear.props.IsEnabled = nil
    -- Portraits too large to look through are "could not look", not "nobody is talking".
    local crowd = {}
    for i = 1, 8100 do crowd[i] = node("Border") end
    local ears = portraits.children
    portraits.children = { node("Grid", nil, crowd) }
    result, why = Notices.listenIn()
    check(result == false and why == "unread" and traced[#traced]:find("limit", 1, true),
        "a walk that cannot finish is logged and is not 'nobody is talking': " .. tostring(why))
    -- In the notices pass the same crowd costs only the ear: a toast beside it is still said,
    -- and the walk's failure is logged once (review of #11, 2026-12-21).
    local loggedBefore = #logged
    banner.children = { text("Quest updated"), text("Find the hidden door") }
    pass()
    check(last():find("Find the hidden door", 1, true), "portraits past the walk's limit silence no other notice: " .. last())
    pass()
    local unreadLogged = 0
    for i = loggedBefore + 1, #logged do
        if tostring(logged[i]):find("portraits cannot be looked through", 1, true) then unreadLogged = unreadLogged + 1 end
    end
    check(unreadLogged == 1, "the unread portraits are logged once while it lasts: " .. unreadLogged)
    banner.children = {}
    -- Alone, the game shows no ear (its LocalPlayers.Count equals Players.Count), and the
    -- portraits are not walked at all. The two are Noesis collections, as the game hands them:
    -- a named field raises, the length is the size (2026-12-21).
    local function collection(size)
        return setmetatable({}, { __len = function() return size end, __index = function(_, key)
            if type(key) ~= "number" then error("bad argument #2 to '__index' (number expected, got string)") end
        end })
    end
    local function counts(players, here)
        portraits.props.DataContext = node("VMPlayerPortraits", { Data = node("VMData", {
            Players = collection(players), LocalPlayers = collection(here) }) })
    end
    counts(1, 1)
    count = #spoken
    pass()
    check(#spoken == count, "a single player's portraits are not walked, past the limit or not")
    portraits.children = ears
    pass()
    check(#spoken == count, "alone, no other player's conversation is looked for")
    counts(2, 1)
    pass()
    check(last() == "Gale is talking to someone. Ctrl+Shift+L listens in.", "with a player on another computer it is: " .. last())
    portraits.props.DataContext = nil
    -- Only the portraits are searched: an ear elsewhere is not a conversation shown there.
    canvas.children[#canvas.children] = node("ls.UIWidget", { Name = "Elsewhere" }, { ear })
    check(Notices.listenIn() == nil, "with no conversation shown there is nothing to join")
    canvas.children[#canvas.children] = nil
    check(Notices.listenIn() == nil, "no portraits, nothing to join")
    Ext.Graph.RunCommand = nil
    _G.GraphHost = graphHost
end
-- The two lines with a name in them fill [1] and [2] in every language: "%s" was spoken
-- (review of the multiplayer branch, 2026-12-20).
do
    local Fixture = assert(loadfile(root .. "/tests/localization-fixture.lua"))()
    for _, language in ipairs({ "English", "French", "German", "Polish", "Russian" }) do
        local L = Fixture.install(root, language)
        local talking = L.f("ListenInAvailable", "%s is talking to someone. %s listens in.", "Gale", "Ctrl+Shift+L")
        local joining = L.f("ListeningIn", "Listening in: %s", "Gale")
        check(talking:find("Gale", 1, true) and talking:find("Ctrl+Shift+L", 1, true) and not talking:find("%", 1, true),
            language .. " says who talks and the key: " .. talking)
        check(joining:find("Gale", 1, true) and not joining:find("%", 1, true), language .. " says whom it joins: " .. joining)
        check(L.t("ListenInUnread", "x") ~= "x", language .. " has the line for portraits that could not be read")
    end
end
print("graph-tutorial: " .. checks .. " checks passed")
