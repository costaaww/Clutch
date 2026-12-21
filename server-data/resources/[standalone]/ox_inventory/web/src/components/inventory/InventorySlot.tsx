import React, { useCallback, useLayoutEffect, useRef } from 'react';
import { DragSource, Inventory, InventoryType, Slot, SlotWithItem } from '../../typings';
import { useDrag, useDragDropManager } from 'react-dnd';
import { store, useAppDispatch, useAppSelector } from '../../store';
import ItemImage from '../utils/ItemImage';
import { getItemSize } from '../../helpers/grid';
import { setDrag, setHover } from '../../store/inventory';
import WeightBar from '../utils/WeightBar';
import { onDrop } from '../../dnd/onDrop';
import { Items } from '../../store/items';
import { canCraftItem, canPurchaseItem, getItemUrl, isSlotWithItem } from '../../helpers';
import { onUse } from '../../dnd/onUse';
import { Locale } from '../../store/locale';
import useNuiEvent from '../../hooks/useNuiEvent';
import { ItemsPayload } from '../../reducers/refreshSlots';
import { closeTooltip, openTooltip } from '../../store/tooltip';
import { openContextMenu } from '../../store/contextMenu';
import { useMergeRefs } from '@floating-ui/react';

/** Nome do item: até 2 linhas e, se mesmo assim não couber (ex.: item rodado, mais estreito), reduz o tamanho do texto. */
const FitLabel: React.FC<{ text: string; w: number; h: number }> = ({ text, w, h }) => {
  const ref = useRef<HTMLDivElement>(null);

  useLayoutEffect(() => {
    const el = ref.current;
    if (!el) return;

    el.style.fontSize = '';

    const base = parseFloat(getComputedStyle(el).fontSize) || 12;
    let size = base;

    const overflows = () => el.scrollHeight > el.clientHeight + 1 || el.scrollWidth > el.clientWidth + 1;

    while (size > 5.5 && overflows()) {
      size -= 0.5;
      el.style.fontSize = `${size}px`;
    }
  }, [text, w, h]);

  return (
    <div ref={ref} className="inventory-slot-label-text">
      {text}
    </div>
  );
};

interface SlotProps {
  inventoryId: Inventory['id'];
  inventoryType: Inventory['type'];
  inventoryGroups: Inventory['groups'];
  item: Slot;
  /** coluna/linha (0-based) da célula-âncora */
  x: number;
  y: number;
  /** em listas (loja/crafting) o item ocupa sempre 1x1 */
  list?: boolean;
  /** realçado fora da pesquisa (barra de pesquisa dos armazéns) */
  dim?: boolean;
}

const InventorySlot: React.ForwardRefRenderFunction<HTMLDivElement, SlotProps> = (
  { item, inventoryId, inventoryType, inventoryGroups, x, y, list, dim },
  ref
) => {
  const manager = useDragDropManager();
  const dispatch = useAppDispatch();
  // os atalhos são referências (painel de atalhos): a grelha já não mostra números
  const hotbarNumber = 0;
  const uiTooltip = useAppSelector((state) => state.inventory.grid.tooltip);
  const uiContextMenu = useAppSelector((state) => state.inventory.grid.contextMenu);
  const weightEnabled = useAppSelector((state) => state.inventory.grid.weightEnabled);
  const timerRef = useRef<number | null>(null);

  const canDrag = useCallback(() => {
    return canPurchaseItem(item, { type: inventoryType, groups: inventoryGroups }) && canCraftItem(item, inventoryType);
  }, [item, inventoryType, inventoryGroups]);

  const elementRef = useRef<HTMLDivElement | null>(null);
  const itemRot = item.rot ?? 0;
  const [w, h] = list ? [1, 1] : getItemSize(item.name, itemRot);

  const [{ isDragging }, drag] = useDrag<DragSource, void, { isDragging: boolean }>(
    () => ({
      type: 'SLOT',
      collect: (monitor) => ({
        isDragging: monitor.isDragging(),
      }),
      item: (monitor) => {
        if (!isSlotWithItem(item, inventoryType !== InventoryType.SHOP)) return null;

        // célula do item onde o jogador pegou: a âncora do drop é calculada a partir dela
        let grab = { x: 0, y: 0 };
        const initial = monitor.getInitialClientOffset();
        const rect = elementRef.current?.getBoundingClientRect();

        if (initial && rect && rect.width > 0 && rect.height > 0) {
          grab = {
            x: Math.min(w - 1, Math.max(0, Math.floor(((initial.x - rect.left) / rect.width) * w))),
            y: Math.min(h - 1, Math.max(0, Math.floor(((initial.y - rect.top) / rect.height) * h))),
          };
        }

        dispatch(setDrag({ inventory: inventoryType, slot: item.slot, name: item.name, rot: itemRot }));

        return {
          inventory: inventoryType,
          item: {
            name: item.name,
            slot: item.slot,
          },
          image: item?.name ? getItemUrl(item) : undefined,
          grab,
          startRot: itemRot,
        };
      },
      end: () => {
        dispatch(setDrag(null));
      },
      canDrag,
    }),
    [inventoryType, item, w, h, itemRot]
  );

  useNuiEvent('refreshSlots', (data: { items?: ItemsPayload | ItemsPayload[] }) => {
    if (!isDragging && !data.items) return;
    if (!Array.isArray(data.items)) return;

    const itemSlot = data.items.find(
      (dataItem) => dataItem.item.slot === item.slot && dataItem.inventory === inventoryId
    );

    if (!itemSlot) return;

    manager.dispatch({ type: 'dnd-core/END_DRAG' });
  });

  const connectRef = (element: HTMLDivElement | null) => {
    elementRef.current = element;
    if (!element) return;
    drag(element);
  };

  const handleContext = (event: React.MouseEvent<HTMLDivElement>) => {
    event.preventDefault();
    if (!uiContextMenu || inventoryType !== 'player' || !isSlotWithItem(item)) return;

    dispatch(openContextMenu({ item, coords: { x: event.clientX, y: event.clientY } }));
  };

  const handleClick = (event: React.MouseEvent<HTMLDivElement>) => {
    dispatch(closeTooltip());
    if (timerRef.current) clearTimeout(timerRef.current);
    if (event.ctrlKey && isSlotWithItem(item) && inventoryType !== 'shop' && inventoryType !== 'crafting') {
      onDrop({ item: item, inventory: inventoryType });
    } else if (event.altKey && isSlotWithItem(item) && inventoryType === 'player') {
      onUse(item);
    }
  };

  const refs = useMergeRefs([connectRef, ref]);

  return (
    <div
      ref={refs}
      onContextMenu={handleContext}
      onClick={handleClick}
      className={`inventory-slot${w * h > 1 ? ' inventory-slot-large' : ''}${dim ? ' inventory-slot-dim' : ''}`}
      style={{
        gridColumn: `${x + 1} / span ${w}`,
        gridRow: `${y + 1} / span ${h}`,
        filter:
          !canPurchaseItem(item, { type: inventoryType, groups: inventoryGroups }) || !canCraftItem(item, inventoryType)
            ? 'brightness(80%) grayscale(100%)'
            : undefined,
        opacity: isDragging ? 0.4 : 1.0,
      }}
    >
      {isSlotWithItem(item) && (
        <ItemImage url={getItemUrl(item as SlotWithItem)} w={w} h={h} rot={list ? 0 : itemRot} />
      )}
      {isSlotWithItem(item) && (
        <div
          className="item-slot-wrapper"
          onMouseEnter={() => {
            if (!list) dispatch(setHover({ inventory: inventoryType, slot: item.slot }));
            if (!uiTooltip) return;

            timerRef.current = window.setTimeout(() => {
              dispatch(openTooltip({ item, inventoryType }));
            }, 500) as unknown as number;
          }}
          onMouseLeave={() => {
            if (store.getState().inventory.hover?.slot === item.slot) dispatch(setHover(null));
            dispatch(closeTooltip());
            if (timerRef.current) {
              clearTimeout(timerRef.current);
              timerRef.current = null;
            }
          }}
        >
          <div
            className={
              hotbarNumber > 0 ? 'item-hotslot-header-wrapper' : 'item-slot-header-wrapper'
            }
          >
            {hotbarNumber > 0 && <div className="inventory-slot-number">{hotbarNumber}</div>}
            <div className="item-slot-info-wrapper">
              <p>
                {weightEnabled && item.weight > 0
                  ? item.weight >= 1000
                    ? `${(item.weight / 1000).toLocaleString('en-us', {
                        minimumFractionDigits: 2,
                      })}kg `
                    : `${item.weight.toLocaleString('en-us', {
                        minimumFractionDigits: 0,
                      })}g `
                  : ''}
              </p>
              {item.metadata?.ammoInClip !== undefined && Items[item.name]?.ammoName ? (
                <p className="ammo-count">
                  <svg viewBox="0 0 24 24" aria-hidden="true">
                    <path d="M12 2c2.5 2 3.5 4.5 3.5 7v2h-7V9c0-2.5 1-5 3.5-7zM8.5 12.5h7V22h-7z" fill="currentColor" />
                  </svg>
                  {item.metadata.ammoInClip}/{Math.max(0, (item.metadata.ammo ?? 0) - item.metadata.ammoInClip)}
                </p>
              ) : (
                <p>
                  {item.count
                    ? Items[item.name]?.limit && inventoryType !== 'shop' && inventoryType !== 'crafting'
                      ? `${item.count.toLocaleString('en-us')}/${Items[item.name]?.limit}`
                      : item.count.toLocaleString('en-us')
                    : ''}
                </p>
              )}
            </div>
          </div>
          <div>
            {inventoryType !== 'shop' && item?.durability !== undefined && (
              <WeightBar percent={item.durability} durability />
            )}
            {inventoryType === 'shop' && item?.price !== undefined && (
              <>
                {item?.currency !== 'money' && item.currency !== 'black_money' && item.price > 0 && item.currency ? (
                  <div className="item-slot-currency-wrapper">
                    <img
                      src={item.currency ? getItemUrl(item.currency) : 'none'}
                      alt="item-image"
                      style={{
                        imageRendering: '-webkit-optimize-contrast',
                        height: 'auto',
                        width: '2vh',
                        backfaceVisibility: 'hidden',
                        transform: 'translateZ(0)',
                      }}
                    />
                    <p>{item.price.toLocaleString('en-us')}</p>
                  </div>
                ) : (
                  <>
                    {item.price > 0 && (
                      <div
                        className="item-slot-price-wrapper"
                        style={{ color: item.currency === 'money' || !item.currency ? '#2ECC71' : '#E74C3C' }}
                      >
                        <p>
                          {Locale.$ || '$'}
                          {item.price.toLocaleString('en-us')}
                        </p>
                      </div>
                    )}
                  </>
                )}
              </>
            )}
            <div className="inventory-slot-label-box">
              <FitLabel text={item.metadata?.label ? item.metadata.label : Items[item.name]?.label || item.name} w={w} h={h} />
            </div>
          </div>
        </div>
      )}
    </div>
  );
};

export default React.memo(React.forwardRef(InventorySlot));
