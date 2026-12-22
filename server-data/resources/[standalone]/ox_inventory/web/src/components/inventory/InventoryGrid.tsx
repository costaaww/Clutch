import React, { useCallback, useEffect, useMemo, useRef, useState } from 'react';
import { useDrop } from 'react-dnd';
import { DragSource, Inventory, InventoryType } from '../../typings';
import WeightBar from '../utils/WeightBar';
import InventorySlot from './InventorySlot';
import InventoryCell from './InventoryCell';
import { getTotalWeight, isSlotWithItem } from '../../helpers';
import {
  buildOccupancy,
  cellOf,
  DropEvaluation,
  evaluateDrop,
  getGridHeight,
  getDragCount,
  getGridWidth,
  getVisibleRows,
  isListInventory,
  slotAt,
} from '../../helpers/grid';
import { store, useAppSelector } from '../../store';
import { selectLeftInventory } from '../../store/inventory';
import { useIntersection } from '../../hooks/useIntersection';
import { onDrop } from '../../dnd/onDrop';
import { onBuy } from '../../dnd/onBuy';
import { onCraft } from '../../dnd/onCraft';
import { closeTooltip } from '../../store/tooltip';
import { Items } from '../../store/items';
import { Locale } from '../../store/locale';

const norm = (v: unknown) =>
  String(v ?? '')
    .normalize('NFD')
    .replace(/[\u0300-\u036f]/g, '')
    .toLowerCase();

// Linhas renderizadas de cada vez (inventários muito grandes carregam à medida que se desce).
const PAGE_ROWS = 12;

const InventoryGrid: React.FC<{ inventory: Inventory }> = ({ inventory }) => {
  const weight = useMemo(
    () => (inventory.maxWeight !== undefined ? Math.floor(getTotalWeight(inventory.items) * 1000) / 1000 : 0),
    [inventory.maxWeight, inventory.items]
  );
  const [page, setPage] = useState(0);
  const containerRef = useRef<HTMLDivElement | null>(null);
  const { ref, entry } = useIntersection({ threshold: 0.5 });
  const isBusy = useAppSelector((state) => state.inventory.isBusy);
  const dragRot = useAppSelector((state) => state.inventory.drag?.rot);
  const weightEnabled = useAppSelector((state) => state.inventory.grid.weightEnabled);

  const list = isListInventory(inventory);
  const gridW = getGridWidth(inventory);
  const gridH = getGridHeight(inventory);
  const left = useAppSelector(selectLeftInventory);
  // todas as grelhas com a mesma altura: as maiores fazem scroll, as lojas são preenchidas com células vazias
  const maxRows = getVisibleRows(left);
  const padding = list ? Math.max(0, maxRows * gridW - inventory.items.length) : 0;
  const isDropTarget = !list;
  const showToolbar = !list && inventory.type !== InventoryType.PLAYER && (inventory.type as string) !== 'drop' && (inventory.type as string) !== 'newdrop';
  const [query, setQuery] = useState('');
  const terms = useMemo(
    () =>
      norm(query)
        .split(';')
        .map((t) => t.trim())
        .filter(Boolean),
    [query]
  );

  const matches = useCallback(
    (item: any) => {
      if (!terms.length) return true;
      const hay = norm(`${item.metadata?.label ?? ''} ${Items[item.name]?.label ?? ''} ${item.name}`);
      return terms.some((t) => hay.includes(t));
    },
    [terms]
  );

  useEffect(() => {
    if (entry && entry.isIntersecting) {
      setPage((prev) => ++prev);
    }
  }, [entry]);

  // --- drop: um único alvo por inventário; a célula vem da posição do cursor ---------------------------------
  const [preview, setPreview] = useState<DropEvaluation | null>(null);
  const lastHover = useRef<{ slot: number; source: DragSource } | null>(null);

  const slotFromPoint = useCallback(
    (clientX: number, clientY: number) => {
      const el = containerRef.current;

      if (!el) return undefined;

      const rect = el.getBoundingClientRect();
      const gap = parseFloat(getComputedStyle(el).columnGap) || 0;
      const step = (el.clientWidth + gap) / gridW;
      const x = Math.floor((clientX - rect.left) / step);
      const y = Math.floor((clientY - rect.top + el.scrollTop) / step);

      if (x < 0 || y < 0 || x >= gridW || y >= gridH) return undefined;

      return slotAt(x, y, gridW);
    },
    [gridW, gridH]
  );

  const evaluate = useCallback(
    (source: DragSource, hoveredSlot: number): DropEvaluation => {
      const state = store.getState().inventory;
      const sourceItem = (source.inventory === InventoryType.PLAYER ? state.leftInventory : state.rightInventory).items[
        source.item.slot - 1
      ];
      const count = isSlotWithItem(sourceItem) && sourceItem.count ? getDragCount(state, sourceItem) : 1;

      return evaluateDrop({
        state,
        sourceType: source.inventory,
        sourceSlot: source.item.slot,
        targetType: inventory.type,
        hoveredSlot,
        rot: state.drag?.rot ?? source.startRot ?? 0,
        grab: source.grab,
        startRot: source.startRot,
        count,
      });
    },
    [inventory.type]
  );

  const [{ isOver }, drop] = useDrop<DragSource, void, { isOver: boolean }>(
    () => ({
      accept: 'SLOT',
      collect: (monitor) => ({ isOver: monitor.isOver() }),
      canDrop: () => isDropTarget,
      hover: (source, monitor) => {
        const offset = monitor.getClientOffset();

        if (!offset) return;

        const slot = slotFromPoint(offset.x, offset.y);

        if (slot === undefined) {
          lastHover.current = null;
          return setPreview(null);
        }

        if (lastHover.current?.slot === slot) return;

        lastHover.current = { slot, source };
        setPreview(evaluate(source, slot));
      },
      drop: (source, monitor) => {
        const offset = monitor.getClientOffset();
        const slot = offset ? slotFromPoint(offset.x, offset.y) : undefined;

        setPreview(null);
        lastHover.current = null;

        if (slot === undefined) return;

        store.dispatch(closeTooltip());

        const state = store.getState().inventory;
        const target = {
          inventory: inventory.type,
          item: { slot },
          rot: state.drag?.rot ?? source.startRot ?? 0,
          grab: source.grab,
        };

        switch (source.inventory) {
          case InventoryType.SHOP:
            onBuy(source, target);
            break;
          case InventoryType.CRAFTING:
            onCraft(source, target);
            break;
          default:
            onDrop(source, target);
            break;
        }
      },
    }),
    [inventory.type, isDropTarget, slotFromPoint, evaluate]
  );

  // Ao rodar (R) durante o arrasto, o preview é recalculado sem esperar pelo movimento do rato.
  useEffect(() => {
    if (lastHover.current && isOver) setPreview(evaluate(lastHover.current.source, lastHover.current.slot));
  }, [dragRot, isOver, evaluate]);

  useEffect(() => {
    if (!isOver) {
      lastHover.current = null;
      setPreview(null);
    }
  }, [isOver]);

  const connectContainer = useCallback(
    (element: HTMLDivElement | null) => {
      containerRef.current = element;
      if (element) drop(element);
    },
    [drop]
  );

  // --- render --------------------------------------------------------------------------------------------------
  const occupied = useMemo(() => (list ? new Map<number, number>() : buildOccupancy(inventory)), [inventory, list]);
  const rowsShown = (page + 1) * PAGE_ROWS;
  const visible = inventory.items.slice(0, Math.min(inventory.items.length, rowsShown * gridW));
  const lastIndex = visible.length - 1;

  const previewStyle = useMemo(() => {
    if (!preview?.rect) return undefined;

    // recorta o retângulo aos limites da grelha para nunca criar linhas/colunas extra
    const x0 = Math.max(0, preview.rect.x);
    const y0 = Math.max(0, preview.rect.y);
    const x1 = Math.min(gridW, preview.rect.x + preview.rect.w);
    const y1 = Math.min(gridH, preview.rect.y + preview.rect.h);

    if (x1 <= x0 || y1 <= y0) return undefined;

    return { gridColumn: `${x0 + 1} / ${x1 + 1}`, gridRow: `${y0 + 1} / ${y1 + 1}` };
  }, [preview, gridW, gridH]);

  return (
    <div className="inventory-grid-wrapper" style={{ pointerEvents: isBusy ? 'none' : 'auto' }}>
      <div>
        <div className="inventory-grid-header-wrapper">
          <p>{inventory.label}</p>
          {showToolbar && (
            <div className="storage-toolbar">
              <input
                className="storage-search"
                value={query}
                placeholder={Locale.ui_storage_search || 'PESQUISAR'}
                onChange={(e) => setQuery(e.target.value)}
                onKeyDown={(e) => e.stopPropagation()}
                onKeyUp={(e) => e.stopPropagation()}
                spellCheck={false}
                maxLength={60}
              />
            </div>
          )}
          {weightEnabled && inventory.maxWeight && (
            <p>
              {weight / 1000}/{inventory.maxWeight / 1000}kg
            </p>
          )}
        </div>
        {weightEnabled && <WeightBar percent={inventory.maxWeight ? (weight / inventory.maxWeight) * 100 : 0} />}
      </div>
      <div
        className="inventory-grid-container"
        ref={connectContainer}
        style={{ ['--cols' as string]: gridW, ['--max-rows' as string]: maxRows } as React.CSSProperties}
      >
        {visible.map((item, index) => {
          const { x, y } = cellOf(item.slot, gridW);
          const isLast = index === lastIndex;

          if (isSlotWithItem(item)) {
            return (
              <InventorySlot
                key={`${inventory.type}-${inventory.id}-${item.slot}`}
                item={item}
                x={x}
                y={y}
                list={list}
                dim={showToolbar && terms.length > 0 && !matches(item)}
                ref={isLast ? ref : null}
                inventoryType={inventory.type}
                inventoryGroups={inventory.groups}
                inventoryId={inventory.id}
              />
            );
          }

          // células cobertas por um item não precisam de elemento próprio
          if (occupied.has(item.slot)) {
            return isLast ? (
              <div
                key={`${inventory.id}-${item.slot}`}
                ref={ref}
                className="inventory-sentinel"
                style={{ gridColumn: x + 1, gridRow: y + 1 }}
              />
            ) : null;
          }

          return <InventoryCell key={`${inventory.type}-${inventory.id}-${item.slot}`} x={x} y={y} />;
        })}
        {Array.from({ length: padding }, (_, i) => {
          const { x, y } = cellOf(inventory.items.length + i + 1, gridW);

          return <InventoryCell key={`pad-${i}`} x={x} y={y} />;
        })}
        {preview && previewStyle && (
          <div
            className={`grid-preview ${preview.ok ? 'grid-preview-valid' : 'grid-preview-invalid'} grid-preview-${preview.mode}`}
            style={previewStyle}
          />
        )}
      </div>
    </div>
  );
};

export default InventoryGrid;
