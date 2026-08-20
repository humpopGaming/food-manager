import React from 'react';

/** Small outline pill used for quick-select unit chips (L, kg, mL, g) in the edit-item sheet. */
export function Chip({ label, selected = false, onClick }) {
  return (
    <button
      onClick={onClick}
      style={{
        height: '24px',
        padding: '0 11px',
        borderRadius: 'var(--fm-radius-pill)',
        border: selected ? '1px solid var(--fm-green)' : '1px solid var(--fm-border)',
        background: selected ? 'var(--fm-green)' : 'transparent',
        color: selected ? '#181a20' : 'var(--fm-text-muted)',
        fontFamily: 'var(--fm-font-body)',
        fontSize: '11px',
        fontWeight: 600,
        cursor: 'pointer',
      }}
    >
      {label}
    </button>
  );
}
