const fs=require('fs');
const A=require('./anchors.json');
// weapon -> attachment id -> part type
const W={
 pistol:{flash:'fl_s',mag2:'mag_s',supp:'sup_s'},
 pistol50:{flash:'fl_s',mag2:'mag_s',supp:'sup_s'},
 microsmg:{flash:'fl_s',scope:'sc_macro',mag2:'mag_m',supp:'sup_s'},
 advancedrifle:{flash:'fl_l',scope:'sc_small',mag2:'mag_l',supp:'sup_l'},
 combatpdw:{flash:'fl_l',scope:'sc_small',grip:'gripv',mag2:'mag_m',drum:'drum8_pdw'},
 assaultsmg:{flash:'fl_l',scope:'sc_macro',mag2:'mag_m',supp:'sup_l'},
 bullpuprifle:{flash:'fl_l',scope:'sc_small',grip:'gripv',mag2:'mag_l',supp:'sup_l'},
 specialcarbine:{flash:'fl_l',scope:'sc_med',grip:'gripv',mag2:'mag_l',supp:'sup_l',drum:'drum10_sc'},
 bullpuprifle_mk2:{holo:'sc_holo',flash:'fl_l',flat:'mz_flat',grip:'gripv2',macro:'sc_macro',tactical:'mz_tac',mag2:'mag_l',precision:'mz_prec',scope:'sc_small',supp:'sup_l',heavy:'barrel'},
 specialcarbine_mk2:{holo:'sc_holo',flash:'fl_l',flat:'mz_flat',grip:'gripv2',macro:'sc_macro',tactical:'mz_tac',mag2:'mag_l',precision:'mz_prec',scope:'sc_large',supp:'sup_l',heavy:'barrel'},
};
const themes={};let combos=0;
for(const [m,a] of Object.entries(A)){const s=themes[a.theme]=themes[a.theme]||new Set();for(const p of Object.values(W[a.weapon])){s.add(p);combos++}}
const out={weapons:W,themes:{}};let n=0;for(const [t,s] of Object.entries(themes)){out.themes[t]=[...s].sort();n+=s.size}
fs.writeFileSync('spec.json',JSON.stringify(out,null,1));console.log('models',n,'combos',combos);for(const [t,s] of Object.entries(out.themes))console.log(t,s.length,s.join(' '));
