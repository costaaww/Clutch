if not lib then return end

-- XP de craft por jogador (guardado em `ox_crafting_xp`). Só servidor.
local Config = require 'modules.grid.shared'
local cfg = Config.Crafting

---@class OxCraftingXp
local Xp = {}

local cache = {} ---@type table<string, table<string, number>>
local ready = false

CreateThread(function()
    if not cfg.enabled then return end

    MySQL.ready(function()
        -- Cria a tabela automaticamente ao iniciar o resource (não faz nada se já existir).
        local ok, err = pcall(MySQL.query.await, [[CREATE TABLE IF NOT EXISTS `ox_crafting_xp` (
            `owner` VARCHAR(80) NOT NULL,
            `skill` VARCHAR(40) NOT NULL,
            `xp` INT NOT NULL DEFAULT 0,
            PRIMARY KEY (`owner`, `skill`)
        ) ENGINE=InnoDB]])

        if not ok then
            warn(('não foi possível criar a tabela ox_crafting_xp: %s'):format(err))
        end

        -- Tabela `jobs` (ESX) com a coluna `metadata` onde fica o XP do job: {"xp": {"<skill>": 60}}.
        -- Cria a tabela se não existir e acrescenta a coluna se faltar (não altera dados existentes).
        ok, err = pcall(MySQL.query.await, [[CREATE TABLE IF NOT EXISTS `jobs` (
            `name` VARCHAR(50) NOT NULL,
            `label` VARCHAR(50) DEFAULT NULL,
            `whitelisted` TINYINT(1) NOT NULL DEFAULT 0,
            `metadata` LONGTEXT NULL,
            PRIMARY KEY (`name`)
        ) ENGINE=InnoDB]])

        if not ok then
            warn(('não foi possível criar a tabela jobs: %s'):format(err))
        else
            local has = MySQL.scalar.await([[SELECT COUNT(*) FROM `information_schema`.`COLUMNS`
                WHERE `TABLE_SCHEMA` = DATABASE() AND `TABLE_NAME` = 'jobs' AND `COLUMN_NAME` = 'metadata']])

            if (tonumber(has) or 0) == 0 then
                ok, err = pcall(MySQL.query.await, 'ALTER TABLE `jobs` ADD COLUMN `metadata` LONGTEXT NULL')

                if not ok then warn(('não foi possível criar a coluna jobs.metadata: %s'):format(err)) end
            end
        end

        ready = true
    end)
end)

---XP total necessário para ALCANÇAR um nível.
---@param level number
---@return number
function Xp.threshold(level)
    if level <= 1 then return 0 end

    return math.floor(cfg.baseXp * (level - 1) ^ cfg.exponent)
end

---@param xp number
---@return number level
function Xp.levelFromXp(xp)
    local level = 1

    while level < cfg.maxLevel and xp >= Xp.threshold(level + 1) do
        level += 1
    end

    return level
end

---@param owner string
---@return table<string, number>?
local function load(owner)
    if cache[owner] then return cache[owner] end

    while not ready do Wait(100) end

    local rows = MySQL.query.await('SELECT `skill`, `xp` FROM `ox_crafting_xp` WHERE `owner` = ?', { owner }) or {}
    local data = {}

    for i = 1, #rows do data[rows[i].skill] = rows[i].xp end

    cache[owner] = data

    return data
end

---@param skill? string
---@return string
local function skillName(skill)
    return skill or cfg.defaultSkill
end

---@param skill string
---@param xp number
local function buildInfo(skill, xp)
    local level = Xp.levelFromXp(xp)

    return {
        skill = skill,
        level = level,
        xp = xp,
        current = Xp.threshold(level),
        next = level < cfg.maxLevel and Xp.threshold(level + 1) or nil,
    }
end

---@param owner string
---@param skill? string
---@return { level: number, xp: number, current: number, next: number?, skill: string }
function Xp.info(owner, skill)
    skill = skillName(skill)

    return buildInfo(skill, cfg.enabled and owner and load(owner)?[skill] or 0)
end

---@param owner string
---@param skill? string
---@return number
function Xp.level(owner, skill)
    return Xp.info(owner, skill).level
end

---@param owner string
---@param skill? string
---@param amount number
---@return table info, boolean leveledUp
function Xp.add(owner, skill, amount)
    skill = skillName(skill)

    local before = Xp.info(owner, skill)

    if not cfg.enabled or not owner or type(amount) ~= 'number' or amount <= 0 then return before, false end

    local data = load(owner)
    data[skill] = (data[skill] or 0) + math.floor(amount)

    MySQL.prepare('INSERT INTO `ox_crafting_xp` (`owner`, `skill`, `xp`) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE `xp` = VALUES(`xp`)', { owner, skill, data[skill] })

    local after = Xp.info(owner, skill)

    return after, after.level > before.level
end

---Define o XP absoluto (admin / exports).
---@param owner string
---@param skill? string
---@param xp number
function Xp.set(owner, skill, xp)
    skill = skillName(skill)

    local data = load(owner)
    data[skill] = math.max(0, math.floor(xp))

    MySQL.prepare('INSERT INTO `ox_crafting_xp` (`owner`, `skill`, `xp`) VALUES (?, ?, ?) ON DUPLICATE KEY UPDATE `xp` = VALUES(`xp`)', { owner, skill, data[skill] })
end

---------------------------------------------------------------------------------------------------------------
-- XP do JOB (guardado em `jobs.metadata` -> {"xp": {"<skill>": número}}). É partilhado por todo o job.

local jobCache = {} ---@type table<string, { t: number, xp: table<string, number> }>
local jobLock = {} ---@type table<string, boolean>
local JOB_TTL = 30000 -- ms; depois disto volta a ler a base de dados (permite editar a tabela à mão)

---@param raw any
---@return table
local function decodeMeta(raw)
    if type(raw) == 'table' then return raw end

    if type(raw) == 'string' and raw ~= '' then
        local ok, meta = pcall(json.decode, raw)

        if ok and type(meta) == 'table' then return meta end
    end

    return {}
end

---@param job string
---@return table<string, number>
local function loadJob(job)
    local cached = jobCache[job]

    if cached and GetGameTimer() - cached.t < JOB_TTL then return cached.xp end

    while not ready do Wait(100) end

    local meta = decodeMeta(MySQL.scalar.await('SELECT `metadata` FROM `jobs` WHERE `name` = ?', { job }))
    local xp = type(meta.xp) == 'table' and meta.xp or {}

    jobCache[job] = { t = GetGameTimer(), xp = xp }

    return xp
end

---@param job string?
---@param skill? string
function Xp.jobInfo(job, skill)
    skill = skillName(skill)

    return buildInfo(skill, cfg.enabled and job and tonumber(loadJob(job)[skill]) or 0)
end

---@param job string?
---@param skill? string
---@return number
function Xp.jobLevel(job, skill)
    return Xp.jobInfo(job, skill).level
end

---@param job string
---@param skill string
---@param fn fun(xp: table<string, number>): boolean? devolve false para não gravar
local function mutateJob(job, skill, fn)
    while not ready do Wait(100) end
    while jobLock[job] do Wait(10) end

    jobLock[job] = true

    local ok, err = pcall(function()
        -- lê o valor mais recente (pode ter sido alterado na base de dados) para não apagar outras chaves do metadata
        local meta = decodeMeta(MySQL.scalar.await('SELECT `metadata` FROM `jobs` WHERE `name` = ?', { job }))

        meta.xp = type(meta.xp) == 'table' and meta.xp or {}

        if fn(meta.xp) == false then return end

        local affected = MySQL.update.await('UPDATE `jobs` SET `metadata` = ? WHERE `name` = ?', { json.encode(meta), job })

        if (affected or 0) == 0 then
            warn(('o job "%s" não existe na tabela jobs: XP não guardado'):format(job))
        end

        jobCache[job] = { t = GetGameTimer(), xp = meta.xp }
    end)

    jobLock[job] = nil

    if not ok then warn(('erro ao guardar o XP do job "%s": %s'):format(job, err)) end
end

---@param job string?
---@param skill? string
---@param amount number
---@return table info, boolean leveledUp
function Xp.jobAdd(job, skill, amount)
    skill = skillName(skill)

    local before = Xp.jobInfo(job, skill)

    if not cfg.enabled or not job or type(amount) ~= 'number' or amount <= 0 then return before, false end

    mutateJob(job, skill, function(xp)
        xp[skill] = (tonumber(xp[skill]) or 0) + math.floor(amount)
    end)

    local after = Xp.jobInfo(job, skill)

    return after, after.level > before.level
end

---@param job string
---@param skill? string
---@param value number
function Xp.jobSet(job, skill, value)
    skill = skillName(skill)

    mutateJob(job, skill, function(xp)
        xp[skill] = math.max(0, math.floor(value))
    end)
end

exports('GetJobCraftingXp', function(job, skill) return Xp.jobInfo(job, skill) end)
exports('AddJobCraftingXp', function(job, skill, amount) return Xp.jobAdd(job, skill, amount) end)
exports('SetJobCraftingXp', Xp.jobSet)
exports('RefreshJobCraftingXp', function(job) if job then jobCache[job] = nil else table.wipe(jobCache) end end)

exports('GetCraftingXp', function(owner, skill) return Xp.info(owner, skill) end)
exports('AddCraftingXp', function(owner, skill, amount) return Xp.add(owner, skill, amount) end)
exports('SetCraftingXp', Xp.set)

return Xp
