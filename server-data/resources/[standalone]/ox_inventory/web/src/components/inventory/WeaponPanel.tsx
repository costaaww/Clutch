import React from 'react';
import { useAppSelector } from '../../store';
import { selectLeftInventory } from '../../store/inventory';
import { fetchNui } from '../../utils/fetchNui';
import { getItemUrl, isSlotWithItem } from '../../helpers';
import { Items } from '../../store/items';
import { Locale } from '../../store/locale';

/**
 * Barra no topo do ecrã, visível enquanto o Alt está pressionado com o rato sobre uma arma:
 * mostra as balas (carregador/total) e os componentes montados. Clicar num componente remove-o.
 * Largar o Alt fecha a barra (ver useGridHotkeys).
 */
const WeaponPanel: React.FC = () => {
  const panel = useAppSelector((state) => state.contextMenu.weaponPanel);
  const inventory = useAppSelector(selectLeftInventory);

  if (!panel) return null;

  const weapon = inventory.items[panel.slot - 1];

  if (!weapon || !isSlotWithItem(weapon)) return null;

  const components: string[] = weapon.metadata?.components ?? [];
  const ammo = weapon.metadata?.ammo;

  return (
    <div className="weapon-extras">
      <div className="weapon-extras-title">
        <span>{Locale.ui_weapon_components || 'Componentes da arma'}</span>
        <span className="weapon-extras-name">{weapon.metadata?.label || Items[weapon.name]?.label || weapon.name}</span>
        {ammo !== undefined && (
          <span className="weapon-extras-ammo">
            {Locale.ui_ammo}: {weapon.metadata?.ammoInClip !== undefined ? `${weapon.metadata.ammoInClip}/${Math.max(0, ammo - weapon.metadata.ammoInClip)}` : ammo}
          </span>
        )}
      </div>

      <div className="weapon-extras-list">
        {components.length === 0 ? (
          <div className="weapon-extras-empty">{Locale.ui_no_components || 'Sem acessórios'}</div>
        ) : (
          components.map((name) => (
            <div
              className="weapon-extras-slot"
              key={name}
              title={Locale.ui_click_remove || 'Clica para remover'}
              onClick={() => fetchNui('removeComponent', { component: name, slot: weapon.slot }).catch(() => undefined)}
            >
              <div className="weapon-extras-image" style={{ backgroundImage: `url(${getItemUrl(name)})` }} />
              <div className="weapon-extras-label">{Items[name]?.label || name}</div>
            </div>
          ))
        )}
      </div>
    </div>
  );
};

export default WeaponPanel;
