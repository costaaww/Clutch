const fs=require('fs');const A=require('./anchors.json');const M=require('../out/skinmod.json');const SP=require('./spec.json');
const f=v=>`vec3(${v.map(x=>x.toFixed(4)).join(', ')})`;
let L=[];
L.push(`-- Acessórios com o tema da skin (modelos w_vg_at_<peça>_<tema> em stream/attach, gerados no Blender).`);
L.push(`-- Com uma skin, os acessórios normais do GTA ficam escondidos debaixo dela; estas peças são desenhadas por cima,`);
L.push(`-- presas à skin, para se verem. Aparecem sozinhas quando a arma tem a skin e o acessório (Loadout), na mão, na Loja e nos Loadouts.`);
L.push(`-- Parts: [arma][acessório do Loadout] = tipo de peça. Anchors: [modelo da skin] = pontos de encaixe (no referencial da skin).`);
L.push(`-- As skins estão partidas em peças (tools/skin-attach/skinmod.py): mzp = ponta do cano da skin (sai com silenciador, freio ou cano pesado),`);
L.push(`-- core = corpo da skin (o modelo que se cria; nome novo porque o jogo guardava os antigos em cache), gripp = punho da skin (Combat PDW).`);
L.push(`-- magp = carregador da skin (sai com carregador alargado ou tambor), magx = carregador da skin mais comprido (o carregador alargado).`);
L.push(`-- Gerado por um script a partir dos modelos das skins: não editar à mão (a não ser para afinar um ponto).`);
L.push(`SkinAttach = {`);
L.push(`    BarrelLen = 0.055, -- o cano pesado empurra a peça da boca do cano para a frente`);
L.push(`    Parts = {`);
for(const [w,m] of Object.entries(SP.weapons)) L.push(`        ${w} = { ${Object.entries(m).map(([k,v])=>`${k} = '${v}'`).join(', ')} },`);
L.push(`    },`);
L.push(`    Anchors = {`);
for(const [m,a] of Object.entries(A)){
  let mz=a.muzzle;
  if(a.theme==='rally'&&(a.weapon==='pistol'||a.weapon==='pistol50')) mz=A[`w_vg_${a.weapon}_field`].muzzle; // o escape do Rally não é o cano
  const r=M[m]||{};
  if(r.muzzle_cut!==undefined) mz=[r.muzzle_cut,0,a.bore];
  const p=[`weapon = '${a.weapon}'`,`core = '${r.core}'`,`muzzle = ${f(mz)}`];
  const sight=r.sight||a.sight;
  if(sight)p.push(`sight = ${f(sight)}`);
  if(a.flash){p.push(`flash = ${f(a.flash)}`);p.push(`side = ${a.flash_side}`)}
  let grip=r.grip||a.grip;
  const VB=require('./vanbones.json');
  if(grip&&VB[a.weapon]) grip=[VB[a.weapon].grip_s[0],0,grip[2]];  // the hand goes where the GTA grip is
  if(grip)p.push(`grip = ${f(grip)}`);
  p.push(`mag = ${f(a.mag)}`);p.push(`tilt = ${a.mag_tilt.toFixed(1)}`);
  if(r.grip_piece)p.push(`gripp = '${r.grip_piece}'`);
  if(r.muzzle_piece)p.push(`mzp = '${r.muzzle_piece}'`);
  if(r.mag_piece){p.push(`magp = '${r.mag_piece}'`);p.push(`magx = '${r.magx}'`);p.push(`magwell = ${f(r.magwell)}`)}
  L.push(`        ${m} = { ${p.join(', ')} },`);
}
L.push(`    },`);
L.push(`}`);
L.push(``);
L.push(`for weaponId, list in pairs(SkinAttach.Parts) do`);
L.push(`    for id in pairs(list) do`);
L.push(`        assert(Loadout.ById[weaponId] and Loadout.ById[weaponId][id], ('SkinAttach: acessório desconhecido %s/%s'):format(weaponId, id))`);
L.push(`    end`);
L.push(`end`);
L.push(`for model, a in pairs(SkinAttach.Anchors) do`);
L.push(`    assert(a.core, ('SkinAttach: falta o corpo da skin %s'):format(model))`);
L.push(`    assert(Shop.SkinData[model], ('SkinAttach: skin desconhecida %s'):format(model))`);
L.push(`end`);
fs.writeFileSync('D:/pvp/server-data/resources/[pvp]/pvp/shared/weaponattach.lua',L.join('\n')+'\n');
