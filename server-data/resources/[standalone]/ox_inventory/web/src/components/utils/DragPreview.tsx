import React, { useEffect, useLayoutEffect, useRef } from 'react';
import { useDragLayer, useDragDropManager } from 'react-dnd';
import { DragSource } from '../../typings';
import { useAppSelector } from '../../store';
import { getItemSize } from '../../helpers/grid';
import ItemImage from './ItemImage';

const DragPreview: React.FC = () => {
  const manager = useDragDropManager();
  const rootRef = useRef<HTMLDivElement>(null);
  const rot = useAppSelector((state) => state.inventory.drag?.rot ?? 0);

  // Only collect item/isDragging here, so we re-render on drag start/end rather than
  // on every pointer move.
  const { data, isDragging } = useDragLayer((monitor) => ({
    data: monitor.getItem() as DragSource | null,
    isDragging: monitor.isDragging(),
  }));

  useEffect(() => {
    document.body.classList.toggle('inv-dragging', isDragging);
    return () => document.body.classList.remove('inv-dragging');
  }, [isDragging]);

  // Write the position straight to the node so the preview tracks the cursor 1:1
  // instead of lagging a render behind it.
  useLayoutEffect(() => {
    if (!isDragging) return;
    const monitor = manager.getMonitor();
    const el = rootRef.current;
    const apply = () => {
      const offset = monitor.getClientOffset();
      if (el && offset) {
        el.style.transform = `translate3d(${offset.x}px, ${offset.y}px, 0)`;
      }
    };
    apply();
    return monitor.subscribeToOffsetChange(apply);
  }, [isDragging, manager]);

  if (!isDragging || !data?.item) return null;

  const [w, h] = getItemSize(data.item.name, rot);
  let grab = data.grab ?? { x: 0, y: 0 };

  if (data.startRot !== undefined && data.startRot !== rot) grab = { x: grab.y, y: grab.x };

  const gx = Math.min(Math.max(grab.x, 0), w - 1);
  const gy = Math.min(Math.max(grab.y, 0), h - 1);

  // o cursor fica sobre a célula onde o item foi agarrado
  return (
    <div
      className="item-drag-preview"
      ref={rootRef}
      style={{
        width: `calc(var(--cell) * ${w})`,
        height: `calc(var(--cell) * ${h})`,
        marginLeft: `calc(var(--cell) * ${-(gx + 0.5)})`,
        marginTop: `calc(var(--cell) * ${-(gy + 0.5)})`,
      }}
    >
      <ItemImage url={data.image} w={w} h={h} rot={rot} />
    </div>
  );
};

export default DragPreview;
