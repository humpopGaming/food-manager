import React from 'react';

/** Settings/menu row — label with optional trailing checkmark (selectable option) or mono value (read-only). */
export function SettingsRow({ label, selected = false, value, danger = false, onClick }) {
  return (
    <div onClick={onClick} style={{ display: 'flex', alignItems: 'center', justifyContent: 'space-between', padding: '16px 16px', cursor: onClick ? 'pointer' : 'default', userSelect: 'none' }}>
      <span style={{ fontFamily: 'var(--fm-font-body)', fontSize: '15px', fontWeight: selected ? 600 : 500, color: danger ? 'var(--fm-red)' : 'var(--fm-text-primary)' }}>{label}</span>
      {value ? (
        <span style={{ fontFamily: 'var(--fm-font-number)', fontSize: '14px', fontWeight: 600, color: 'var(--fm-yellow)', fontVariantNumeric: 'tabular-nums' }}>{value}</span>
      ) : selected ? (
        <svg width="20" height="20" viewBox="0 0 24 24" fill="none" stroke="var(--fm-green)" strokeWidth="2.6" strokeLinecap="round" strokeLinejoin="round"><path d="M20 6L9 17l-5-5" /></svg>
      ) : null}
    </div>
  );
}
