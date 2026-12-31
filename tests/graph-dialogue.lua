local root = assert(arg[1])
local K = assert(loadfile(root .. "/lua/a11y-graph.lua"))()
Tooltips = assert(loadfile(root .. "/lua/a11y-tooltips.lua"))()
TooltipSource = assert(loadfile(root .. "/lua/a11y-tooltip-source.lua"))()
DialogueGraph = assert(loadfile(root .. "/lua/a11y-graph-dialogue.lua"))()
local Host = assert(loadfile(root .. "/lua/a11y-graph-host.lua"))()
local Nav = assert(loadfile(root .. "/lua/a11y-graph-nav.lua"))()
local checks, serial = 0, 0
local function check(ok, message) checks = checks + 1; assert(ok, message) end
local function node(kind, props, children)
    serial = serial + 1
    local id = serial
    return setmetatable({ Type = kind, props = props or {}, children = children or {} },
        { __tostring = function() return kind .. ":" .. id end })
end
local function text(s, name) return node("TextBlock", { Text = s, Name = name }) end
local function button(name, label, action)
    local object = node("ls.LSButton", { Name = name }, label and { text(label) } or {})
    object.action = action
    return object
end
local now, keyboard, available, window = 0, true, true, true
local spoken, errors, queue, published, actions, presses, selections = {}, {}, {}, nil, {}, {}, 0
Ext = { Graph = {}, Loca = { GetTranslatedString = function(handle) return handle end } }
local canvas = node("Canvas")
Pad = { HUD_WIDGETS = { HotBar = true } }
function Ext.Graph.GetRoot() return canvas end
function Ext.Graph.Read(o, name)
    assert(not (o.Type == "ls.LSButton" and name == "Content"), "unreadable native button Content avoided")
    return o.props[name] ~= nil, o.props[name]
end
function Ext.Graph.Children(o) return o.children end
function Ext.Graph.IsAvailable() return available end
function Ext.Graph.IsKeyboardMode() return keyboard end
function Ext.Graph.CanOwnInput() return window end
function Ext.Graph.FocusControl(o, container, hover)
    if container and container.Type:match("ListBoxItem$") then selections = selections + 1 end
    if hover and hover.hover then hover.hover() end
    return true
end
function Ext.Graph.ScrollItemIntoView() return true end
function Ext.Graph.Activate(o)
    actions[#actions + 1] = o
    if o.action then o.action() end
    return true
end
function Ext.Graph.ClickControl(o)
    actions[#actions + 1] = o
    if o.action then o.action() end
    return true
end
function Ext.Graph.PressControl(o)
    presses[#presses + 1] = o
    if o.action then o.action() end
    return true
end
function Host.time() return now end
function Host.speak(line, interrupt) spoken[#spoken + 1] = { text = line, interrupt = interrupt } end
function Host.log(err) errors[#errors + 1] = tostring(err) end
function Host.trace() end
function Host.publish(context, keys) published = { context = context, keys = keys }; return true end
function Host.poll() local e = table.remove(queue, 1); if e then return e.context, e.key end end
function Host.release() published, queue = nil, {} end
function Host.subscribe() return 1 end
function Host.unsubscribe() end
local function entry(s, key) for _, row in ipairs(s.entries) do if row.key == key then return row end end end
local function contains(s, word) return s and s:find(word, 1, true) ~= nil end
local function tick(nav) now = now + 100; nav.tick() end
local function key(nav, value)
    check(published ~= nil, "input context published")
    queue[#queue + 1] = { context = published.context, key = value }
    tick(nav)
end
local active = node("ls.ActiveDialogue", { ShowAnswers = true })
local body = node("TextBlock", { Name = "TextBodyContainer", Text = "[ForceUpdate]", Inlines = {
    node("Span", { Name = "speakerName", Inlines = { node("Run", { Text = "Lae'zel: " }) } }),
    node("Span", { Inlines = { node("Run", { Text = "We must reach the helm." }) } }),
} })
local answerList = node("ls.LSListBox", { Name = "answerList" })
local widget = node("ls.UIWidget", { Name = "Dialogue", DataContext = node("ls.DCDialogue") }, {
    node("Border", { Name = "DialogueContainer", DataContext = active }, { body }),
    node("Grid", { Name = "AnswersContainer", DataContext = active }, { answerList }),
    text("DIALOG: internal asset path", "DialogueFilename"),
    text("Answer selected: old reply", "AnswerSelected"),
    node("Grid", { Visibility = "Collapsed" }, { text("Secret hidden reply") }),
})
local replyButtons = {}
local chosen, highlighted
local function reply(index, value, disabled)
    local model = node("ls.DialogueAnswer", { AnswerIdx = index })
    local content = text(value, "AnswerText")
    local control = button(nil, nil, function() chosen = model end)
    control.props.CommandParameter, control.props.IsEnabled = model, not disabled
    control.hover = function() highlighted = model end
    control.children = { text(tostring(index + 1) .. ".", "AnswerTextPrefix"), content }
    local row = node("ls.LSListBoxItem", { DataContext = model, IsEnabled = not disabled }, { control })
    replyButtons[index] = control
    return row, model
end
local first, firstModel = reply(0, "[GITHYANKI] Who are you?")
local hidden = reply(1, "Hidden answer")
hidden.props.Visibility = "Collapsed"
local blank = reply(2, "")
local fourth, fourthModel = reply(3, "Continue.")
answerList.children = { fourth, hidden, blank, first }
local historyButton = button("btnHistory", "Dialogue History")
widget.children[#widget.children + 1] = historyButton
widget.children[#widget.children + 1] = button("btnMenu", "Game menu")
local hotbar = node("ls.UIWidget", { Name = "HotBar" }, { button("unrelated", "Attack") })
canvas.children = { hotbar, widget }
local snapshot = assert(Host.snapshot())
check(snapshot.key == "Dialogue", "keyboard dialogue recognized over persistent HUD")
check(entry(snapshot, "line").label == "Lae'zel: We must reach the helm.", "speaker and rendered span spacing preserved")
active.props.SpeakerName = "Lae'zel"
local speakerSpan = body.props.Inlines[1]
body.props.Inlines = { body.props.Inlines[2] }
snapshot = assert(Host.snapshot())
check(entry(snapshot, "line").label == "We must reach the helm.", "no speaker name when the game does not show one")
body.props.Inlines = { speakerSpan, body.props.Inlines[1] }
snapshot = assert(Host.snapshot())
check(entry(snapshot, "reply/0").label == "[GITHYANKI] Who are you?", "visible race tags preserved")
check(entry(snapshot, "reply/3").label == "Continue.", "Continue is a legitimate reply")
check(not entry(snapshot, "reply/1") and not entry(snapshot, "reply/2"), "hidden and unreadable replies filtered without shifting identity")
check(snapshot.entries[2].key == "reply/0" and snapshot.entries[3].key == "reply/3", "actual AnswerIdx orders replies")
check(entry(snapshot, "line").stop == "replies" and snapshot.entries[1].key == "line" and entry(snapshot, "reply/3").position.index == 2
    and entry(snapshot, "reply/3").position.count == 2 and snapshot.initialKey == "reply/0",
    "the line is the row above the replies, in their stop, and is not counted among them")
check(entry(snapshot, "action/btnHistory").stop == "replies" and snapshot.entries[#snapshot.entries].key == "action/btnHistory"
    and entry(snapshot, "action/btnHistory").speechPosition == false,
    "the history is the row under the last reply, not counted among the replies")
check(not entry(snapshot, "action/btnMenu"), "the game menu is on Escape and is no entry on the keyboard")
check(not contains(entry(snapshot, "line").label, "internal") and not contains(entry(snapshot, "line").label, "old reply"), "debug and selected-answer echo excluded")
check(Host.perform(snapshot.context, "reply/3", "focus") and highlighted == fourthModel, "focus highlights the real reply")
check(chosen == nil and selections == 0, "browsing does not commit or select a reply")
check(Host.perform(snapshot.context, "reply/3", "activate") and chosen == fourthModel, "Enter selects the original model after omitted source slots")
fourth.props.IsEnabled, replyButtons[3].props.IsEnabled = false, false
snapshot = assert(Host.snapshot())
check(entry(snapshot, "reply/3").enabled == false and not Host.perform(snapshot.context, "reply/3", "activate"), "disabled reply remains readable and cannot activate")
fourth.props.IsEnabled, replyButtons[3].props.IsEnabled = true, true
snapshot = assert(Host.snapshot())
local stale = snapshot.context
local changed, changedModel = reply(3, "Continue.")
answerList.children[1] = changed
check(not Host.perform(stale, "reply/3", "activate"), "recycled identical reply text with a different model rejects stale action")
widget.props.HasInputEnabled = false
snapshot = assert(Host.snapshot())
check(not entry(snapshot, "reply/0").enabled, "listening player can read but cannot choose")
widget.props.HasInputEnabled = true
local nav = Nav.new(Host, K)
nav.start(); tick(nav)
check(#spoken == 1 and spoken[1].text == "Lae'zel: We must reach the helm." and spoken[1].interrupt == false, "initial subtitle spoken once without interruption")
tick(nav)
check(#spoken == 1, "unchanged dialogue is silent")
local extra = reply(5, "Leave.")
answerList.children[#answerList.children + 1] = extra
tick(nav)
check(#spoken == 1, "arriving reply list does not interrupt or repeat subtitle")
key(nav, "DOWN")
check(contains(spoken[#spoken].text, "Who are you?") and contains(spoken[#spoken].text, "1 of 3"), "first Down reads first reply and accessible position: " .. spoken[#spoken].text .. " focus=" .. tostring(nav.status().focus))
key(nav, "DOWN")
check(contains(spoken[#spoken].text, "Continue.") and contains(spoken[#spoken].text, "2 of 3"), "Down reaches the second readable reply")
local tooltip = Host.tooltip(assert(Host.snapshot()).context, "reply/0")
check(tooltip and contains(tooltip.lines[1].text, "Who are you?"), "Space document comes from the current reply")
local count = #actions
key(nav, "SPACE")
check(nav.status().tooltipDepth == 1 and #actions == count, "Space opens details without choosing")
key(nav, "ESCAPE")
check(nav.status().tooltipDepth == 0 and nav.status().focus == "reply/3", "Escape returns to originating reply")
key(nav, "RETURN")
check(chosen == changedModel and actions[#actions] == replyButtons[3], "keyboard Enter invokes current reply button")
tick(nav)
local queuedContext = published.context
queue = { { context = queuedContext, key = "RETURN" } }
body.props.Inlines[2].props.Inlines[1].props.Text = "You have another question."
tick(nav)
check(#actions == count + 1 and contains(spoken[#spoken].text, "another question"), "new line invalidates queued confirmation and speaks current subtitle")
local unknown = node("ls.UIWidget", { Name = "UnexpectedDialog" }, { button("confirm", "Confirm") })
canvas.children = { widget, unknown }; tick(nav)
check(not nav.active and not published, "unknown interactive modal releases dialogue input")
canvas.children = { widget }; tick(nav)
local beforeHistory = #spoken
local historyModel = node("ls.DCDialogueHistory")
local history = node("ls.UIWidget", { Name = "DialogueHistory", DataContext = historyModel })
local historyLine = node("ls.DialogueHistoryItem", { BodyText = "Original localization handle" })
local close = button(nil, "Close", function() canvas.children = { widget } end)
close.props.CommandParameter = "CloseDialogueHistory"
-- A text block bound to a plain string: in the game, comparing it with the model raised (the
-- extender's C++ objects answer __eq against a string), and the history stayed silent.
history.children = { text("DeveloperFile", "DialogFileName"),
    node("TextBlock", { Text = "Heading", DataContext = "Heading" }),
    node("TextBlock", { Text = "Lae'zel: Previous line.", DataContext = historyLine }),
    node("TextBlock", { Text = "Lae'zel: Previous line.", DataContext = historyLine }), close }
canvas.children = { widget, history }; tick(nav)
snapshot = assert(Host.snapshot())
check(snapshot.key == "DialogueHistory" and #snapshot.entries == 2, "history takes priority and preserves repeated visible lines; Close is Escape, not an entry")
check(snapshot.back == "close" and contains(spoken[#spoken].text, "Previous line"), "history announces its first entry")
key(nav, "ESCAPE"); tick(nav); tick(nav); tick(nav); tick(nav)
check(nav.status().screen == "Dialogue" and #spoken == beforeHistory + 1, "closing history restores dialogue without repeating subtitle: screen=" .. tostring(nav.status().screen) .. " delta=" .. (#spoken - beforeHistory) .. " errors=" .. table.concat(errors, "; "))
keyboard = false; tick(nav)
check(not nav.active and not published, "controller mode keeps native dialogue input")
keyboard = true; window = false; tick(nav)
check(not nav.active and not published, "unfocused game releases input")
window = true
-- The model as DiceAnimation.xaml and ActiveRoll.xaml bind it: FinalResult the bare die, ResultNumber
-- the number drawn on it, the die raised by the bonuses (by none after a 1 or a 20).
local rollModel = node("ls.DCActiveRoll", { RollState = "WaitForStart", TargetNumber = 15,
    FinalResult = 20, ResultNumber = 20, Success = true, CanRespondToCommands = true })
local die = node("Grid", { Name = "DieHolder" })
die.action = function() rollModel.props.RollState = "StartRoll" end
local addBonus = button("AddBonusButton", "Add Bonus")
local boost = node("Grid", {}, { text("Guidance"), text("+1d4") })
local boostRow = node("ls.LSListBoxItem", {}, { boost })
local boostList = node("ls.LSListBox", { Name = "boostmodlist" }, { boostRow })
local roll = node("ls.UIWidget", { Name = "ActiveRoll", DataContext = rollModel }, {
    node("StackPanel", { Name = "headerSection" }, { text("Persuasion"), text("Ability Check") }),
    die, addBonus, boostList,
    node("Grid", { Visibility = "Hidden" }, { text("Success!"), text("20") }),
})
canvas.children = { widget, roll }; tick(nav)
snapshot = assert(Host.snapshot())
check(snapshot.key == "ActiveRoll" and entry(snapshot, "roll") and not entry(snapshot, "result"), "dice screen takes priority and exposes roll without hidden result")
check(contains(spoken[#spoken].text, "Difficulty class 15") and not contains(spoken[#spoken].text, "20"), "setup announces difficulty without precomputed outcome: " .. spoken[#spoken].text .. " errors=" .. table.concat(errors, "; ") .. " screen=" .. tostring(nav.status().screen) .. " reason=" .. tostring(nav.status().reason) .. " speech=" .. tostring(snapshot.passiveSpeech and snapshot.passiveSpeech.text))
local precomputed = snapshot.context
rollModel.props.FinalResult, rollModel.props.ResultNumber, rollModel.props.Success = 1, 1, false
check(Host.snapshot().context == precomputed, "hidden outcome cannot change input context before presentation")
snapshot = assert(Host.snapshot())
check(Host.perform(snapshot.context, "bonus/1", "activate") and presses[#presses] == boost, "bonus invokes its authored MouseDown control")
local pressCount = #presses
check(Host.perform(snapshot.context, "action/AddBonusButton", "activate") and actions[#actions] == addBonus
    and #presses == pressCount, "bonus flyout uses its authored Click action, not its MouseDown sound")
check(Host.perform(snapshot.context, "roll", "activate") and actions[#actions] == die, "roll invokes die's native mouse handler")
tick(nav)
check(not entry(Host.snapshot(), "roll") and not entry(Host.snapshot(), "result"), "animation cannot start another roll or reveal outcome")
local continue = button("ContinueBtn", "Continue")
roll.children[#roll.children + 1] = continue
-- The bonus area has faded out by then (BonussesTitle.FadeOut as the dice roll).
addBonus.props.Opacity = 0
rollModel.props.RollState = "ResultReady"
local beforeResult = #spoken
tick(nav)
snapshot = assert(Host.snapshot())
check(snapshot.landKey == "result" and nav.status().focus == "result",
    "with the result in, the cursor lands on the result: " .. tostring(nav.status().focus))
check(contains(entry(snapshot, "result").label, "Failure") and contains(spoken[#spoken].text, "Rolled 1")
    and not contains(spoken[#spoken].text, "total") and #spoken == beforeResult + 1, "the result is said once as it arrives, and the landing on it says nothing more")
-- The game shows the Inspiration reroll about 0.2 s after the result, a row above Continue
-- (ActiveRoll.xaml FailButtons). The cursor stays on the result; Down reaches the reroll and says it.
table.insert(roll.children, #roll.children, button("RollAgainButton", "Roll again"))
tick(nav); tick(nav)
check(nav.status().focus == "result", "the reroll coming later does not move the cursor: " .. tostring(nav.status().focus))
local beforeEnter = #actions
key(nav, "RETURN"); tick(nav)
check(#actions == beforeEnter, "Enter on the result presses nothing")
key(nav, "DOWN")
check(nav.status().focus == "action/RollAgainButton" and contains(spoken[#spoken].text, "Roll again"),
    "Down from the result reaches the reroll and says it: " .. tostring(spoken[#spoken].text))
key(nav, "DOWN")
check(nav.status().focus == "action/ContinueBtn", "and Continue is the row under it")
local beforeFinished = #spoken
rollModel.props.RollState = "Finished"; tick(nav)
check(#spoken == beforeFinished, "Finished does not repeat an already announced result")
-- A success: the fail panel's Continue is there and greyed out (FailButtons IsEnabled False) as
-- the result comes in. Nothing says "Continue, unavailable" over the result (review of #3).
do
    local wonModel = node("ls.DCActiveRoll", { RollState = "WaitForStart", TargetNumber = 8,
        FinalResult = 6, ResultNumber = 9, Success = true, CanRespondToCommands = true })
    local wonDie = node("Grid", { Name = "DieHolder" })
    wonDie.action = function() wonModel.props.RollState = "StartRoll" end
    local won = node("ls.UIWidget", { Name = "ActiveRoll", DataContext = wonModel }, {
        node("StackPanel", { Name = "headerSection" }, { text("Athletics"), text("Ability Check") }), wonDie })
    canvas.children = { widget, won }; tick(nav)
    check(nav.status().focus == "roll", "the won roll opens on Roll Dice")
    key(nav, "RETURN"); tick(nav)
    local greyed = button("ContinueBtn", "Continue")
    greyed.props.IsEnabled = false
    won.children[#won.children + 1] = greyed
    wonModel.props.RollState = "ResultReady"
    local before = #spoken
    tick(nav); tick(nav)
    local heard = {}
    for i = before + 1, #spoken do heard[#heard + 1] = spoken[i].text end
    heard = table.concat(heard, " | ")
    check(nav.status().focus == "result" and contains(heard, "Success") and not contains(heard, "unavailable")
        and not contains(heard, "Continue"), "a success says its result and nothing over it: " .. heard)
    -- Difficulty 8 won with a 6 (heard 2026-12-26 as "Erfolg. Gewürfelt: 6").
    check(contains(heard, "Success. Rolled 6, total 9"), "the die and the total with its bonuses are said: " .. heard)
end
-- Roll again: the game waits for the roll once more (WaitForReRoll) on the same check, and the
-- cursor lands on Roll Dice again; it stayed on the difficulty class (review of #3).
do
    local reModel = node("ls.DCActiveRoll", { RollState = "WaitForStart", TargetNumber = 14,
        FinalResult = 3, ResultNumber = 5, Success = false, CanRespondToCommands = true })
    local reDie = node("Grid", { Name = "DieHolder" })
    reDie.action = function() reModel.props.RollState = "StartRoll" end
    local again = button("RollAgainButton", "Roll again")
    local re = node("ls.UIWidget", { Name = "ActiveRoll", DataContext = reModel }, {
        node("StackPanel", { Name = "headerSection" }, { text("Stealth"), text("Ability Check") }), reDie })
    canvas.children = { widget, re }; tick(nav)
    check(nav.status().focus == "roll", "the check opens on Roll Dice")
    key(nav, "RETURN"); tick(nav)
    reModel.props.RollState = "ResultReady"
    re.children[#re.children + 1] = again
    re.children[#re.children + 1] = button("ContinueBtn", "Continue")
    tick(nav); tick(nav)
    check(nav.status().focus == "result", "the failure lands on its result")
    key(nav, "DOWN")
    check(nav.status().focus == "action/RollAgainButton", "and Roll again is under it")
    again.action = function() reModel.props.RollState = "WaitForReRoll" end
    key(nav, "RETURN"); tick(nav)
    re.children = { re.children[1], reDie }
    tick(nav); tick(nav)
    check(nav.status().focus == "roll", "after Roll again the cursor is on Roll Dice: " .. tostring(nav.status().focus))
    local beforeRoll = #actions
    key(nav, "RETURN"); tick(nav)
    check(#actions == beforeRoll + 1 and actions[#actions] == reDie, "and Enter rolls again")
end
canvas.children = { widget, roll, node("ls.UIWidget", { Name = "LoadingScreen" }) }; tick(nav)
check(not nav.active and not published, "loading cancels dialogue and dice input")
-- The bonus area's three kinds of row, and a bonus added from the keyboard: the cursor stays on
-- it as it moves from the available row to the added one, and says so.
local guidanceModel = node("ls.BoostModifier", { Owner = node("ls.Character", { Name = "Shadowheart" }) })
local function bonusRow(model, name, value)
    return node("ls.LSListBoxItem", { DataContext = model }, { node("Grid", {}, { text(name), text(value) }) })
end
local offered = bonusRow(guidanceModel, "Guidance", "+1d4")
local blessRow = bonusRow(node("ls.BoostModifier"), "Bless", "+1d4")
local addedList = node("ls.LSListBox", { Name = "selectedboostmodlist" })
offered.children[1].action = function()
    offered.props.Visibility = "Collapsed"
    addedList.children = { bonusRow(guidanceModel, "Guidance", "+1d4") }
end
local roll2Model = node("ls.DCActiveRoll", { RollState = "WaitForStart", TargetNumber = 12, CanRespondToCommands = true })
local roll2 = node("ls.UIWidget", { Name = "ActiveRoll", DataContext = roll2Model }, {
    node("StackPanel", { Name = "headerSection" }, { text("Insight"), text("Ability Check") }),
    node("Grid", { Name = "DieHolder" }),
    node("ls.LSListBox", { Name = "modlist" }, { node("ls.LSListBoxItem", {}, { text("Wisdom"), text("+3") }) }),
    addedList,
    node("ItemsControl", { Name = "BoostListItemsControl" }, {
        node("ContentPresenter", {}, { node("ls.LSListBox", { Name = "boostmodlist",
            DataContext = node("ls.Character", { Name = "Astarion" }) }, { offered, blessRow }) }) }),
})
canvas.children = { widget, roll2 }; tick(nav)
snapshot = assert(Host.snapshot())
local function rowWith(s, word)
    for _, row in ipairs(s.entries) do if contains(row.label, word) then return row end end
end
check(rowWith(snapshot, "Wisdom").stop == "actions" and not rowWith(snapshot, "Wisdom").activate,
    "the roll's own modifier is a row above Roll Dice, only to read")
do
    local at = {}
    for i, row in ipairs(snapshot.entries) do at[row.key] = i end
    check(at.target < at["modifier/1"] and at["modifier/1"] < at.roll,
        "the modifier stands between the difficulty class and Roll Dice")
end
check(rowWith(snapshot, "Guidance").stop == "available" and rowWith(snapshot, "Guidance").label == "Guidance. +1d4, from Shadowheart",
    "an available bonus says who gives it: " .. tostring(rowWith(snapshot, "Guidance").label))
check(contains(rowWith(snapshot, "Bless").label, "from Astarion"), "else the party member whose list it is in")
check(snapshot.stopTitles.available == "Available bonuses" and snapshot.stopTitles.added == "Added bonuses"
    and snapshot.stopTitles.modifiers == "Modifiers", "each group is named")
check(nav.status().focus == "roll", "the check opens on Roll Dice: " .. tostring(nav.status().focus))
check(contains(snapshot.passiveSpeech.text, "Difficulty class 12. Available bonuses. ") and contains(snapshot.passiveSpeech.text, "Guidance")
    and contains(snapshot.passiveSpeech.text, "Bless"), "the bonuses still to add are heard before the roll: " .. snapshot.passiveSpeech.text)
key(nav, "TAB")
check(contains(spoken[#spoken].text, "Available bonuses") and contains(spoken[#spoken].text, "Guidance"),
    "one Tab from Roll Dice reaches the available bonuses: " .. spoken[#spoken].text)
key(nav, "RETURN"); tick(nav)
snapshot = assert(Host.snapshot())
check(rowWith(snapshot, "Guidance").stop == "added" and rowWith(snapshot, "Bless").stop == "available",
    "the pressed bonus is now in the added group")
check(contains(spoken[#spoken].text, "Added bonuses") and contains(spoken[#spoken].text, "Guidance"),
    "the cursor stays on the added bonus and says its new group: " .. spoken[#spoken].text)
-- Leaving a modal roll settles the conversation behind it first.
canvas.children = { widget }; tick(nav); tick(nav); tick(nav); tick(nav)
-- The game uses a different template for a single Continue/End answer.
local continueRow, continueModel = reply(0, "End.")
local continueList = node("ls.LSListBox", { Name = "continueList" }, { continueRow })
local answersContainer = widget.children[2]
answersContainer.children = { continueList }
snapshot = assert(Host.snapshot())
check(entry(snapshot, "reply/0").label == "End.", "ContinueAnswer template is accessible without answerList")
check(Host.perform(snapshot.context, "reply/0", "activate") and chosen == continueModel, "End answer invokes its game button")
answersContainer.children = { answerList }
local contextMenu = node("ls.ContextMenu", { IsOpen = false })
local worldContext = node("ls.UIWidget", { Name = "WorldContextMenu" }, {
    node("ls.LSEntityObject", { ContextMenu = contextMenu }),
})
Pad.HUD_WIDGETS.WorldContextMenu = true
canvas.children = { worldContext, widget }
check(Host.snapshot() ~= nil, "closed persistent context menu permits dialogue")
contextMenu.props.IsOpen = true
check(Host.snapshot() == nil, "an open attached context popup blocks dialogue actions")
contextMenu.props.IsOpen = false
canvas.children = { widget }
answerList.children = {}; active.props.ShowAnswers = false
tick(nav)
local ownsSpace = false
for _, value in ipairs(published.keys) do if value == "SPACE" then ownsSpace = true end end
check(not ownsSpace and nav.status().focus == "line", "without replies Space reaches the native skip binding")
active.props.ShowAnswers = true; answerList.children = { first, fourth }
widget.props.Name = "Dialogue_c"
snapshot = assert(Host.snapshot())
check(snapshot.key == "Dialogue" and entry(snapshot, "reply/0"), "controller template can be read while keyboard mode is active")
widget.props.Name = "Dialogue"
-- Native resources select Russian using the game's language, including a
-- reordered complete result sentence and vanilla outcome words.
local Fixture = assert(loadfile(root .. "/tests/localization-fixture.lua"))()
local language, repository = Fixture.install(root, "Russian", {
    hd26939aeg1617g490ag8118g82040da0d566 = "НЕУДАЧА!",
})
repository.BG3AccessDialogueRollResult = "Результат броска: [2]. [1]"
canvas.children = { roll }
snapshot = assert(Host.snapshot())
check(snapshot.title == "Проверка навыка" and entry(snapshot, "target").label == "Класс сложности 15", "new dialogue messages use native Russian resources")
check(entry(snapshot, "result").label == "Результат броска: 1. НЕУДАЧА!", "result uses vanilla localized outcome and reordered numbered arguments")
Lang = nil; Ext.Loca.GetTranslatedString = function(handle) return handle end
canvas.children = { widget }
body.props.IsVisible = false
snapshot = assert(Host.snapshot())
check(not snapshot.passiveSpeech and not entry(snapshot, "line") and snapshot.entries[1].key == "reply/0",
    "a hidden subtitle is not spoken, and no row of the screen's name alone stands above the replies")
active.props.BodyText = "We must reach the helm."
snapshot = assert(Host.snapshot())
check(not snapshot.passiveSpeech and entry(snapshot, "line").label == "We must reach the helm."
    and snapshot.entries[1].key == "line" and snapshot.initialKey == "reply/0",
    "with subtitles off the row above the replies still holds the line, to read, and it is not said as it arrives")
active.props.BodyText = nil
body.props.IsVisible = true
widget.children[#widget.children + 1] = node("TextBox", { IsKeyboardFocused = true })
check(Host.snapshot() == nil, "native text editing keeps input")
nav.stop()
check(#errors == 0, "dialogue integration has no adapter errors: " .. table.concat(errors, "; "))
print(checks .. " dialogue graph checks passed")
