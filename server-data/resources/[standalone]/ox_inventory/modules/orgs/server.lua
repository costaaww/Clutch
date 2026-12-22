if not lib then return end

-- Organizações (servidor): regista os baús da org e da chefia. Configuração em data/orgs.lua.
local cfg = lib.load('data.orgs')

if not cfg or cfg.enabled == false then return end

---Número do grau do chefe para um job (ESX.Jobs), para o baú da chefia só abrir a quem o tem.
---@param job string
---@return integer
local function bossGrade(job)
    local ok, ESX = pcall(function() return exports.es_extended:getSharedObject() end)
    local jobData = ok and ESX and ESX.Jobs and ESX.Jobs[job]

    if jobData and jobData.grades then
        for grade, g in pairs(jobData.grades) do
            if g.name == (cfg.bossGradeName or 'boss') then return tonumber(grade) or tonumber(g.grade) or 0 end
        end
    end

    lib.print.warn(('orgs: grau "%s" não encontrado em ESX.Jobs[%s]; o baú da chefia fica aberto a todos os graus'):format(cfg.bossGradeName or 'boss', job))

    return 0
end

local function register()
    for key, org in pairs(cfg.orgs or {}) do
        local job = org.job or key
        local stash = org.stash or cfg.stash or {}
        local boss = org.bossStash or cfg.bossStash or {}
        local coords = org.actions
        local society = 'society_'..job
		TriggerEvent('esx_society:registerSociety', job, org.label, society, society, society, {type = 'private'})
        exports.ox_inventory:RegisterStash(job, org.label or job, stash.slots or 100, stash.weight or 200000, false, { [job] = 0 }, coords)
        exports.ox_inventory:RegisterStash(job .. '_chefes', (org.label or job) .. ' (Chefia)', boss.slots or 50, boss.weight or 100000, false, { [job] = bossGrade(job) }, coords)
    end
end

-- o ESX precisa de ter carregado os jobs
CreateThread(function()
    Wait(1000)
    register()
end)

AddEventHandler('esx:jobsLoaded', function() register() end)
