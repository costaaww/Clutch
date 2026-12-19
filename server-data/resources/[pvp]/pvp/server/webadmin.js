// Aleatórios seguros e hashes para o painel de administração (server/webadmin.lua): o Lua do FiveM não tem
// um gerador criptográfico. Tokens de sessão, códigos de emparelhamento e chaves dos dispositivos saem daqui.
const crypto = require('crypto');

exports('webadminRandom', (bytes) => crypto.randomBytes(Math.min(Math.max(Number(bytes) || 24, 4), 64)).toString('hex'));
exports('webadminCode', () => String(crypto.randomInt(0, 100000000)).padStart(8, '0'));
exports('webadminHash', (text) => crypto.createHash('sha256').update(String(text)).digest('hex'));
