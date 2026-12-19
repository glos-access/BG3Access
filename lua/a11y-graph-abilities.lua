-- CharacterCreation.xaml abilityPanel and CCLib_k.xaml overpanelSkillsTemplate.
-- Only actual controls are activated; point costs and selection rules stay in the game.
local M = {}
local GROUPS = {
    { "Race", "h2b695f65g9317g4a75g9ae2g7f45350c3bfc" },
    { "Class", "h4f84523ag0b42g41f8gafcfgb25f74fd1b74" },
    { "Expertise", "h601ff4c6g67b8g4f32gaaf7g8b29d6daa426" },
}
function M.new(host)
    local read, text, walk, class = host.read, host.text, host.walk, host.class
    local function words(root)
        local result = {}
        if not root then return result end
        walk(root, function(o)
            if class(o) == "TextBlock" then
                local s = host.renderedText(o)
                if s then result[#result + 1] = s end
                return true
            end
        end, 3000, 40)
        return result
    end
    local function named(root)
        local result = {}
        walk(root, function(o)
            local id = read(o, "Name")
            if id and id ~= "" then result[id] = o end
        end, 6000, 48)
        return result
    end
    local function identity(dc, property)
        local value = read(dc, property)
        if type(value) == "string" or type(value) == "number" then return tostring(value) end
    end
    -- Live 2026-11-27 (game 4.76.31.656): template roots such as the AbilityRoot and
    -- checkBox Grids read no DataContext of their own; their children carry the
    -- inherited view model. Take the first one that holds the wanted property.
    local function contextWith(o, property)
        local dc = read(o, "DataContext")
        if identity(dc, property) then return dc end
        local found
        walk(o, function(child)
            if found then return true end
            local candidate = read(child, "DataContext")
            if identity(candidate, property) then found = candidate; return true end
        end, 400, 8)
        return found
    end
    local function inspect(panel)
        local refs = named(panel)
        local result = { choices = {}, info = {}, actions = {}, bindings = {}, covered = {} }
        local unsupported
        local function add(group, key, label, binding, fields)
            if not label then unsupported = "ability or skill label not ready: " .. key; return end
            if result.bindings[key] then error("Duplicate ability identity: " .. key) end
            local entry = fields or {}
            entry.key, entry.label = key, label
            entry.stop = group == "info" and "description" or group
            entry.speechPosition = false
            if entry.enabled == nil then entry.enabled = read(binding.control, "IsEnabled") ~= false end
            result[group][#result[group] + 1], result.bindings[key] = entry, binding
            if binding.control then result.covered[tostring(binding.control)] = true end
        end
        local popup = refs.skillsOverPanel
        if popup then
            result.popup = true
            result.title = words(refs.skillsTitle)[1]
            local names, bonuses, sources = {}, {}, {}
            if refs.skillInfo then
                walk(refs.skillInfo, function(o)
                    local id, dc = read(o, "Name"), read(o, "DataContext")
                    local skill = identity(dc, "Skill")
                    if skill and id == "text" then
                        names[skill] = { label = words(o)[1], control = o }; return true
                    elseif skill and id == "source" then
                        sources[skill] = text(read(read(o, "ToolTip"), "Content"))
                    end
                end, 3000, 40)
            end
            if refs.rollBonuses then
                walk(refs.rollBonuses, function(o)
                    if class(o) == "TextBlock" then
                        local skill = identity(read(o, "DataContext"), "Skill")
                        if skill then bonuses[skill] = host.renderedText(o) end
                    end
                end, 2000, 32)
            end
            for _, spec in ipairs(GROUPS) do
                local group, label = spec[1], text(spec[2]) or host.translate(spec[2], spec[1])
                local counter = refs[group .. "SkillsTitle"]
                if counter then
                    add("choices", "skills/" .. group .. "/count", label,
                        { passive = true, control = counter, tooltipControl = refs["selectable" .. group .. "Skills"] },
                        { value = words(counter)[1] })
                end
                local list = refs["selectable" .. group .. "Checkboxes"]
                if list then
                    walk(list, function(o)
                        if read(o, "Name") ~= "checkBox" then return end
                        local dc = contextWith(o, "Skill")
                        local skill = identity(dc, "Skill")
                        local name = skill and names[skill]
                        if not skill or not name then
                            unsupported = "skill rows not ready: " .. group .. "/" .. tostring(skill) .. (skill and " has no label" or " has no view model")
                            return true
                        end
                        local enabled = read(dc, "Enabled") == true and read(o, "IsEnabled") ~= false
                        add("choices", "skills/" .. group .. "/" .. skill, name.label,
                            { control = o, mouseClick = true, enabled = enabled, tooltipControl = name.control },
                            { value = bonuses[skill], selected = read(dc, "Selected") == true,
                                enabled = enabled, activate = true })
                        return true
                    end, 3000, 40)
                end
            end
            -- All visible skills remain readable, including proficiencies granted
            -- by race/background/class whose checkbox is hidden and cannot change.
            if refs.skillInfo then
                walk(refs.skillInfo, function(o)
                    if read(o, "Name") ~= "text" then return end
                    local skill = identity(read(o, "DataContext"), "Skill")
                    local name = skill and names[skill]
                    if name then
                        local parts = {}
                        if bonuses[skill] then parts[#parts + 1] = bonuses[skill] end
                        if sources[skill] then parts[#parts + 1] = sources[skill] end
                        add("info", "skills/info/" .. skill, name.label,
                            { passive = true, control = o, tooltipControl = o }, { value = table.concat(parts, ", ") })
                    end
                    return true
                end, 3000, 40)
            end
            if refs.proficiencyDescription then
                add("info", "skills/description", words(refs.proficiencyDescription)[1],
                    { passive = true, control = refs.proficiencyDescription, document = true })
            end
            walk(popup, function(o)
                if class(o):find("Button", 1, true) then
                    if result.back then unsupported = "unexpected skills popup button"; return true end
                    result.back = "skills/confirm"
                    add("actions", result.back, words(o)[1], { control = o }, { activate = true })
                    return true
                end
            end, 6000, 48)
            if not result.back then unsupported = "skills confirmation not ready" end
        else
            -- The page as the pad's is heard (2026-12-18, after the keyboard's was played and
            -- found a long list with no order): an ability says its score and the points left
            -- with it, so a change is heard with what it cost; each bonus is one row that Left
            -- and Right move from ability to ability, not a row per ability and bonus; and the
            -- buttons that act on the abilities and the skills follow them, named for what they
            -- act on, in the same stop.
            local abilityNames, abilityTips = {}, {}
            local pointsTitle = refs.AssignAbilityPointsTitle and words(refs.AssignAbilityPointsTitle)[1]
            local pointsLeft = refs.AssignAbilityPointsValue and words(refs.AssignAbilityPointsValue)[1]
            walk(panel, function(o)
                if read(o, "Name") ~= "AbilityRoot" then return end
                local row = named(o)
                local ability = identity(contextWith(o, "Ability"), "Ability")
                if not ability or not row.ReduceAbility or not row.AddAbility then
                    unsupported = "ability row not ready"; return true
                end
                local label = words(row.AbilityName)[1]
                abilityNames[ability], abilityTips[ability] = label, row.AbilityName
                local score = words(row.value)[1]
                if score and pointsLeft then
                    score = host.format("AbilityScorePointsLeft", "%s, ability points available, %s", score, pointsLeft)
                end
                add("choices", "ability/" .. ability, label,
                    { control = o, adjustButtons = { row.ReduceAbility, row.AddAbility }, tooltipControl = row.AbilityName },
                    { adjust = true, value = score })
                return true
            end, 6000, 48)
            if refs.AssignAbilityPointsValue then
                result.covered[tostring(refs.AssignAbilityPointsValue)] = true
                result.covered[tostring(refs.AssignAbilityPointsTitle)] = true
            end
            if refs.abilityBonusSelector then
                result.covered[tostring(refs.abilityBonusSelector)] = true
                local section = refs.AbilityBonusSectionTitle and words(refs.AbilityBonusSectionTitle)[1]
                local columns = 0
                walk(refs.abilityBonusSelector, function(o)
                    if read(o, "Name") ~= "BonusColumn" then return end
                    local column = named(o)
                    local bonus = words(column.AbilityBonusTitle)[1]
                    if not bonus then unsupported = "ability bonus not ready"; return true end
                    -- The column's buttons, one per ability: the game moves the bonus to the one
                    -- pressed. Left and Right press the nearest one before and after the ability
                    -- that holds it, passing those the game has switched off.
                    local buttons, at = {}, nil
                    walk(o, function(button)
                        if read(button, "Name") ~= "button" or not class(button):find("Button", 1, true) then return end
                        local dc = read(button, "DataContext")
                        local ability = identity(dc, "Ability")
                        buttons[#buttons + 1] = { control = button, ability = ability,
                            enabled = read(button, "IsEnabled") ~= false }
                        if tonumber(read(dc, "Improvement") or 0) > 0 then at = #buttons end
                        return true
                    end, 1500, 32)
                    -- A column with its title but no buttons yet is a page still being built: read
                    -- it again rather than say the bonus without the way to move it.
                    if #buttons == 0 then unsupported = "ability bonus not ready"; return true end
                    local before, after
                    for i = (at or 1) - 1, 1, -1 do if buttons[i].enabled then before = buttons[i].control break end end
                    for i = at and at + 1 or 1, #buttons do if buttons[i].enabled then after = buttons[i].control break end end
                    local held = at and buttons[at].ability
                    -- The row is bound to the button that holds the bonus, else to its column,
                    -- which the game never switches off: the host refuses any action on a control
                    -- that is off, and Right on an empty bonus must reach the first ability it
                    -- allows even when the first of all is off. Enter on a held bonus presses its
                    -- button, which the game turns into taking it off (DeselectAbilityBonus, the
                    -- CanDecrease trigger in CharacterCreation.xaml).
                    local holding = at and buttons[at].enabled and buttons[at].control or nil
                    columns = columns + 1
                    add("choices", "bonus/" .. columns .. "/" .. bonus, section and (section .. " " .. bonus) or bonus,
                        { control = holding or o, adjustButtons = { before, after }, tooltipControl = held and abilityTips[held] },
                        { adjust = true, enabled = true, activate = holding ~= nil,
                            value = held and (abilityNames[held] or tostring(held))
                                or host.translate("h823595e6g550fg4614gb1ddgdcd323bb4c69", "empty") })
                    return true
                end, 3000, 40)
            end
            -- Reset and Use recommended act on the abilities and stand after them, named with
            -- the points' own caption; the skills' button is named with the skills' caption
            -- (their words alone are "Clear", "Use recommended" and "Change").
            local skillsTitle = refs.SkillProficienciesTitle and words(refs.SkillProficienciesTitle)[1]
            for _, spec in ipairs({ { "Reset", pointsTitle }, { "Recommend", pointsTitle }, { "editSkillsButton", skillsTitle } }) do
                local control = refs[spec[1]]
                if control then
                    local label = words(control)[1]
                    add("choices", "ability/" .. spec[1], label and spec[2] and (spec[2] .. ", " .. label) or label,
                        { control = control, tooltipControl = control }, { activate = true })
                end
            end
        end
        if unsupported then return nil, unsupported end
        return result
    end
    -- CharacterCreation_c: one row where the game's focus lands, or nil for another kind.
    -- The ability tab's rows are carousels (CharacterCreation_c.xaml abilityBonuses and
    -- CCLib_c changeAbilityTemplate); the three skill tabs list selectableSkillTemplate rows.
    local function list(base, ctx)
        return ctx.ancestor(base, function(o) return class(o):find("ItemsControl", 1, true) ~= nil end)
    end
    local function padRow(base, dc, ctx)
        local kind = dc and class(dc) or ""
        local named, all = ctx.texts(base)
        if kind == "ls.VMAbility" then
            local ability = identity(dc, "Ability")
            local score = named.value or identity(dc, "Value")
            -- The total is not on the row; a change says the score and what is left to spend.
            local used, total = tonumber(read(ctx.model, "UsedAbilityPoints")), tonumber(read(ctx.model, "TotalAbilityPoints"))
            if score and used and total then
                score = host.format("AbilityScorePointsLeft", "%s, ability points available, %s", score, total - used)
            end
            return { key = "ability/" .. tostring(ability), label = (ability and ctx.abilityName(ability)) or all[1],
                value = score, group = list(base, ctx), model = dc }
        end
        if dc and dc ~= ctx.model and read(dc, "BonusAbilities") then
            -- "+2 Bonus" and the ability it currently goes to.
            local value
            for _, line in ipairs(all) do if line ~= named.bonus then value = line end end
            return { key = "bonus/" .. tostring(named.bonus), label = named.bonus or all[1], value = value,
                speechPosition = false, model = dc }
        end
        if named.useRecommendedText then
            return { key = "ability/Recommend", label = named.useRecommendedText,
                enabled = read(base, "IsEnabled") ~= false, speechPosition = false }
        end
        if kind == "ls.VMCharacterCreationSkill" then
            local skill = identity(dc, "Skill")
            local selected = read(dc, "Selected") == true
            -- Proficiencies granted by race, class or background stay listed, dimmed.
            local granted = selected and read(dc, "Enabled") == false
            local label
            for _, line in ipairs(all) do if line ~= named.skillRollBonus then label = label or line end end
            return { key = "skills/" .. tostring(skill or label), label = label, value = named.skillRollBonus,
                selected = selected, enabled = granted or read(dc, "Enabled") ~= false,
                reason = granted and host.translate("SkillGranted", "granted") or nil,
                group = list(base, ctx), model = dc }
        end
    end
    return { inspect = inspect, padRow = padRow }
end
return M
