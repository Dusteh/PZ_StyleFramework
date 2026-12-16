-- Credit for what powers do (SF_Credit.lua): a kill counts in Zombies Killed, a strike towards the Favourite Weapon
-- of the weapon in hand, on the world's side and, in multiplayer, on the attacker's own client. Loaded by
-- tests/offline.lua (T: check, SF, Player). Stubs instanceof, isServer, isClient and sendServerCommand; all put back.
return function(T)
    local check, SF = T.check, T.SF
    require "StyleFramework/SF_Credit"
    require "StyleFramework/SF_Powers"
    local realInstanceof, realServer, realClient, realSend = instanceof, isServer, isClient, sendServerCommand

    local ok, err = pcall(function()
        instanceof = function(o, class)
            if type(o) ~= "table" then return false end
            if class == "IsoZombie" then return o.zombie == true end
            if class == "HandWeapon" then return o.weapon == true end
            if class == "IsoPlayer" then return o.isPlayer == true end
            return false
        end
        isServer = function() return false end
        isClient = function() return false end

        local function Weapon(name, kind)
            return { weapon = true, getType = function() return kind or "Staff" end,
                getScriptItem = function() return { getDisplayName = function() return name end } end }
        end
        local function Mage()
            local p = T.Player(0)
            p.kills = 0
            function p:getZombieKills() return self.kills end
            function p:setZombieKills(n) self.kills = n end
            function p:getX() return 0 end
            function p:getY() return 0 end
            function p:getZ() return 0 end
            function p:isDead() return false end
            function p:isLocalPlayer() return true end
            function p:getOnlineID() return 1 end
            return p
        end
        local function Zombie(health)
            local z = { zombie = true, health = health or 1, md = {} }
            function z:isDead() return self.health <= 0 end
            function z:getHealth() return self.health end
            function z:setHealth(v) self.health = v end
            function z:Kill(by) self.health, self.killedBy = 0, by end
            function z:getModData() return self.md end
            function z:getX() return 1 end
            function z:getY() return 0 end
            function z:getZ() return 0 end
            function z:getOnlineID() return 7 end
            return z
        end

        local p = Mage()
        p.primary = Weapon("Librem Staff")
        SF.damageCharacter(p, Zombie(1), 0.4, 0)
        check(p.kills == 0 and p.modData["Fav:Librem Staff"] == 1,
            "credit: a strike that doesn't kill counts towards the favourite weapon, not the kills")
        local z = Zombie(0.3)
        SF.damageCharacter(p, z, 0.4, 0)
        check(z.killedBy == p and p.kills == 1 and p.modData["Fav:Librem Staff"] == 2,
            "credit: one that kills counts in Zombies Killed too")
        check(SF.damageCharacter(p, z, 0.4, 0) == false and p.kills == 1, "credit: a dead one again counts nothing")

        p.primary, p.secondary = nil, Weapon("Librem")
        check(SF.creditItem(p) == p.secondary, "credit: the other hand's weapon, with the main hand empty")
        p.primary, p.secondary = Weapon("Bare", "BareHands"), nil
        SF.damageCharacter(p, Zombie(0.1), 1, 0)
        check(p.kills == 2 and p.modData["Fav:Bare"] == nil and SF.creditItem(p) == nil,
            "credit: bare hands: the kill counts, no favourite weapon")

        p.primary = Weapon("Photon Sword")
        SF.damageCharacter(p, Zombie(0.1), 1, 0, { noFavourite = true })
        check(p.kills == 3 and p.modData["Fav:Photon Sword"] == nil,
            "credit: a bonus on a weapon hit counted already: the kill, not the favourite")
        check(SF.killCharacter(p, Zombie(1)) and p.kills == 4 and p.modData["Fav:Photon Sword"] == 1,
            "credit: SF.killCharacter kills and counts")
        check(not SF.killCharacter(p, Zombie(0)) and p.kills == 4, "credit: killing one already dead counts nothing")

        local npc = { md = {} }
        check(not SF.creditHit(npc, Zombie(1), true) and not SF.creditHit(nil, Zombie(1), true),
            "credit: only a real player is credited")
        local other = Mage()
        check(not SF.creditHit(p, other, true) and p.kills == 4, "credit: never for striking a player")

        -- Multiplayer: the server keeps its count and tells the attacker's client, which keeps its own.
        isServer = function() return true end
        local sent
        sendServerCommand = function(_, _, message) sent = message end
        p.primary = Weapon("Librem Staff")
        local victim = Zombie(0.1)
        SF.damageCharacter(p, victim, 1, 0)
        check(p.kills == 5 and sent and sent.effect == "sf:credit" and sent.data.kill == true
            and sent.data.fav == "Librem Staff", "credit: the server counts it and tells the clients ("
            .. tostring(sent and sent.effect) .. ")")
        local credit = SF.getEffect("sf:credit")
        check(credit.server(p, nil) == false, "credit: a client can't ask for credit")
        isServer, isClient = function() return false end, function() return true end
        local mine = Mage()
        credit.show(mine, victim, nil, sent.data)
        check(mine.kills == 1 and mine.modData["Fav:Librem Staff"] == 1, "credit: the attacker's client keeps it too")
        function mine:isLocalPlayer() return false end
        credit.show(mine, victim, nil, sent.data)
        check(mine.kills == 1, "credit: other clients don't")
        isClient = function() return false end
        function mine:isLocalPlayer() return true end
        credit.show(mine, victim, nil, sent.data)
        check(mine.kills == 1, "credit: single player counts it once, on the world's side")
    end)
    instanceof, isServer, isClient, sendServerCommand = realInstanceof, realServer, realClient, realSend
    if not ok then error(err, 0) end
end
