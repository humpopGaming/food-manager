import React from 'react';

/** Bottom-sheet shell: scrim + drag handle + trailing "Done" link. Wraps arbitrary content. */
export function BottomSheet({ open, onClose, onDone, children }) {
  if (!open) return null;
  return (
    <div style={{ position: 'absolute', inset: 0, background: 'rgba(0,0,0,0.55)', display: 'flex', alignItems: 'flex-end', zIndex: 240 }} onClick={onClose}>
      <div style={{ width: '100%', background: 'var(--fm-surface-card)', borderTop: '1px solid var(--fm-border)', borderTopLeftRadius: 'var(--fm-radius-sheet)', borderTopRightRadius: 'var(--fm-radius-sheet)', boxShadow: '0 -18px 40px rgba(0,0,0,.5)' }} onClick={(e) => e.stopPropagation()}>
        <div style={{ display: 'flex', justifyContent: 'center', padding: '10px 0 4px' }}>
          <div style={{ width: 36, height: 4, borderRadius: 2, background: 'var(--fm-checkbox-idle-border)' }} />
        </div>
        <div style={{ display: 'flex', justifyContent: 'flex-end', padding: '4px 20px 14px' }}>
          <span onClick={onDone} style={{ fontFamily: 'var(--fm-font-body)', fontSize: 15, fontWeight: 700, color: 'var(--fm-green)', cursor: 'pointer' }}>Done</span>
        </div>
        <div style={{ padding: '0 20px 28px' }}>{children}</div>
      </div>
    </div>
  );
}
