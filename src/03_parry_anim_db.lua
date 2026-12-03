-- ============================================================================
-- BEVERLY HUB: ELDFORGE — 03 PARRY ANIMATION DATABASE & TELEMETRY CORE
-- ============================================================================
do
    local S           = EldforgeHub.S
    local ELD         = EldforgeHub.ELD
    local regCleanup  = EldforgeHub.regCleanup

    local CAL_FOLDER  = "BeverlyHub/Eldforge"
    local CAL_PATH    = CAL_FOLDER .. "/parry_cal_v1.json"

    -- Universal Eldforge Parry Engine (PE) state
    local PE = {
        animDb          = {},   -- [numericAnimIdStr] = { name, category, mobType, hitFrac, defaultLen, isHeavy, markerCue, source }
        learned         = {},   -- [animIdStr] = learnedHitFrac
        learnedLocked   = {},   -- [animIdStr] = bool
        learnedCount    = 0,
        calDirty        = false,
        lastCalSaveAt   = 0,
        catalogReady    = false,
        catalogCount    = 0,

        -- Telemetry ring buffer
        logs            = {},
        maxLogs         = 140,
        totalBlocks     = 0,
        perfectBlocks   = 0,
        totalDodges     = 0,
        perfectDodges   = 0,
        totalMisses     = 0,
        lastActionText  = "Idle",
        lastHitboxInfo  = "",
        activeAttacker  = nil,
        hudDirty        = true,
    }
    EldforgeHub.PE = PE

    local function extractAnimDigits(animId)
        if type(animId) ~= "string" then return nil end
        return animId:match("(%d+)")
    end
    PE.extractAnimDigits = extractAnimDigits

    function PE.pushLog(kind, actor, skillOrAnim, detail)
        local stamp = os.date("%H:%M:%S")
        local ms = math.floor((os.clock() % 1) * 1000)
        local entry = {
            ts     = ("%s.%03d"):format(stamp, ms),
            clock  = os.clock(),
            kind   = tostring(kind or "INFO"),
            actor  = tostring(actor or "?"),
            skill  = tostring(skillOrAnim or "?"),
            detail = tostring(detail or ""),
        }
        table.insert(PE.logs, 1, entry)
        while #PE.logs > PE.maxLogs do
            table.remove(PE.logs)
        end
        PE.lastActionText = ("%s · %s (%s)"):format(entry.kind, entry.actor, entry.skill)
        PE.hudDirty = true
        return entry
    end

    function PE.formatLogLine(e)
        if e.detail ~= "" then
            return ("[%s] [%s] %s | %s (%s)"):format(e.ts, e.kind, e.actor, e.skill, e.detail)
        end
        return ("[%s] [%s] %s | %s"):format(e.ts, e.kind, e.actor, e.skill)
    end

    function PE.exportLogsJSON()
        local ok, json = pcall(HttpService.JSONEncode, HttpService, {
            game = "Eldforge",
            exportedAt = os.date("!%Y-%m-%dT%H:%M:%SZ"),
            stats = {
                totalBlocks   = PE.totalBlocks,
                perfectBlocks = PE.perfectBlocks,
                totalDodges   = PE.totalDodges,
                perfectDodges = PE.perfectDodges,
                totalMisses   = PE.totalMisses,
                learnedAnims  = PE.learnedCount,
            },
            learned = PE.learned,
            logs    = PE.logs,
        })
        return ok and json or "{}"
    end

    function PE.saveLogsToFile()
        if type(writefile) ~= "function" then return false end
        local ok = pcall(function()
            if type(makefolder) == "function" and type(isfolder) == "function" then
                if not isfolder("BeverlyHub") then makefolder("BeverlyHub") end
                if not isfolder(CAL_FOLDER) then makefolder(CAL_FOLDER) end
            end
            writefile(CAL_FOLDER .. "/parry_logs_" .. os.date("%Y%m%d_%H%M%S") .. ".json", PE.exportLogsJSON())
        end)
        return ok
    end

    function PE.loadCalibrations()
        if type(isfile) ~= "function" or type(readfile) ~= "function" or not isfile(CAL_PATH) then
            return
        end
        pcall(function()
            local data = HttpService:JSONDecode(readfile(CAL_PATH))
            if type(data) == "table" then
                for k, v in pairs(data) do
                    if type(v) == "number" then
                        PE.learned[tostring(k)] = math.clamp(v, 0.14, 0.88)
                        PE.learnedCount = PE.learnedCount + 1
                    end
                end
            end
        end)
    end

    function PE.flushCalibrations(force)
        if not S.parry.persistCal or not PE.calDirty then return end
        local now = os.clock()
        if not force and (now - PE.lastCalSaveAt) < 5.0 then return end
        if type(writefile) ~= "function" then return end
        PE.calDirty = false
        PE.lastCalSaveAt = now
        pcall(function()
            if type(makefolder) == "function" and type(isfolder) == "function" then
                if not isfolder("BeverlyHub") then makefolder("BeverlyHub") end
                if not isfolder(CAL_FOLDER) then makefolder(CAL_FOLDER) end
            end
            writefile(CAL_PATH, HttpService:JSONEncode(PE.learned))
        end)
    end

    function PE.resetCalibrations()
        table.clear(PE.learned)
        table.clear(PE.learnedLocked)
        PE.learnedCount = 0
        PE.calDirty = false
        pcall(function()
            if type(delfile) == "function" and type(isfile) == "function" and isfile(CAL_PATH) then
                delfile(CAL_PATH)
            end
        end)
        PE.pushLog("CAL", "System", "Reset", "Cleared saved calibration offsets")
    end

    function PE.recordOutcome(animIdStr, outcomeKind, actualFrac)
        if outcomeKind == "PERFECT_BLOCK" then
            PE.perfectBlocks = PE.perfectBlocks + 1
            if animIdStr and type(actualFrac) == "number" then
                local prev = PE.learned[animIdStr]
                local nextVal = prev and (prev * 0.6 + actualFrac * 0.4) or actualFrac
                if prev == nil then PE.learnedCount = PE.learnedCount + 1 end
                PE.learned[animIdStr] = math.clamp(nextVal, 0.14, 0.88)
                PE.calDirty = true
            end
        elseif outcomeKind == "BLOCK" then
            PE.totalBlocks = PE.totalBlocks + 1
        elseif outcomeKind == "PERFECT_DODGE" then
            PE.perfectDodges = PE.perfectDodges + 1
        elseif outcomeKind == "DODGE" then
            PE.totalDodges = PE.totalDodges + 1
        elseif outcomeKind == "MISS" then
            PE.totalMisses = PE.totalMisses + 1
        end
        PE.hudDirty = true
    end

    -- ========================================================================
    -- BUILD ELDFORGE UNIVERSAL ANIMATION CATALOG
    -- ========================================================================
    local NON_ATTACK_SUB = {
        "idle", "walk", "fidget", "death", "dead", "stagger", "stun", "block", "parry",
        "dodge", "dash", "equip", "sheath", "unsheath", "sleep", "wake", "sit", "rest",
        "hold", "wait", "cast", "reload", "roar", "howl", "taunt", "spawn", "intro",
        "jump", "fall", "land", "climb", "swim", "carry", "eat", "drink", "pose",
        "victory", "defeat", "down", "getup", "flinch", "knockback", "hitreact",
    }
    local HEAVY_HINTS = {
        "slam", "stomp", "cleave", "quake", "wave", "charge", "pounce", "breath",
        "constrict", "volley", "barrage", "meteor", "collapse", "shatter", "skill2",
        "skill3", "skill4", "purge", "antler", "pillar", "venom", "poison", "spin",
    }

    local function isNonAttackName(low)
        if low == "run" or low == "sprint" then return true end
        for _, sub in ipairs(NON_ATTACK_SUB) do
            if low:find(sub, 1, true) then
                return true
            end
        end
        return false
    end

    local function isHeavyAttackName(low)
        for _, sub in ipairs(HEAVY_HINTS) do
            if low:find(sub, 1, true) then return true end
        end
        return false
    end

    local function registerAnim(inst, category, parentName)
        if not inst or not inst:IsA("Animation") then return end
        local digits = extractAnimDigits(inst.AnimationId)
        if not digits or digits == "0" then return end
        local low = inst.Name:lower()
        if isNonAttackName(low) then return end

        local heavy = isHeavyAttackName(low)
        local defaultFrac = heavy and 0.56 or 0.44
        local defaultLen  = heavy and 1.15 or 0.72
        if PE.animDb[digits] then return end

        PE.animDb[digits] = {
            id         = digits,
            name       = inst.Name,
            category   = category,
            owner      = parentName or category,
            hitFrac    = defaultFrac,
            defaultLen = defaultLen,
            isHeavy    = heavy,
        }
        PE.catalogCount = PE.catalogCount + 1
    end

    function PE.buildAnimCatalog()
        PE.loadCalibrations()

        -- 1. RS.Assets.Animations.Mobs
        local assets = ReplicatedStorage:FindFirstChild("Assets")
        local anims  = assets and assets:FindFirstChild("Animations")
        local mobsDir = anims and anims:FindFirstChild("Mobs")
        if mobsDir then
            for _, mobFolder in ipairs(mobsDir:GetChildren()) do
                for _, d in ipairs(mobFolder:GetDescendants()) do
                    if d:IsA("Animation") then
                        registerAnim(d, "Mob", mobFolder.Name)
                    end
                end
            end
        end

        -- 2. RS.Assets.Animations.Weapons (for Player vs Player parry)
        local wepDir = anims and anims:FindFirstChild("Weapons")
        if wepDir then
            for _, wFolder in ipairs(wepDir:GetChildren()) do
                for _, d in ipairs(wFolder:GetDescendants()) do
                    if d:IsA("Animation") then
                        registerAnim(d, "Weapon", wFolder.Name)
                    end
                end
            end
        end

        -- 3. RS.EldforgeAddons.SkillAnims & SkillAnimations
        local ea = ReplicatedStorage:FindFirstChild("EldforgeAddons")
        if ea then
            for _, folderName in ipairs({ "SkillAnims", "SkillAnimations", "SkillAnimationsUpper" }) do
                local sf = ea:FindFirstChild(folderName)
                if sf then
                    for _, d in ipairs(sf:GetDescendants()) do
                        if d:IsA("Animation") then
                            registerAnim(d, "Skill", d.Parent and d.Parent.Name or "Skill")
                        end
                    end
                end
            end
        end

        -- 4. Known Boss heavy/cue skill names lookup for MobCastKey & BossSkillCue fallback
        PE.BOSS_CUE_KEYS = {
            Werebear         = { Skill3 = true, Skill4 = true },
            Dragon           = { Skill3 = true, Skill4 = true },
            ["Boss Goblin"]  = { Skill3 = true, Skill4 = true },
            ["Mutant Bear"]  = { Skill1 = true },
            Greyhowl         = { Skill1 = true },
            Bloodmother      = { Skill2 = true, Purge = true },
            ["Centipede Boss"]= { Skill2 = true, Skill3 = true },
            Deer             = { AntlerCharge = true, HerdCall = true },
            Snake            = { TailConstrict = true, VenomVolley = true },
            Golem            = { RubbleSweep = true, QuakeStomp = true },
            ["Skeleton King"]= { GraveWave = true, PillarCleave = true, CollapseRoar = true },
            Mossback         = { Pounce = true },
        }

        -- Exact MobFx marker list from RojoShared.MobKit.MobFx
        PE.STRIKE_MARKERS = {
            Swing = true, Hit = true, Slam = true, Claw = true, Slash = true,
            Cleave = true, Punch = true, PunchB = true, Impact = true, AxeSlash = true,
            Uppercut = true, Sweep = true, Shatter = true, Spray = true, Throw = true,
        }
        PE.TELEGRAPH_MARKERS = {
            Telegraph = true, ChargeStart = true, Buzz = true, Compass = true,
            Whistle = true, Roar = true, Gust = true, Breath = true, Barrage = true,
        }

        PE.catalogReady = true
        PE.pushLog("INIT", "AnimDB", tostring(PE.catalogCount) .. " anims", ("Calibrated: %d"):format(PE.learnedCount))
    end

    PE.buildAnimCatalog()
    regCleanup(function() PE.flushCalibrations(true) end)
end
