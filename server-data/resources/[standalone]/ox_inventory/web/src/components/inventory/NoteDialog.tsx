import React, { useEffect, useState } from 'react';
import { useAppDispatch, useAppSelector } from '../../store';
import { closeNoteDialog } from '../../store/contextMenu';
import { fetchNui } from '../../utils/fetchNui';
import { Locale } from '../../store/locale';
import { Items } from '../../store/items';

/** Diálogo para editar etiqueta/nota. Os limites aqui são só conveniência: o servidor valida e limpa tudo. */
const NoteDialog: React.FC = () => {
  const dispatch = useAppDispatch();
  const item = useAppSelector((state) => state.contextMenu.note);
  const limits = useAppSelector((state) => state.inventory.grid.metadata);
  const [label, setLabel] = useState('');
  const [description, setDescription] = useState('');

  useEffect(() => {
    setLabel(item?.metadata?.label ?? '');
    setDescription(item?.metadata?.description ?? '');
  }, [item]);

  if (!item) return null;

  const close = () => dispatch(closeNoteDialog());

  const save = () => {
    fetchNui('setItemNote', { type: 'player', slot: item.slot, label, description }).catch(() => undefined);
    close();
  };

  return (
    <div className="note-dialog-backdrop" onMouseDown={close}>
      <div
        className="note-dialog"
        onMouseDown={(e) => e.stopPropagation()}
        onKeyDown={(e) => {
          e.stopPropagation();
          if (e.key === 'Escape') close();
          if (e.key === 'Enter' && !e.shiftKey && e.target instanceof HTMLInputElement) save();
        }}
      >
        <h3>{Locale.ui_edit_note || 'Editar nota'}: {Items[item.name]?.label}</h3>
        <label>
          {Locale.ui_note_label || 'Etiqueta'}
          <input autoFocus value={label} maxLength={limits?.maxLabel ?? 40} onChange={(e) => setLabel(e.target.value)} />
        </label>
        <label>
          {Locale.ui_note_description || 'Descrição'}
          <textarea
            rows={4}
            value={description}
            maxLength={limits?.maxDescription ?? 200}
            onChange={(e) => setDescription(e.target.value)}
          />
        </label>
        <div className="note-dialog-actions">
          <button onClick={close}>{Locale.ui_cancel || 'Cancelar'}</button>
          <button className="primary" onClick={save}>
            {Locale.ui_save || 'Guardar'}
          </button>
        </div>
      </div>
    </div>
  );
};

export default NoteDialog;
