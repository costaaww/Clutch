-- Clutch PVP: ligação do ESX ao ox_inventory (só com Config.CustomInventory = "ox").
-- O inventário é do ox: aqui as funções do xPlayer passam a pedir tudo ao ox_inventory, e as contas "money" e
-- "black_money" são itens. O ox avisa de cada mudança com xPlayer.syncInventory; o "bank" continua a ser do ESX.

if Config.CustomInventory ~= "ox" then
    return
end

local ITEM_ACCOUNTS <const> = { money = true, black_money = true }

local ox = exports.ox_inventory

---@type table<table, boolean> jogadores cujo inventário já veio do ox pelo menos uma vez
local synced = setmetatable({}, { __mode = "k" })

---@param accountName any
---@return string? conta que é um item do ox
local function itemAccount(accountName)
    local name = type(accountName) == "string" and string.lower(accountName)

    return name and ITEM_ACCOUNTS[name] and name or nil
end

---@param self table
---@param accountName string
---@param money any
---@param allowZero boolean
---@return number
local function checkAmount(self, accountName, money, allowZero)
    local valid = type(money) == "number" and money == money and math.abs(money) <= 9007199254740991
        and (money > 0 or (allowZero and money == 0))

    if not valid then
        error(("Tried To Set Account ^5%s^1 For Player ^5%s^1 To An Invalid Number -> ^5%s^1"):format(accountName, self.playerId, money))
    end

    return ESX.Math.Round(money)
end

ESX.RegisterPlayerFunctionOverrides("ox", {
    --- O que se grava em users.inventory (minimal): uma linha por espaço da grelha, com a rotação (r).
    getInventory = function(self)
        return function(minimal)
            -- Antes da primeira sincronização está aqui o que veio da base de dados: volta igual, para não se perder.
            if not minimal or not synced[self] then
                return self.inventory or {}
            end

            local items = {}

            for slot, item in pairs(self.inventory) do
                if item.count and item.count > 0 then
                    items[#items + 1] = {
                        name = item.name,
                        count = item.count,
                        slot = item.slot or slot,
                        metadata = item.metadata and next(item.metadata) and item.metadata or nil,
                        r = item.rot == 1 and 1 or nil,
                    }
                end
            end

            return items
        end
    end,

    getInventoryItem = function(self)
        return function(name, metadata)
            return ox:GetItem(self.source, name, metadata)
        end
    end,

    addInventoryItem = function(self)
        return function(name, count, metadata, slot)
            return (ox:AddItem(self.source, name, count or 1, metadata, slot)) == true
        end
    end,

    removeInventoryItem = function(self)
        return function(name, count, metadata, slot)
            return (ox:RemoveItem(self.source, name, count or 1, metadata, slot)) == true
        end
    end,

    setInventoryItem = function(self)
        return function(name, count, metadata)
            if ox:GetItemCount(self.source, name, metadata) == count then
                return
            end

            return (ox:SetItem(self.source, name, count, metadata)) == true
        end
    end,

    canCarryItem = function(self)
        return function(name, count, metadata)
            return ox:CanCarryItem(self.source, name, count, metadata) and true or false
        end
    end,

    canSwapItem = function(self)
        return function(firstItem, firstItemCount, testItem, testItemCount)
            return ox:CanSwapItem(self.source, firstItem, firstItemCount, testItem, testItemCount) and true or false
        end
    end,

    hasItem = function(self)
        return function(name, metadata)
            local count = ox:GetItemCount(self.source, name, metadata)

            if count > 0 then
                return ox:GetItem(self.source, name, metadata), count
            end

            return false
        end
    end,

    setMaxWeight = function(self)
        return function(newWeight)
            if type(newWeight) ~= "number" or newWeight ~= newWeight or newWeight < 0 or newWeight == math.huge then
                return false
            end

            self.maxWeight = newWeight
            self.triggerEvent("esx:setMaxWeight", self.maxWeight)

            return ox:SetMaxWeight(self.source, newWeight)
        end
    end,

    -- Dinheiro: primeiro o item (o ox sincroniza o saldo logo a seguir) e só depois os eventos do ESX. Se o item não
    -- couber ou não chegar, devolve false e nada muda.
    addAccountMoney = function(self)
        local base = self.addAccountMoney

        return function(accountName, money, reason)
            local account = itemAccount(accountName)

            if not account then
                return base(accountName, money, reason)
            end

            money = checkAmount(self, account, money, false)

            if money <= 0 or not ox:AddItem(self.source, account, money) then
                return false
            end

            TriggerEvent("esx:addAccountMoney", self.source, account, money, reason or "Unknown")

            return true
        end
    end,

    removeAccountMoney = function(self)
        local base = self.removeAccountMoney

        return function(accountName, money, reason)
            local account = itemAccount(accountName)

            if not account then
                return base(accountName, money, reason)
            end

            money = checkAmount(self, account, tonumber(money), false)

            if money <= 0 or not ox:RemoveItem(self.source, account, money) then
                return false
            end

            TriggerEvent("esx:removeAccountMoney", self.source, account, money, reason or "Unknown")

            return true
        end
    end,

    setAccountMoney = function(self)
        local base = self.setAccountMoney

        return function(accountName, money, reason)
            local account = itemAccount(accountName)

            if not account then
                return base(accountName, money, reason)
            end

            money = checkAmount(self, account, money, true)

            -- O evento esx:setAccountMoney sai do syncInventory.
            if ox:GetItemCount(self.source, account) ~= money and not ox:SetItem(self.source, account, money) then
                return false
            end

            return true
        end
    end,

    --- Chamada pelo ox_inventory sempre que o inventário deste jogador muda.
    syncInventory = function(self)
        return function(weight, maxWeight, items, accounts)
            self.weight = weight
            self.maxWeight = maxWeight
            self.inventory = items or {}
            synced[self] = true

            for name, amount in pairs(accounts or {}) do
                local account = ITEM_ACCOUNTS[name] and self.getAccount(name)

                if account and account.money ~= amount then
                    account.money = amount
                    self.triggerEvent("esx:setAccountMoney", account)
                    TriggerEvent("esx:setAccountMoney", self.source, name, amount, "Sync account with item")
                end
            end
        end
    end,
})

--- Chamada pelo load.lua quando um jogador entra. Se o ox ainda estiver a arrancar, é ele que carrega quem já cá está.
function setPlayerInventory(_, xPlayer, inventory)
    if GetResourceState("ox_inventory") == "started" then
        ox:setPlayerInventory(xPlayer, inventory or {})
    end
end
