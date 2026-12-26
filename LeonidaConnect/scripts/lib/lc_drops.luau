-- Leonida Connect: drugs lying on the ground (`scripts/lib/lc_drops.luau`)
--
-- A drop is a package of a drug on the ground with the game's own interaction
-- prompt on it ("PICK UP WEED"). Picking it up puts one of the drug in the
-- player's inventory (lc_goods does that part).
--
-- The package is one of the game's own props. A script cannot make an object,
-- so the prop is asked of Vice Hustling's helper plugin, drug-inv.asi
-- (sylvester, CC BY-NC 4.0), with its own request line in vise.log; the models
-- are the ones that mod hands over at a sale. Without the plugin there is no
-- package to see, but the prompt is still there and the pick-up still works.
--
--   local Drops = require("lc_drops")(vise, log)
--   Drops.spawn(drug) -> true, or false and why
--   Drops.tick(dt, x, y) -> the drop whose prompt was pressed, or nil
--   Drops.take(drop)        remove it (it was picked up)
--   Drops.clear()

return function(vise, log)
    local Drops = {}

    local FIRST_SLOT, SLOTS = 8, 8 -- the plugin has 16 prop slots; Vice Hustling uses the low ones
    local AHEAD = 1.3 -- metres in front of the player
    -- Metres between two packages. The helper plugin makes no second object of
    -- a model within 0.6 m of one that is there: closer than that, the new
    -- package would have its prompt and nothing to see.
    local SPACE = 0.9
    local FORGET = 200 -- metres: a drop left this far behind is removed
    -- The game's props, by 64-bit model key (MurmurHash3 of the model's name)
    local MODELS = {
        weed = "6617d8869e9fb710", -- prop_am_com_drugs_weed_bagged_01a
        cocaine = "4353fab406b0e1d1", -- prop_am_com_drugs_coke_bagged_02a
        crystal = "4622341466e1fc28", -- prop_am_com_drugs_meth_bagged_01a
        ecstasy = "2c48ec052b629f3f", -- prop_am_pill_bag_01a
        acid = "2c48ec052b629f3f",
        percocets = "2c48ec052b629f3f",
        anabolics = "2c48ec052b629f3f",
    }
    local OTHER = "62345dc1b7f06d8e" -- prop_am_paper_bag_01a

    local okP, Prompt = pcall(require, "prompt_helpers")
    local okN, Nav = pcall(require, "world_nav")
    if not okP then
        log("prompt_helpers missing, no drops. " .. tostring(Prompt))
    end

    local drops = {} -- slot -> { slot, drug, x, y, z, prompt, wait }
    Drops.list = drops

    local function free_slot()
        for slot = FIRST_SLOT, FIRST_SLOT + SLOTS - 1 do
            if drops[slot] == nil then
                return slot
            end
        end
        return nil
    end

    -- A spot on the ground just in front of the player, a little to one side
    -- for each drop already there so that they do not pile up.
    local function spot_ahead(n)
        local okPed, ped = pcall(vise.native.call, "PLAYER::PLAYER_PED_ID", "->h")
        if not okPed or type(ped) ~= "string" then
            return nil
        end
        local side = ((n % 3) - 1) * SPACE
        local back = (n // 3) * SPACE
        local ok, x, y, z = pcall(vise.native.call, "ENTITY::GET_OFFSET_FROM_ENTITY_IN_WORLD_COORDS", "h,v3->v3", ped, side, AHEAD + back, 0)
        if not ok or type(x) ~= "number" or type(y) ~= "number" or type(z) ~= "number" then
            return nil
        end
        local ground = z - 1.0 -- the player's middle is about a metre up
        if okN and Nav.resolve_ground_z ~= nil then
            local okG, gz, hit = pcall(Nav.resolve_ground_z, x, y, z, z - 1.0)
            if okG and type(gz) == "number" and hit == true then
                ground = gz
            end
        end
        local okH, heading = pcall(vise.native.call, "ENTITY::GET_ENTITY_HEADING", "h->f32", ped)
        return x, y, ground, if okH and type(heading) == "number" then math.deg(heading) else 0
    end

    function Drops.spawn(drug)
        if not okP then
            return false, "the game's prompts are missing"
        end
        local slot = free_slot()
        if slot == nil then
            return false, "pick some up first"
        end
        -- the first spot in front of the player that is clear of every package
        local x, y, z, heading
        for n = 0, 17 do
            x, y, z, heading = spot_ahead(n)
            if x == nil then
                return false, "your position is unknown"
            end
            local clear = true
            for _, other in pairs(drops) do
                if (other.x - x) ^ 2 + (other.y - y) ^ 2 < (SPACE - 0.05) ^ 2 then
                    clear = false
                    break
                end
            end
            if clear then
                break
            end
        end
        -- the package: asked of the helper plugin
        vise.log(string.format("drug_dealer: PROP S %d %s %.2f %.2f %.2f %.1f", slot, MODELS[drug.id] or OTHER, x, y, z, heading))
        drops[slot] = { slot = slot, drug = drug, x = x, y = y, z = z, prompt = nil, wait = 0 }
        log(string.format("drop / %s / slot %d / %.1f %.1f %.1f", drug.name, slot, x, y, z))
        return true, nil
    end

    function Drops.take(drop)
        if drops[drop.slot] ~= drop then
            return
        end
        if drop.prompt ~= nil and okP then
            pcall(Prompt.remove, drop.prompt)
        end
        vise.log(string.format("drug_dealer: PROP D %d", drop.slot))
        drops[drop.slot] = nil
    end

    function Drops.clear()
        for _, drop in pairs(table.clone(drops)) do
            Drops.take(drop)
        end
    end

    -- Every tick, with the player's position. Returns the drop picked up, if any.
    function Drops.tick(dt, px, py)
        if not okP then
            return nil
        end
        local picked = nil
        for _, drop in pairs(table.clone(drops)) do
            if px ~= nil and math.sqrt((drop.x - px) ^ 2 + (drop.y - py) ^ 2) > FORGET then
                log("drop left behind / " .. drop.drug.name)
                Drops.take(drop)
            else
                drop.wait -= dt
                if drop.prompt == nil or not Prompt.exists(drop.prompt) then
                    -- the game drops a prompt when its script ends or a save loads: made again
                    if drop.wait <= 0 then
                        drop.wait = 1.5
                        local id = Prompt.at(drop.x, drop.y, drop.z + 0.25, "PICK UP " .. string.upper(drop.drug.name))
                        drop.prompt = id
                    end
                elseif picked == nil and Prompt.pressed(drop.prompt) then
                    picked = drop
                end
            end
        end
        return picked
    end

    if vise.on_unload ~= nil then
        pcall(vise.on_unload, function()
            for slot in pairs(drops) do
                vise.log(string.format("drug_dealer: PROP D %d", slot))
            end
        end)
    end

    return Drops
end
