import React, { useEffect, useMemo, useState } from 'react';
import { useAppSelector } from '../../store';
import { selectLeftInventory, selectRightInventory } from '../../store/inventory';
import { getGridWidth, getVisibleRows } from '../../helpers/grid';
import { getItemUrl } from '../../helpers';
import { fetchNui } from '../../utils/fetchNui';
import useNuiEvent from '../../hooks/useNuiEvent';
import { Locale } from '../../store/locale';
import { GarageVehicle } from '../../typings';

type TrunkItem = { name: string; label: string; count: number };

const SORTS = ['plate-asc', 'plate-desc', 'name-asc', 'name-desc'] as const;

const sortLabel = (mode: (typeof SORTS)[number]) =>
  ({
    'plate-asc': Locale.ui_order_plate_asc || 'Matrícula ↑',
    'plate-desc': Locale.ui_order_plate_desc || 'Matrícula ↓',
    'name-asc': Locale.ui_order_name_asc || 'Nome ↑',
    'name-desc': Locale.ui_order_name_desc || 'Nome ↓',
  })[mode];

/** Garagem: lista de veículos (matrícula, nome, favorito, tirar/pagar) com estado e porta-bagagens ao expandir. */
const GaragePanel: React.FC = () => {
  const inventory = useAppSelector(selectRightInventory);
  const left = useAppSelector(selectLeftInventory);
  const cols = getGridWidth(left);
  const rows = getVisibleRows(left);

  const vehicles = inventory.garage?.vehicles ?? [];
  const isPound = !!inventory.garage?.isPound;

  const [search, setSearch] = useState('');
  const [sort, setSort] = useState(0);
  const [open, setOpen] = useState<string | null>(null);
  const [editing, setEditing] = useState<string | null>(null);
  const [alias, setAlias] = useState('');
  const [trunks, setTrunks] = useState<Record<string, TrunkItem[]>>({});

  useNuiEvent<{ id: string; items: TrunkItem[] }>('garageTrunk', ({ id, items }) =>
    setTrunks((current) => ({ ...current, [id]: items })),
  );

  // lista nova do servidor (favoritar, mudar nome): o porta-bagagens volta a ser pedido ao expandir
  useEffect(() => {
    if (open && !vehicles.some((v) => v.id === open)) setOpen(null);
    if (editing && !vehicles.some((v) => v.id === editing)) setEditing(null);
  }, [vehicles, open, editing]);

  const list = useMemo(() => {
    const term = search.trim().toLowerCase();
    const mode = SORTS[sort];
    const byName = mode.startsWith('name');
    const dir = mode.endsWith('desc') ? -1 : 1;

    const matches = vehicles.filter(
      (v) =>
        !term ||
        v.plate.toLowerCase().includes(term) ||
        v.label.toLowerCase().includes(term) ||
        v.alias.toLowerCase().includes(term),
    );

    const compare = (a: GarageVehicle, b: GarageVehicle) => {
      if (a.inGarage !== b.inGarage) return a.inGarage ? -1 : 1;

      const av = (byName ? a.alias || a.label : a.plate).toLowerCase();
      const bv = (byName ? b.alias || b.label : b.plate).toLowerCase();

      return av.localeCompare(bv, undefined, { numeric: true, sensitivity: 'base' }) * dir;
    };

    return {
      favorites: matches.filter((v) => v.favorite).sort(compare),
      others: matches.filter((v) => !v.favorite).sort(compare),
    };
  }, [vehicles, search, sort]);

  const toggle = (vehicle: GarageVehicle) => {
    if (open === vehicle.id) return setOpen(null);

    setOpen(vehicle.id);

    if (!trunks[vehicle.id]) fetchNui('garageTrunk', { id: vehicle.id, plate: vehicle.plate });
  };

  const startEdit = (vehicle: GarageVehicle) => {
    if (editing === vehicle.id) return setEditing(null);

    setAlias(vehicle.alias);
    setEditing(vehicle.id);
  };

  const confirmEdit = (vehicle: GarageVehicle) => {
    fetchNui('garageAlias', { id: vehicle.id, alias: alias.trim() });
    setEditing(null);
  };

  const row = (vehicle: GarageVehicle) => {
    const isEditing = editing === vehicle.id;
    const isOpen = open === vehicle.id;
    const trunk = trunks[vehicle.id];

    return (
      <div
        key={vehicle.id}
        className={`garage-slot${vehicle.inGarage ? '' : ' garage-slot-disabled'}${isOpen ? ' garage-slot-open' : ''}`}
        onClick={() => !isEditing && toggle(vehicle)}
      >
        <div className="garage-slot-main">
          <div className="garage-plate">{vehicle.plate}</div>
          <div className="garage-names">
            {isEditing ? (
              <input
                className="garage-alias-input"
                value={alias}
                maxLength={16}
                autoFocus
                onClick={(event) => event.stopPropagation()}
                onChange={(event) => setAlias(event.target.value)}
                onKeyDown={(event) => {
                  event.stopPropagation();
                  if (event.key === 'Enter') confirmEdit(vehicle);
                  if (event.key === 'Escape') setEditing(null);
                }}
              />
            ) : (
              <>
                <span className="garage-alias">{vehicle.alias || vehicle.label}</span>
                {vehicle.alias && <span className="garage-model">{vehicle.label}</span>}
              </>
            )}
          </div>
          <div className="garage-actions" onClick={(event) => event.stopPropagation()}>
            <button
              className={`garage-icon${vehicle.favorite && !isEditing ? ' garage-icon-on' : ''}${isEditing ? ' garage-icon-ok' : ''}`}
              title={isEditing ? Locale.ui_confirm || 'Confirmar' : Locale.ui_garage_favorite || 'Favorito'}
              onClick={() => (isEditing ? confirmEdit(vehicle) : fetchNui('garageFavorite', { id: vehicle.id }))}
            >
              {isEditing ? '✔' : '★'}
            </button>
            <button className="garage-icon" title={Locale.ui_garage_rename || 'Mudar o nome'} onClick={() => startEdit(vehicle)}>
              {isEditing ? '✕' : '✎'}
            </button>
            <button
              className="garage-takeout"
              disabled={!vehicle.inGarage}
              onClick={() => fetchNui('garageSelect', { id: vehicle.id })}
            >
              {isPound ? Locale.ui_garage_pay || 'Pagar' : Locale.ui_garage_takeout || 'Retirar'}
            </button>
          </div>
        </div>

        {isOpen && (
          <div className="garage-details">
            <div className="garage-stats">
              <span>
                {Locale.ui_garage_bodywork || 'Chassis'} <b>{vehicle.body}%</b>
              </span>
              <span>
                {Locale.ui_garage_engine || 'Motor'} <b>{vehicle.engine}%</b>
              </span>
              <span>
                {Locale.ui_garage_fuel || 'Combustível'} <b>{vehicle.fuel}%</b>
              </span>
            </div>
            <div className="garage-trunk">
              <p className="garage-trunk-title">{Locale.ui_garage_trunk || 'Porta-bagagens'}</p>
              {!trunk ? (
                <p className="garage-trunk-empty">…</p>
              ) : trunk.length === 0 ? (
                <p className="garage-trunk-empty">{Locale.ui_garage_trunk_empty || 'Vazio'}</p>
              ) : (
                <div className="garage-trunk-items">
                  {trunk.map((item, index) => (
                    <div
                      key={`${item.name}-${index}`}
                      className="garage-trunk-item"
                      title={item.label}
                      style={{ backgroundImage: `url(${getItemUrl(item.name)})` }}
                    >
                      <span>{item.count.toLocaleString('en-us')}</span>
                    </div>
                  ))}
                </div>
              )}
            </div>
          </div>
        )}
      </div>
    );
  };

  return (
    <div
      className="inventory-grid-wrapper garage-wrapper"
      style={{ ['--cols' as string]: cols, ['--rows' as string]: rows } as React.CSSProperties}
    >
      <div className="inventory-grid-header-wrapper">
        <p>{inventory.label}</p>
        <p>{vehicles.length}</p>
      </div>
      <div className="garage-toolbar">
        <input
          className="garage-search"
          placeholder={Locale.ui_garage_search || 'Pesquisar'}
          value={search}
          onChange={(event) => setSearch(event.target.value)}
          onKeyDown={(event) => event.stopPropagation()}
        />
        <button className="garage-sort" onClick={() => setSort((sort + 1) % SORTS.length)}>
          {sortLabel(SORTS[sort])}
        </button>
      </div>
      <div className="garage-body">
        {vehicles.length === 0 && <p className="garage-empty">{Locale.ui_garage_empty || 'Sem veículos'}</p>}
        {list.favorites.map(row)}
        {list.favorites.length > 0 && list.others.length > 0 && <div className="garage-divider" />}
        {list.others.map(row)}
      </div>
    </div>
  );
};

export default GaragePanel;
